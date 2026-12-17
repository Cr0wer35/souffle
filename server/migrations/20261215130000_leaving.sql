-- Leaving a subscription, and the 14 days to change one's mind (`billing::stopping`, `billing::withdrawal`).

-- Still written over whole at each reading of Stripe, but the first one, which never goes back to empty.
ALTER TABLE customers
    -- When the half-price offer was first seen on one of its subscriptions: once per customer, ever.
    ADD COLUMN stay_taken_at timestamptz,
    -- The running subscription already has a discount: the offer would not be at the price it says.
    ADD COLUMN is_discounted boolean NOT NULL DEFAULT false,
    -- The end of the yearly period whose renewal was announced by e-mail (`billing::renewal`), never twice.
    ADD COLUMN renewal_noticed_for timestamptz;

-- What a customer may still give back, as Stripe said last: one row per purchase whose 14 days run.
CREATE TABLE withdrawable (
    -- `sub_…`, or `pi_…` for what was bought for life.
    purchase text PRIMARY KEY,
    stripe_id text NOT NULL REFERENCES customers (stripe_id) ON DELETE CASCADE,
    -- The first instant that is too late.
    closes_at timestamptz NOT NULL,
    -- What would go back to the card.
    cents bigint NOT NULL
);

CREATE INDEX withdrawable_stripe_id ON withdrawable (stripe_id);

-- What somebody asked, for the acknowledgement the law wants, and for a withdrawal to end even after a failure half-way.
-- No address here: it is read from the account when the e-mail leaves.
CREATE TABLE departures (
    id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    stripe_id text NOT NULL REFERENCES customers (stripe_id) ON DELETE CASCADE,
    -- stop or withdraw.
    action text NOT NULL,
    asked_at timestamptz NOT NULL,
    -- month, year, lifetime: what it was about.
    offers text[] NOT NULL,
    -- A stop: when the subscription ends.
    ends_at timestamptz,
    -- A withdrawal: what goes back, and how much.
    purchases text[] NOT NULL DEFAULT '{}',
    cents bigint NOT NULL DEFAULT 0,
    -- Done at Stripe, all of it. Empty while a withdrawal is under way.
    done_at timestamptz,
    mailed_at timestamptz,
    -- A stop that was taken back.
    undone_at timestamptz
);

CREATE INDEX departures_stripe_id ON departures (stripe_id);

-- Why people leave: counted by day, tied to nobody.
CREATE TABLE leaving_reasons (
    -- Europe/Paris.
    day date NOT NULL,
    action text NOT NULL,
    reason text NOT NULL,
    times integer NOT NULL,
    PRIMARY KEY (day, action, reason)
);

-- The link asked on the site, for who does not have the app any more. Only its SHA-256 is stored.
CREATE TABLE leaving_links (
    token_hash bytea PRIMARY KEY,
    account_id uuid NOT NULL REFERENCES accounts (id) ON DELETE CASCADE,
    expires_at timestamptz NOT NULL,
    -- What was done with it: it does nothing else.
    used_for text
);
