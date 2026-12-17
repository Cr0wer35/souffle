-- Phase 7, redone (2026-12-16): access, money and acknowledgements apart, and each withdrawal on its own. None of these
-- tables exists in production yet: what is moved here is the test environment's.

-- Each payment we owe back, one row per payment for ever: no payment joins two requests. Owed by a withdrawal
-- (`departure_id`), or paid for nothing and given back by `billing::sync` (none). Whether it is settled is read from
-- `payments_owed_standing`, never stored apart.
CREATE TABLE payments_owed (
    -- `pi_…`.
    payment text PRIMARY KEY,
    stripe_id text NOT NULL REFERENCES customers (stripe_id) ON DELETE CASCADE,
    departure_id uuid REFERENCES departures (id) ON DELETE CASCADE,
    -- month, year or lifetime: what it bought.
    offer text NOT NULL,
    -- What was owed when it was asked.
    cents bigint NOT NULL,
    -- The refunds of this payment made from then on are ours (Stripe's clock may be a minute away).
    since timestamptz NOT NULL,
    -- In the idempotency key of its refunds: a new one once Stripe answered an error, which it would repeat under the
    -- same key, or once a refund failed.
    refund_try integer NOT NULL DEFAULT 1,
    -- A dispute lost: the bank gave the money back, nothing of ours to give.
    taken_back_at timestamptz,
    -- Paid back outside Stripe (a bank transfer), by `deploy/support.sh settle`: how much, when, why, by whom.
    by_hand_cents bigint,
    by_hand_at timestamptz,
    by_hand_note text,
    by_hand_by text,
    created_at timestamptz NOT NULL DEFAULT now()
);

CREATE INDEX payments_owed_departure_id ON payments_owed (departure_id);
CREATE INDEX payments_owed_stripe_id ON payments_owed (stripe_id);

INSERT INTO payments_owed (payment, stripe_id, departure_id, offer, cents, since, refund_try, taken_back_at)
SELECT p.payment, d.stripe_id, d.id, p.offer,
       COALESCE((SELECT max(r.cents) FROM refunds r WHERE r.departure_id = d.id AND r.payment = p.payment),
                CASE WHEN cardinality(d.purchases) = 1 THEN d.cents ELSE 0 END),
       d.asked_at, d.refund_try,
       CASE WHEN d.bank_took_some AND NOT EXISTS (SELECT FROM refunds r WHERE r.payment = p.payment
                                                      AND r.status = 'succeeded') THEN d.asked_at END
FROM departures d, unnest(d.purchases, d.offers) AS p (payment, offer)
WHERE d.action = 'withdraw' AND p.payment LIKE 'pi\_%'
ON CONFLICT (payment) DO NOTHING;

-- A refund belongs to the payment it gives back; the request is the payment's.
DELETE FROM refunds r WHERE NOT EXISTS (SELECT FROM payments_owed o WHERE o.payment = r.payment);
ALTER TABLE refunds
    DROP COLUMN departure_id,
    ADD CONSTRAINT refunds_payment_owed FOREIGN KEY (payment) REFERENCES payments_owed (payment) ON DELETE CASCADE;

-- What each payment owed has become: given back by Stripe (succeeded refunds), by hand, or taken back by the bank. The
-- api and `deploy/support.sh` read it from here alone.
CREATE VIEW payments_owed_standing AS
SELECT o.payment, o.departure_id, o.stripe_id, o.offer, o.cents,
       COALESCE(r.given, 0)::bigint AS given_cents,
       COALESCE(o.by_hand_cents, 0)::bigint AS by_hand_cents,
       COALESCE(r.waits, false) AS waits,
       o.taken_back_at IS NOT NULL AS taken_back,
       (o.taken_back_at IS NOT NULL OR o.by_hand_at IS NOT NULL OR COALESCE(r.given, 0) >= o.cents) AS is_settled
FROM payments_owed o
LEFT JOIN LATERAL (
    SELECT sum(cents) FILTER (WHERE status = 'succeeded') AS given, bool_or(status = 'pending') AS waits
    FROM refunds WHERE payment = o.payment
) r ON true;

-- A withdrawal: `done_at` once every payment it owes is settled (the money), `ended_at` once every subscription it ends
-- is over at Stripe (the access ended at the request already: `billing::sync` leaves out what is withdrawn).
ALTER TABLE departures ADD COLUMN ended_at timestamptz;
UPDATE departures SET ended_at = done_at WHERE action = 'withdraw';

-- Reasons are counted when asked, and never kept on a request: those not counted yet are counted now.
INSERT INTO leaving_reasons (day, action, reason, times)
SELECT date_trunc('month', asked_at AT TIME ZONE 'Europe/Paris')::date, action, reason, count(*)
FROM departures WHERE reason IS NOT NULL GROUP BY 1, 2, 3
ON CONFLICT (day, action, reason) DO UPDATE SET times = leaving_reasons.times + EXCLUDED.times;

-- Now in `payments_owed`, or gone.
ALTER TABLE departures
    DROP COLUMN reason,
    DROP COLUMN purchases,
    DROP COLUMN refund_try,
    DROP COLUMN bank_took_some;

-- The subscription that gives access, as Stripe said last: a withdrawal asked while Stripe is away ends its access here.
ALTER TABLE customers ADD COLUMN subscription text;
