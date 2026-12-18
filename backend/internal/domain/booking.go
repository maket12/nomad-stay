package domain

import (
	"errors"
	"strings"
	"time"
)

var (
	ErrRoomNotFound        = errors.New("room not found")
	ErrBookingNotFound     = errors.New("booking not found")
	ErrRoomUnavailable     = errors.New("room is not available for this stay")
	ErrIdempotencyConflict = errors.New("Idempotency-Key was already used for a different booking request")
	ErrPaymentState        = errors.New("booking cannot accept this payment outcome")
)

type BookingStatus string

const (
	BookingConfirmed     BookingStatus = "confirmed"
	BookingPaymentFailed BookingStatus = "payment_failed"
)

type Booking struct {
	BookingID     string
	RoomID        string
	Stay          Stay
	Status        BookingStatus
	HoldExpiresAt time.Time
	Rate          Rate
}

func (b Booking) Matches(roomID string, stay Stay) bool {
	return strings.EqualFold(b.RoomID, roomID) && b.Stay.Guests == stay.Guests &&
		b.Stay.CheckIn.Equal(stay.CheckIn) && b.Stay.CheckOut.Equal(stay.CheckOut)
}
