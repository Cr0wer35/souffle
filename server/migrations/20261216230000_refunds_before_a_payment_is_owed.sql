-- The last checks of the money part (2026-12-16). What Stripe had already given back of a payment when it was written
-- owed is not ours: counted as given by us (any refund of the minute before), the person got that much less, told « en
-- entier ».

ALTER TABLE payments_owed
    -- The refunds (`re_…`) Stripe listed for the payment when it was written owed, read right after the payment itself:
    -- never counted as given back for it. Empty when there was none; absent when Stripe could not be read then (a
    -- request written while it was away): the refunds made before `since` are then the ones left out.
    ADD COLUMN refunds_before text[];
