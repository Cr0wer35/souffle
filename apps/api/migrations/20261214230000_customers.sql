-- Who pays. One Stripe customer per account, opened by the api at the first visit to the payment page.
-- `offer`, `state`, `ends_at`, `paid_until` and `lifetime_at` are what Stripe said last, written over whole at each reading
-- (`billing::sync`): never edited by hand, never computed from an event.
CREATE TABLE customers (
    stripe_id text PRIMARY KEY,
    -- Not a foreign key: the row stays after the account, whose random id comes back with the person (`trial_history`).
    -- What was paid once, for life, is found again.
    account_id uuid UNIQUE,
    -- The running subscription: month or year; active, ending or card_refused.
    offer text,
    state text,
    -- The date to show: next payment, end, or end of the grace days.
    ends_at timestamptz,
    -- The date that gives access, a little later than the one shown while the subscription renews by itself.
    paid_until timestamptz,
    lifetime_at timestamptz,
    -- When the last reading started. An older one that ends late changes nothing.
    read_at timestamptz NOT NULL DEFAULT now(),
    created_at timestamptz NOT NULL DEFAULT now()
);
