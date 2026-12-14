BEGIN;

CREATE TABLE IF NOT EXISTS bookings (
    id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    room_id uuid NOT NULL REFERENCES rooms (id),
    user_id text NOT NULL,
    idempotency_key uuid NOT NULL,
    check_in date NOT NULL,
    check_out date NOT NULL CHECK (check_out > check_in),
    guests integer NOT NULL CHECK (guests > 0),
    status text NOT NULL DEFAULT 'pending_payment'
        CHECK (status IN ('pending_payment', 'confirmed', 'payment_failed')),
    hold_expires_at timestamptz NOT NULL DEFAULT (statement_timestamp() + interval '15 minutes'),
    nightly_price_cents integer NOT NULL CHECK (nightly_price_cents >= 0),
    fees_cents integer NOT NULL CHECK (fees_cents >= 0),
    pay_at_property_cents integer NOT NULL CHECK (pay_at_property_cents BETWEEN 0 AND fees_cents),
    refundable_deposit_cents integer NOT NULL CHECK (refundable_deposit_cents >= 0),
    UNIQUE (user_id, idempotency_key)
);

CREATE INDEX IF NOT EXISTS bookings_room_dates_idx ON bookings (room_id, check_in, check_out)
    WHERE status IN ('pending_payment', 'confirmed');

COMMIT;
