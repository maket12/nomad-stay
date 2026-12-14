package postgres

import (
	"context"

	"github.com/maket12/nomad-stay/backend/internal/domain"
)

const roomIsAvailable = `
r.capacity >= $3::bigint
AND (
    SELECT COUNT(*)
    FROM room_availability AS availability
    WHERE availability.room_id = r.id
      AND availability.night >= $1::date
      AND availability.night < $2::date
) = ($2::date - $1::date)
AND NOT EXISTS (
    SELECT 1
    FROM bookings AS b
    WHERE b.room_id = r.id
      AND b.check_in < $2::date
      AND b.check_out > $1::date
      AND b.status IN ('pending_payment', 'confirmed')
      AND (b.status = 'confirmed' OR b.hold_expires_at > statement_timestamp())
)
`

const catalogQuery = `
SELECT p.id, p.title, p.city, p.property_type, p.description, p.is_demo,
       p.has_verified_workspace, wifi.download_mbps, wifi.measured_at, wifi.source,
       r.id, COALESCE(r.name, ''), COALESCE(r.capacity, 0),
       COALESCE(r.nightly_price_cents, 0), COALESCE(r.fees_cents, 0),
       COALESCE(r.pay_at_property_cents, 0), COALESCE(r.refundable_deposit_cents, 0)
FROM properties AS p
LEFT JOIN LATERAL (
    SELECT download_mbps, measured_at, source
    FROM wifi_verifications
    WHERE property_id = p.id
    ORDER BY measured_at DESC, id
    LIMIT 1
) AS wifi ON true
LEFT JOIN rooms AS r
    ON r.property_id = p.id
    AND ` + roomIsAvailable + `
WHERE ($4 = '' OR lower(p.city) = lower($4))
  AND ($5 = '' OR p.id = NULLIF($5, '')::uuid)
ORDER BY p.id, r.id
`

func (s *Store) SearchProperties(ctx context.Context, stay domain.Stay, city string) ([]domain.Property, error) {
	return s.loadProperties(ctx, stay, city, "")
}

func (s *Store) PropertyForStay(ctx context.Context, stay domain.Stay, propertyID string) (domain.Property, error) {
	properties, err := s.loadProperties(ctx, stay, "", propertyID)
	if err != nil {
		return domain.Property{}, err
	}
	if len(properties) == 0 {
		return domain.Property{}, domain.ErrPropertyNotFound
	}
	return properties[0], nil
}

func (s *Store) loadProperties(ctx context.Context, stay domain.Stay, city, propertyID string) ([]domain.Property, error) {
	rows, err := s.db.QueryContext(ctx, catalogQuery, stay.CheckIn, stay.CheckOut, stay.Guests, city, propertyID)
	if err != nil {
		return nil, err
	}
	defer rows.Close()

	properties := make([]domain.Property, 0)
	for rows.Next() {
		var entry domain.Property
		var offer domain.Room
		var roomID *string
		err := rows.Scan(
			&entry.PropertyID, &entry.Title, &entry.City, &entry.PropertyType, &entry.Description, &entry.IsDemo,
			&entry.NomadMetrics.HasVerifiedWorkspace, &entry.NomadMetrics.WiFiDownloadMbps,
			&entry.NomadMetrics.LastVerifiedAt, &entry.NomadMetrics.WiFiSource,
			&roomID, &offer.Name, &offer.Capacity, &offer.Rate.NightlyCents, &offer.Rate.FeesCents,
			&offer.Rate.PayAtPropertyCents, &offer.Rate.RefundableDepositCents,
		)
		if err != nil {
			return nil, err
		}

		// ORDER BY keeps the rooms for each property together
		if len(properties) == 0 || properties[len(properties)-1].PropertyID != entry.PropertyID {
			properties = append(properties, entry)
		}
		if roomID != nil {
			offer.RoomID = *roomID
			current := &properties[len(properties)-1]
			current.Rooms = append(current.Rooms, offer)
		}
	}
	return properties, rows.Err()
}
