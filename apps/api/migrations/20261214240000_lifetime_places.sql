-- A place of the launch offer, once taken, never comes back for sale: refunded or disputed, it stays counted. `lifetime_at`
-- goes when the money goes back, this one does not.
ALTER TABLE customers ADD COLUMN place_taken_at timestamptz;
UPDATE customers SET place_taken_at = lifetime_at;
