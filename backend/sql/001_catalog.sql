BEGIN;

CREATE TABLE IF NOT EXISTS properties (
    id uuid PRIMARY KEY,
    title text NOT NULL,
    city text NOT NULL,
    property_type text NOT NULL CHECK (property_type IN ('hotel', 'apartment', 'coliving')),
    description text NOT NULL,
    has_verified_workspace boolean,
    is_demo boolean NOT NULL DEFAULT false
);

CREATE TABLE IF NOT EXISTS rooms (
    id uuid PRIMARY KEY,
    property_id uuid NOT NULL REFERENCES properties (id),
    name text NOT NULL,
    capacity integer NOT NULL CHECK (capacity > 0),
    nightly_price_cents integer NOT NULL CHECK (nightly_price_cents >= 0),
    fees_cents integer NOT NULL CHECK (fees_cents >= 0),
    pay_at_property_cents integer NOT NULL CHECK (pay_at_property_cents BETWEEN 0 AND fees_cents),
    refundable_deposit_cents integer NOT NULL CHECK (refundable_deposit_cents >= 0)
);

CREATE TABLE IF NOT EXISTS room_availability (
    room_id uuid NOT NULL REFERENCES rooms (id),
    night date NOT NULL,
    PRIMARY KEY (room_id, night)
);

CREATE TABLE IF NOT EXISTS wifi_verifications (
    id uuid PRIMARY KEY,
    property_id uuid NOT NULL REFERENCES properties (id),
    download_mbps integer NOT NULL CHECK (download_mbps > 0),
    measured_at timestamptz NOT NULL,
    source text NOT NULL
);

CREATE INDEX IF NOT EXISTS rooms_property_id_idx ON rooms (property_id);
CREATE INDEX IF NOT EXISTS wifi_verifications_latest_idx ON wifi_verifications (property_id, measured_at DESC);

COMMIT;
