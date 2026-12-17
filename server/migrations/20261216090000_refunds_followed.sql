-- The reviews of phase 7 (2026-12-15): a refund is followed until the money arrives, a request made in time is never
-- forgotten, an e-mail the law wants is taken then sent, a purchase is a payment, a reason is counted by month.

-- Each refund asked at Stripe for a withdrawal, as Stripe said last (`billing::refund`). A payment has several when one
-- failed. What the answer, the e-mail and the log say is summed from here.
CREATE TABLE refunds (
    -- `re_…`.
    refund text PRIMARY KEY,
    departure_id uuid NOT NULL REFERENCES departures (id) ON DELETE CASCADE,
    -- `pi_…`.
    payment text NOT NULL,
    -- What that payment bought: month, year or lifetime.
    offer text NOT NULL,
    -- What this refund gives back.
    cents bigint NOT NULL,
    -- pending, succeeded or failed (Stripe's `canceled` is a failure, its `requires_action` waits).
    status text NOT NULL,
    created_at timestamptz NOT NULL DEFAULT now()
);

CREATE INDEX refunds_departure_id ON refunds (departure_id);
CREATE INDEX refunds_payment ON refunds (payment);

ALTER TABLE departures
    -- Why, until it is counted (`billing::reason`), then emptied in the same statement.
    ADD COLUMN reason text,
    -- The try of a withdrawal's refunds, in their idempotency key: a new one once Stripe answered an error, which it
    -- would repeat under the same key, or once a refund failed.
    ADD COLUMN refund_try integer NOT NULL DEFAULT 1,
    -- A withdrawal: the subscriptions it ends. A stop: the one it stops. `purchases` holds payments (`pi_…`) from now on.
    ADD COLUMN subscriptions text[] NOT NULL DEFAULT '{}',
    -- A payment of the withdrawal that the bank took back meanwhile: nothing of ours to give back for it.
    ADD COLUMN bank_took_some boolean NOT NULL DEFAULT false,
    -- Taken by a task to be written, empty again when it failed; taken too long ago, it was lost with its task.
    -- `mailed_at` is now the time it left.
    ADD COLUMN mail_taken_at timestamptz,
    -- A withdrawal not finished when asked: the e-mail that says it is received and under way left.
    ADD COLUMN receipt_mailed_at timestamptz;

-- The subscription a withdrawable payment belongs to; none for what was bought for life. The table is written over whole
-- at each reading of Stripe: its rows of before (`sub_…`) go at the next one.
ALTER TABLE withdrawable ADD COLUMN subscription text;

-- The yearly notice, taken by a task and not sent yet (`billing::renewal`): `renewal_noticed_for` is now set once it left.
ALTER TABLE customers ADD COLUMN renewal_notice_taken_at timestamptz;

-- Reasons are counted by month, on its first day: by day, a count of one could be matched with a departure's date.
CREATE TEMPORARY TABLE reasons_by_month AS
    SELECT date_trunc('month', day)::date AS day, action, reason, sum(times)::integer AS times
    FROM leaving_reasons GROUP BY 1, 2, 3;
DELETE FROM leaving_reasons;
INSERT INTO leaving_reasons (day, action, reason, times) SELECT day, action, reason, times FROM reasons_by_month;
DROP TABLE reasons_by_month;
