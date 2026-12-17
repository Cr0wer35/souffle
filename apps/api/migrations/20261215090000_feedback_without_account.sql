-- Feedback from someone without an account (their own keys): no account, so no address either; nobody is answered.
-- Kept 12 months like the others.

ALTER TABLE feedback ALTER COLUMN account_id DROP NOT NULL;
