-- What is owed of a payment is all that was paid (2026-12-17). Until now it was what Stripe had left of it when it was
-- written owed: a refund made before, in the dashboard, was out of it for good, and when that refund failed later
-- (card closed), its amount was owed by nobody, in silence. Stripe lowers the charge's `amount_refunded` when a refund
-- fails (read at Stripe in test mode, API version 2026-11-18.endive): a payment is settled when Stripe has nothing left
-- of it, beyond what the bank took back and what was settled by hand, whoever asked for its refunds and whenever one
-- fails.

ALTER TABLE payments_owed
    -- All that was paid (`amount_captured`), as Stripe says: written by each turn that reads the payment, which keeps
    -- every refund of it in `refunds` first. Absent until one did: a request written while Stripe is away, a row of
    -- the image before. `cents` is then what is owed, as before.
    ADD COLUMN paid_cents bigint;

-- The same view, where what is owed is all that was paid, less what Stripe had already given back before and still
-- holds. `refunds_before` no longer takes anything out of what is owed for good: it only tells the refunds made before
-- from those given back for the request, so that what is said to the person (`cents`, `given_cents`) is what the
-- request gives back itself. One of them that fails is owed again, like any other.
CREATE OR REPLACE VIEW payments_owed_standing AS
SELECT o.payment, o.departure_id, o.stripe_id, o.offer, w.cents,
       r.given_cents, h.by_hand_cents, o.taken_back_cents, r.waits,
       greatest(w.cents - r.given_cents - h.by_hand_cents - o.taken_back_cents, 0) AS left_cents,
       t.is_settled,
       -- The bank holds it: accept the dispute at Stripe, never pay it by hand.
       (o.disputed_at IS NOT NULL AND NOT t.is_settled) AS is_disputed,
       -- By hand, never while a refund waits or may have left unseen, nor while the bank holds it.
       (o.blocked_at IS NOT NULL AND o.disputed_at IS NULL AND NOT r.waits AND NOT t.is_settled) AS can_settle,
       (o.blocked_at IS NOT NULL AND o.disputed_at IS NULL AND NOT r.waits AND NOT t.is_settled
           AND h.by_hand_cents = 0) AS can_retry,
       -- What Stripe had given back of it before it was owed, and still holds: waiting or left, not failed.
       r.before_cents
FROM payments_owed o
CROSS JOIN LATERAL (SELECT COALESCE(o.by_hand_cents, 0)::bigint AS by_hand_cents) h
CROSS JOIN LATERAL (
    SELECT COALESCE(sum(f.cents) FILTER (WHERE f.status = 'succeeded' AND NOT b.was_before), 0)::bigint AS given_cents,
           COALESCE(sum(f.cents) FILTER (WHERE f.status <> 'failed' AND b.was_before), 0)::bigint AS before_cents,
           -- One made before that waits holds nothing of the request: what is left of it is asked all the same.
           COALESCE(bool_or(f.status = 'pending' AND NOT b.was_before), false) AS waits
    FROM refunds f
    CROSS JOIN LATERAL (SELECT f.refund = ANY (COALESCE(o.refunds_before, '{}')) AS was_before) b
    WHERE f.payment = o.payment
) r
-- Not read yet: what the reading it was written from had left of it, no refund of before being kept.
CROSS JOIN LATERAL (SELECT COALESCE(o.paid_cents - r.before_cents, o.cents) AS cents) w
CROSS JOIN LATERAL (
    SELECT r.given_cents + h.by_hand_cents + o.taken_back_cents >= w.cents AS is_settled
) t;
