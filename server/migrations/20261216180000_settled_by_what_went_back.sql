-- The final review of the money part (2026-12-16). A payment owed is settled by what went back, each part for its amount
-- only: refunds that succeeded, what was paid by hand, what the bank took back after a dispute it won. Settled by hand
-- used to settle it for good: a refund of Stripe's that came back afterwards was then never owed again.
-- None of these tables exists in production yet.

DROP VIEW payments_owed_standing;

ALTER TABLE payments_owed
    -- What the bank gave back after disputes it won, as Stripe says last: a dispute may be about a part of the payment.
    ADD COLUMN taken_back_cents bigint NOT NULL DEFAULT 0,
    -- Since when Stripe cannot give it back: two refunds failed, nothing is left of it there, or Stripe refuses, read
    -- after its refunds were. Empty again at the next turn that says otherwise. Only then may it be settled by hand.
    ADD COLUMN blocked_at timestamptz;
UPDATE payments_owed SET taken_back_cents = cents WHERE taken_back_at IS NOT NULL;
ALTER TABLE payments_owed DROP COLUMN taken_back_at;

-- What the bank had already taken back of a purchase still open: its `cents` are what is left to give.
ALTER TABLE withdrawable ADD COLUMN lost_cents bigint NOT NULL DEFAULT 0;

-- What each payment owed has become. `cents` is what was left of it when it became owed, what the bank had taken back
-- included. The api and `deploy/support.sh` read it from here alone.
CREATE VIEW payments_owed_standing AS
SELECT o.payment, o.departure_id, o.stripe_id, o.offer, o.cents,
       r.given_cents, h.by_hand_cents, o.taken_back_cents, r.waits,
       greatest(o.cents - r.given_cents - h.by_hand_cents - o.taken_back_cents, 0) AS left_cents,
       r.given_cents + h.by_hand_cents + o.taken_back_cents >= o.cents AS is_settled,
       -- By hand, never while a refund waits or may have left unseen.
       (o.blocked_at IS NOT NULL AND NOT r.waits
           AND r.given_cents + h.by_hand_cents + o.taken_back_cents < o.cents) AS can_settle
FROM payments_owed o
CROSS JOIN LATERAL (SELECT COALESCE(o.by_hand_cents, 0)::bigint AS by_hand_cents) h
CROSS JOIN LATERAL (
    SELECT COALESCE(sum(cents) FILTER (WHERE status = 'succeeded'), 0)::bigint AS given_cents,
           COALESCE(bool_or(status = 'pending'), false) AS waits
    FROM refunds WHERE payment = o.payment
) r;

-- `deploy/support.sh settle`: what is left of each blocked payment of a request (its id) or of one payment (`pi_…`) was
-- paid back outside Stripe. Added to what was settled by hand before; the reasons are kept one after the other.
CREATE FUNCTION settle_by_hand(target text, reason text, done_by text)
RETURNS TABLE (settled_request text, settled_payment text, settled_cents bigint)
LANGUAGE sql AS $$
    UPDATE payments_owed o
    SET by_hand_cents = COALESCE(o.by_hand_cents, 0) + s.left_cents,
        by_hand_at = now(),
        by_hand_note = concat_ws(' ; ', o.by_hand_note, settle_by_hand.reason),
        by_hand_by = settle_by_hand.done_by
    FROM payments_owed_standing s
    WHERE s.payment = o.payment AND s.can_settle
      AND (o.payment = settle_by_hand.target OR o.departure_id::text = settle_by_hand.target)
    RETURNING COALESCE(o.departure_id::text, 'paid for nothing'), o.payment, s.left_cents
$$;
