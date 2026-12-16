-- What is owed of a payment and what Stripe had already given back of it come from one answer of Stripe (2026-12-16):
-- the payment is read with its refunds, and no clock tells ours from the others. The last reading of a customer keeps
-- them with what was open then, so that a request written while Stripe is away owes an amount and leaves refunds out
-- that are of the same instant. `payments_owed.refunds_before` is from now on that list, never one read apart.

ALTER TABLE withdrawable
    -- The refunds (`re_…`) Stripe said with the payment when `cents` was read: already out of it. Absent on the rows
    -- written before this was kept (test environments), as on the payments owed from them: only the refunds that
    -- carry our name (`metadata[souffle_owed]`) then count as given back.
    ADD COLUMN refunds_before text[];
