-- How long a text call took, from our first query to the end of the answer. NULL: refused, still running, or older.
ALTER TABLE usage_events ADD COLUMN duration_ms integer;
