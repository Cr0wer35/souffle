-- What was bought, for a withdrawal asked while Stripe does not answer: its acknowledgement says it.
-- The table is written over whole at each reading of Stripe; the default is only for the rows already there.
ALTER TABLE withdrawable ADD COLUMN offer text NOT NULL DEFAULT 'month';
ALTER TABLE withdrawable ALTER COLUMN offer DROP DEFAULT;
