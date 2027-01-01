CREATE TABLE stores (
    id UUID PRIMARY KEY,
    name TEXT NOT NULL,
    webhook_url TEXT NOT NULL DEFAULT '',
    minutes INT NOT NULL DEFAULT 10 CHECK (minutes BETWEEN 1 AND 120), -- the countdown of the payment page
    key_hash BYTEA,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE TABLE pair_codes (
    code_hash BYTEA PRIMARY KEY,
    store_id UUID NOT NULL REFERENCES stores(id) ON DELETE CASCADE,
    expires_at TIMESTAMPTZ NOT NULL
);

CREATE TABLE devices (
    id UUID PRIMARY KEY,
    store_id UUID NOT NULL REFERENCES stores(id) ON DELETE CASCADE,
    name TEXT NOT NULL,
    key_hash BYTEA NOT NULL,
    health JSONB NOT NULL DEFAULT '{}',
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    last_seen_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    silent_at TIMESTAMPTZ, -- told the store about this silence
    removed_at TIMESTAMPTZ
);
CREATE INDEX devices_store ON devices (store_id, created_at DESC);
CREATE INDEX devices_seen ON devices (last_seen_at) WHERE removed_at IS NULL AND silent_at IS NULL;

CREATE TABLE payments (
    id UUID PRIMARY KEY,
    store_id UUID NOT NULL REFERENCES stores(id) ON DELETE CASCADE,
    token TEXT NOT NULL UNIQUE,
    reference TEXT NOT NULL,
    label TEXT NOT NULL,
    amount BIGINT NOT NULL CHECK (amount > 0), -- piasters
    accounts JSONB NOT NULL,
    contact JSONB NOT NULL DEFAULT '{}',
    return_url TEXT NOT NULL DEFAULT '',
    status TEXT NOT NULL DEFAULT 'pending' CHECK (status IN ('pending', 'paid', 'failed', 'cancelled')),
    claims TEXT[] NOT NULL DEFAULT '{}' CHECK (cardinality(claims) <= 3),
    deadline TIMESTAMPTZ, -- the end of the countdown; NULL until the customer opens the page
    expires_at TIMESTAMPTZ NOT NULL,
    paid_at TIMESTAMPTZ,
    paid_by TEXT NOT NULL DEFAULT '',
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    UNIQUE (store_id, reference)
);
CREATE INDEX payments_amount ON payments (store_id, amount); -- paid ones too: a transfer looks for the one confirmed by hand
CREATE INDEX payments_deadline ON payments (deadline) WHERE status = 'pending';

CREATE TABLE transfers (
    store_id UUID NOT NULL REFERENCES stores(id) ON DELETE CASCADE,
    id TEXT NOT NULL, -- made by the app from the message itself, so one message is one row for ever
    device_id UUID NOT NULL REFERENCES devices(id) ON DELETE CASCADE,
    amount BIGINT NOT NULL CHECK (amount > 0),
    last4 TEXT[] NOT NULL,
    sender TEXT NOT NULL,
    duplicate BOOLEAN NOT NULL DEFAULT FALSE, -- a second message about a transfer already here
    received_at TIMESTAMPTZ NOT NULL,
    payment_id UUID UNIQUE REFERENCES payments(id) ON DELETE CASCADE, -- one transfer pays one payment, once
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    PRIMARY KEY (store_id, id)
);
CREATE INDEX transfers_amount ON transfers (store_id, amount); -- used ones too: a second message about one transfer
CREATE INDEX transfers_recent ON transfers (store_id, received_at DESC);
CREATE INDEX transfers_device ON transfers (device_id, received_at DESC);

CREATE TABLE events (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    store_id UUID NOT NULL REFERENCES stores(id) ON DELETE CASCADE,
    type TEXT NOT NULL,
    object_id UUID NOT NULL, -- the payment or the phone; its state is read when the event is sent
    tries INT NOT NULL DEFAULT 0,
    next_at TIMESTAMPTZ DEFAULT NOW(), -- NULL: delivered, or given up
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);
CREATE INDEX events_due ON events (next_at) WHERE next_at IS NOT NULL;
CREATE INDEX events_old ON events (created_at);
