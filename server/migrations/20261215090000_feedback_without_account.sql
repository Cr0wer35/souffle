-- Feedback from someone without an account (their own keys): no account, and the address they gave to be answered, if any.
-- Kept 12 months like the others; it goes with no account, there being none.

ALTER TABLE feedback ALTER COLUMN account_id DROP NOT NULL;
ALTER TABLE feedback ADD COLUMN reply_to text;
