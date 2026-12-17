-- The closing reviews of the money part (2026-12-16). Once Stripe cannot give a payment back, or a part of it was
-- settled by hand, the api never asks Stripe for it again by itself: asked again without an amount, more went back than
-- was paid. `blocked_at` is lasting from now on; only `deploy/support.sh retry` lifts it, for one more ask.

ALTER TABLE payments_owed
    -- When the block was last lifted by hand (`retry_by_hand`): from then on one failed refund blocks it again.
    ADD COLUMN retried_at timestamptz;

-- The same view, with what `deploy/support.sh retry` may lift: a blocked payment no part of which was settled by hand.
CREATE OR REPLACE VIEW payments_owed_standing AS
SELECT o.payment, o.departure_id, o.stripe_id, o.offer, o.cents,
       r.given_cents, h.by_hand_cents, o.taken_back_cents, r.waits,
       greatest(o.cents - r.given_cents - h.by_hand_cents - o.taken_back_cents, 0) AS left_cents,
       t.is_settled,
       -- The bank holds it: accept the dispute at Stripe, never pay it by hand.
       (o.disputed_at IS NOT NULL AND NOT t.is_settled) AS is_disputed,
       -- By hand, never while a refund waits or may have left unseen, nor while the bank holds it.
       (o.blocked_at IS NOT NULL AND o.disputed_at IS NULL AND NOT r.waits AND NOT t.is_settled) AS can_settle,
       (o.blocked_at IS NOT NULL AND o.disputed_at IS NULL AND NOT r.waits AND NOT t.is_settled
           AND h.by_hand_cents = 0) AS can_retry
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

-- The same, its payments locked first: two at once count what is left once. Each statement of the function reads what
-- the one before it waited for.
CREATE OR REPLACE FUNCTION settle_by_hand(target text, reason text, done_by text)
RETURNS TABLE (settled_request text, settled_payment text, settled_cents bigint)
LANGUAGE sql AS $$
    SELECT 1 FROM payments_owed o
    WHERE o.payment = settle_by_hand.target OR o.departure_id::text = settle_by_hand.target
    ORDER BY o.payment FOR UPDATE;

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

-- `deploy/support.sh retry`: Stripe can give it back again (its refusal had a cause that is gone): the block of each
-- blocked payment of a request (its id) or of one payment (`pi_…`) is lifted, and the api asks Stripe once more, for what
-- is left. Never a payment a part of which was settled by hand: the card would give back what the transfer already did.
CREATE FUNCTION retry_by_hand(target text)
RETURNS TABLE (retried_request text, retried_payment text, left_cents bigint)
LANGUAGE sql AS $$
    SELECT 1 FROM payments_owed o
    WHERE o.payment = retry_by_hand.target OR o.departure_id::text = retry_by_hand.target
    ORDER BY o.payment FOR UPDATE;

    UPDATE payments_owed o
    SET blocked_at = NULL, retried_at = now(), refund_try = o.refund_try + 1
    FROM payments_owed_standing s
    WHERE s.payment = o.payment AND s.can_retry
      AND (o.payment = retry_by_hand.target OR o.departure_id::text = retry_by_hand.target)
    RETURNING COALESCE(o.departure_id::text, 'paid for nothing'), o.payment, s.left_cents
$$;

-- One living stop for a customer and an end: two events of Stripe at once about the same stop write one row, and one
-- e-mail leaves. Rows written twice before (test environments) keep the oldest.
UPDATE departures d SET undone_at = now()
WHERE d.action = 'stop' AND d.done_at IS NOT NULL AND d.undone_at IS NULL
  AND EXISTS (SELECT FROM departures o WHERE o.stripe_id = d.stripe_id AND o.action = 'stop' AND o.ends_at = d.ends_at
                  AND o.done_at IS NOT NULL AND o.undone_at IS NULL
                  AND (o.done_at, o.id) < (d.done_at, d.id));

CREATE UNIQUE INDEX departures_one_living_stop ON departures (stripe_id, ends_at)
    WHERE action = 'stop' AND done_at IS NOT NULL AND undone_at IS NULL;
