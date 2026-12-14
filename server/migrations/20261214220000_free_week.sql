-- After the trial, a free part counted by the week: the seven days that follow its first use. NULL before that use; a
-- week that is over is written over by the next one.
ALTER TABLE accounts ADD COLUMN free_week_started_at timestamptz;
