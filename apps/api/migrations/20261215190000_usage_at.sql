-- A call is dated when it is served, not when its transaction began: one that waited for its turn (`budget::one_decision_at_a_time`)
-- was dated before the free week the call served ahead of it had just started, and did not count.
ALTER TABLE usage_events ALTER COLUMN at SET DEFAULT clock_timestamp();
