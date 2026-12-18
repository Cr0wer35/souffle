-- The progress of the Mac's game, one total per account (`progress::record`): numbers, days, badges and hashes of apps;
-- never a text, never the name of an app. Each Mac sends what happened since its last send, as a batch with a random id:
-- a batch sent twice counts once. Everything goes with the account.
-- Texts are bounded twice what the api accepts (`no_text_without_a_limit`); how many rows an account holds (1,000 apps,
-- 100 badges, 50 styles) is counted by the api, under the lock of the account's row.

CREATE TABLE progress_accounts (
    account_id uuid PRIMARY KEY REFERENCES accounts (id) ON DELETE CASCADE,
    -- Raised by each reset: a batch made before it is refused.
    epoch integer NOT NULL DEFAULT 0 CHECK (epoch >= 0),
    -- 32 random bytes drawn once, the same on every Mac of the account: the apps are hashed with it.
    salt bytea NOT NULL CHECK (octet_length(salt) <= 64),
    words bigint NOT NULL DEFAULT 0 CHECK (words >= 0),
    dictations bigint NOT NULL DEFAULT 0 CHECK (dictations >= 0),
    -- Drawn by the Mac for its last reset: the same id sent again erases nothing more.
    last_reset_id uuid
);

-- A day that is here was active, even with no count (the Mac kept only the dates of its oldest days).
CREATE TABLE progress_days (
    account_id uuid NOT NULL REFERENCES progress_accounts (account_id) ON DELETE CASCADE,
    day date NOT NULL CHECK (day >= '2020-01-01'),
    words bigint NOT NULL CHECK (words >= 0),
    dictations bigint NOT NULL CHECK (dictations >= 0),
    PRIMARY KEY (account_id, day)
);

-- By kind of app ('mail', 'message'…), a key the server may not know yet.
CREATE TABLE progress_styles (
    account_id uuid NOT NULL REFERENCES progress_accounts (account_id) ON DELETE CASCADE,
    style text NOT NULL CHECK (octet_length(style) <= 80 AND style ~ '^[a-z0-9-]{1,40}$'),
    words bigint NOT NULL CHECK (words >= 0),
    dictations bigint NOT NULL CHECK (dictations >= 0),
    PRIMARY KEY (account_id, style)
);

-- The Mac's SHA-256 of an app's name with the account's salt, keyed again by the api with a secret kept out of the
-- database (HMAC-SHA256, in hex): counts the different apps across Macs, and a dump cannot name them.
CREATE TABLE progress_apps (
    account_id uuid NOT NULL REFERENCES progress_accounts (account_id) ON DELETE CASCADE,
    hash text NOT NULL CHECK (octet_length(hash) <= 128 AND hash ~ '^[0-9a-f]{64}$'),
    PRIMARY KEY (account_id, hash)
);

-- The first date a badge was earned, on any Mac.
CREATE TABLE progress_badges (
    account_id uuid NOT NULL REFERENCES progress_accounts (account_id) ON DELETE CASCADE,
    badge text NOT NULL CHECK (octet_length(badge) <= 80 AND badge ~ '^[a-z0-9-]{1,40}$'),
    earned_at timestamptz NOT NULL,
    PRIMARY KEY (account_id, badge)
);

-- The batches already counted, forgotten after 90 days by the nightly purge; at most 200 new ones a day per account.
CREATE TABLE progress_batches (
    account_id uuid NOT NULL REFERENCES progress_accounts (account_id) ON DELETE CASCADE,
    id uuid NOT NULL,
    received_at timestamptz NOT NULL DEFAULT now(),
    PRIMARY KEY (account_id, id)
);

CREATE INDEX progress_batches_received_at ON progress_batches (received_at);
