-- The second final review of the money part (2026-12-16). A payment the bank disputes is never settled by hand: the
-- bank may give it back itself, and the money would leave twice. And what was given back outside Stripe is remembered
-- for good: nothing at Stripe says it, and the request that does is forgotten after three years.

ALTER TABLE payments_owed
    -- Since when the bank holds it, as its last turn at Stripe found (`billing::refund`): an open dispute. Empty again
    -- at the next turn that finds none. Never beside `blocked_at`.
    ADD COLUMN disputed_at timestamptz;

-- What outlives the three years of a request: that a payment was given back outside Stripe. Without it, once the
-- request is forgotten, a lifetime payment would give its access again, and a payment made for nothing would be refunded
-- by card a second time. The payment's id at Stripe and the day, nothing else: no customer, no amount, no reason.
CREATE TABLE payments_settled_by_hand (
    -- `pi_…`.
    payment text PRIMARY KEY,
    settled_at timestamptz NOT NULL DEFAULT now()
);

INSERT INTO payments_settled_by_hand (payment, settled_at)
SELECT payment, by_hand_at FROM payments_owed WHERE by_hand_at IS NOT NULL;

DROP FUNCTION settle_by_hand(text, text, text);
DROP VIEW payments_owed_standing;

-- What each payment owed has become. `cents` is what was left of it when it became owed, what the bank had taken back
-- included. The api and `deploy/support.sh` read it from here alone.
CREATE VIEW payments_owed_standing AS
SELECT o.payment, o.departure_id, o.stripe_id, o.offer, o.cents,
       r.given_cents, h.by_hand_cents, o.taken_back_cents, r.waits,
       greatest(o.cents - r.given_cents - h.by_hand_cents - o.taken_back_cents, 0) AS left_cents,
       t.is_settled,
       -- The bank holds it: accept the dispute at Stripe, never pay it by hand.
       (o.disputed_at IS NOT NULL AND NOT t.is_settled) AS is_disputed,
       -- By hand, never while a refund waits or may have left unseen, nor while the bank holds it.
       (o.blocked_at IS NOT NULL AND o.disputed_at IS NULL AND NOT r.waits AND NOT t.is_settled) AS can_settle
FROM payments_owed o
CROSS JOIN LATERAL (SELECT COALESCE(o.by_hand_cents, 0)::bigint AS by_hand_cents) h
CROSS JOIN LATERAL (
    SELECT COALESCE(sum(cents) FILTER (WHERE status = 'succeeded'), 0)::bigint AS given_cents,
           COALESCE(bool_or(status = 'pending'), false) AS waits
    FROM refunds WHERE payment = o.payment
) r
CROSS JOIN LATERAL (
    SELECT r.given_cents + h.by_hand_cents + o.taken_back_cents >= o.cents AS is_settled
) t;

-- `deploy/support.sh settle`: what is left of each blocked payment of a request (its id) or of one payment (`pi_…`) was
-- paid back outside Stripe. Added to what was settled by hand before, the reasons kept one after the other; and
-- remembered for good.
CREATE FUNCTION settle_by_hand(target text, reason text, done_by text)
RETURNS TABLE (settled_request text, settled_payment text, settled_cents bigint)
LANGUAGE sql AS $$
    WITH settled AS (
        UPDATE payments_owed o
        SET by_hand_cents = COALESCE(o.by_hand_cents, 0) + s.left_cents,
            by_hand_at = now(),
            by_hand_note = concat_ws(' ; ', o.by_hand_note, settle_by_hand.reason),
            by_hand_by = settle_by_hand.done_by
        FROM payments_owed_standing s
        WHERE s.payment = o.payment AND s.can_settle
          AND (o.payment = settle_by_hand.target OR o.departure_id::text = settle_by_hand.target)
        RETURNING COALESCE(o.departure_id::text, 'paid for nothing') AS request, o.payment, s.left_cents
    ), remembered AS (
        INSERT INTO payments_settled_by_hand (payment) SELECT payment FROM settled
        ON CONFLICT (payment) DO NOTHING
    )
    SELECT request, payment, left_cents FROM settled
$$;
