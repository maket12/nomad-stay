package postgres

import (
	"context"
	"database/sql"
	"errors"
	"log"

	"github.com/maket12/nomad-stay/backend/internal/domain"
)

const bookingColumns = `
id, room_id, check_in, check_out, guests,
CASE WHEN status = 'pending_payment' AND hold_expires_at <= statement_timestamp()
    THEN 'expired' ELSE status END,
hold_expires_at, nightly_price_cents, fees_cents, pay_at_property_cents, refundable_deposit_cents
`

const bookingByIDQuery = `SELECT ` + bookingColumns + ` FROM bookings WHERE id = $1 AND user_id = $2`

func readBooking(row interface{ Scan(...any) error }) (domain.Booking, error) {
	var result domain.Booking
	err := row.Scan(
		&result.BookingID, &result.RoomID, &result.Stay.CheckIn, &result.Stay.CheckOut, &result.Stay.Guests,
		&result.Status, &result.HoldExpiresAt, &result.Rate.NightlyCents, &result.Rate.FeesCents,
		&result.Rate.PayAtPropertyCents, &result.Rate.RefundableDepositCents,
	)
	if err != nil {
		return domain.Booking{}, err
	}
	return result, nil
}

func (s *Store) BookingByID(ctx context.Context, userID, bookingID string) (domain.Booking, error) {
	result, err := readBooking(s.db.QueryRowContext(ctx, bookingByIDQuery, bookingID, userID))
	if errors.Is(err, sql.ErrNoRows) {
		return domain.Booking{}, domain.ErrBookingNotFound
	}
	return result, err
}

func (s *Store) BookingsByUser(ctx context.Context, userID string) ([]domain.Booking, error) {
	rows, err := s.db.QueryContext(ctx, `SELECT `+bookingColumns+`
		FROM bookings WHERE user_id = $1 ORDER BY check_in DESC, id DESC`, userID)
	if err != nil {
		return nil, err
	}
	defer rows.Close()

	var bookings []domain.Booking
	for rows.Next() {
		booking, err := readBooking(rows)
		if err != nil {
			return nil, err
		}
		bookings = append(bookings, booking)
	}
	return bookings, rows.Err()
}

func bookingByKey(ctx context.Context, tx *sql.Tx, userID, key, roomID string, stay domain.Stay) (domain.Booking, error) {
	row := tx.QueryRowContext(ctx, `SELECT `+bookingColumns+` FROM bookings WHERE user_id = $1 AND idempotency_key = $2`, userID, key)
	saved, err := readBooking(row)
	if err != nil {
		return domain.Booking{}, err
	}
	if !saved.Matches(roomID, stay) {
		return domain.Booking{}, domain.ErrIdempotencyConflict
	}
	return saved, nil
}

func (s *Store) ReserveRoom(ctx context.Context, userID, key, roomID string, stay domain.Stay) (domain.Booking, bool, error) {
	tx, err := s.db.BeginTx(ctx, &sql.TxOptions{Isolation: sql.LevelReadCommitted})
	if err != nil {
		return domain.Booking{}, false, err
	}
	defer rollbackBooking(tx)

	// Requests for the same room take turns before checking availability
	var rate domain.Rate
	roomErr := tx.QueryRowContext(ctx, `
		SELECT nightly_price_cents, fees_cents, pay_at_property_cents, refundable_deposit_cents
		FROM rooms WHERE id = $1 FOR UPDATE
	`, roomID).Scan(&rate.NightlyCents, &rate.FeesCents, &rate.PayAtPropertyCents, &rate.RefundableDepositCents)
	if roomErr != nil && !errors.Is(roomErr, sql.ErrNoRows) {
		return domain.Booking{}, false, roomErr
	}

	existing, err := bookingByKey(ctx, tx, userID, key, roomID, stay)
	if !errors.Is(err, sql.ErrNoRows) {
		return existing, false, err
	}
	if roomErr != nil {
		return domain.Booking{}, false, domain.ErrRoomNotFound
	}

	var available bool
	err = tx.QueryRowContext(ctx, `SELECT `+roomIsAvailable+` FROM rooms AS r WHERE r.id = $4`,
		stay.CheckIn, stay.CheckOut, stay.Guests, roomID,
	).Scan(&available)
	if err != nil {
		return domain.Booking{}, false, err
	}
	if !available {
		return domain.Booking{}, false, domain.ErrRoomUnavailable
	}

	result, err := readBooking(tx.QueryRowContext(ctx, `
		INSERT INTO bookings (
		    room_id, user_id, idempotency_key, check_in, check_out, guests,
		    nightly_price_cents, fees_cents, pay_at_property_cents, refundable_deposit_cents
		) VALUES ($1, $2, $3, $4, $5, $6, $7, $8, $9, $10)
		ON CONFLICT (user_id, idempotency_key) DO NOTHING
		RETURNING `+bookingColumns,
		roomID, userID, key, stay.CheckIn, stay.CheckOut, stay.Guests,
		rate.NightlyCents, rate.FeesCents, rate.PayAtPropertyCents, rate.RefundableDepositCents,
	))
	if errors.Is(err, sql.ErrNoRows) {
		// The same key can also arrive concurrently for a different room
		existing, err := bookingByKey(ctx, tx, userID, key, roomID, stay)
		return existing, false, err
	}
	if err != nil {
		return domain.Booking{}, false, err
	}
	if err := tx.Commit(); err != nil {
		return domain.Booking{}, false, err
	}
	return result, true, nil
}

func (s *Store) RecordPayment(ctx context.Context, userID, bookingID string, status domain.BookingStatus) (domain.Booking, error) {
	tx, err := s.db.BeginTx(ctx, &sql.TxOptions{Isolation: sql.LevelReadCommitted})
	if err != nil {
		return domain.Booking{}, err
	}
	defer rollbackBooking(tx)

	// Use the same room lock as ReserveRoom so a new hold cannot race with a confirmation
	var locked int
	err = tx.QueryRowContext(ctx, `
		SELECT 1
		FROM bookings AS b JOIN rooms AS r ON r.id = b.room_id
		WHERE b.id = $1 AND b.user_id = $2
		FOR UPDATE OF r
	`, bookingID, userID).Scan(&locked)
	if errors.Is(err, sql.ErrNoRows) {
		return domain.Booking{}, domain.ErrBookingNotFound
	}
	if err != nil {
		return domain.Booking{}, err
	}

	result, err := readBooking(tx.QueryRowContext(ctx, `
		UPDATE bookings SET status = $3
		WHERE id = $1 AND user_id = $2 AND status = 'pending_payment'
		  AND hold_expires_at > statement_timestamp()
		RETURNING `+bookingColumns, bookingID, userID, status))
	if errors.Is(err, sql.ErrNoRows) {
		current, err := readBooking(tx.QueryRowContext(ctx, bookingByIDQuery, bookingID, userID))
		if errors.Is(err, sql.ErrNoRows) {
			return domain.Booking{}, domain.ErrBookingNotFound
		}
		if err != nil {
			return domain.Booking{}, err
		}
		if current.Status != status {
			return domain.Booking{}, domain.ErrPaymentState
		}
		return current, nil
	}
	if err != nil {
		return domain.Booking{}, err
	}
	if err := tx.Commit(); err != nil {
		return domain.Booking{}, err
	}
	return result, nil
}

func rollbackBooking(tx *sql.Tx) {
	if err := tx.Rollback(); err != nil && !errors.Is(err, sql.ErrTxDone) {
		log.Printf("rollback booking transaction: %v", err)
	}
}
