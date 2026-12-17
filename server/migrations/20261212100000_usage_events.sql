-- One row per relayed call: numbers only, never a text, a prompt or an audio.

CREATE TABLE usage_events (
    id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    -- No foreign key: the calls of the day keep the random id of a deleted account until the nightly purge, so that
    -- coming back the same day brings no new allowance. The totals stay right without it (RGPD).
    account_id uuid,
    kind text NOT NULL,
    model text,
    seconds_allowed integer,
    seconds_reported integer,
    -- All the prompt, cache included.
    input_tokens integer,
    output_tokens integer,
    -- Provider price in millionths of a dollar, at the prices of the day of the call. A transcription token counts in
    -- full until its seconds are reported.
    cost_microdollars bigint NOT NULL DEFAULT 0,
    -- What the call takes from the daily budget of the accounts that do not pay (`usage::budget`). Written before the
    -- call, at the most it can cost, then corrected once it ends: calls running together cannot pass the budget.
    unpaid_microdollars bigint NOT NULL DEFAULT 0,
    -- Which of these budgets: 'trials' or 'testers'. NULL when the call was refused.
    budget text,
    status text NOT NULL,
    at timestamptz NOT NULL DEFAULT now()
);

CREATE INDEX usage_events_account_id_at ON usage_events (account_id, at);
-- The budget adds up the whole day before each call: refusals, which cost nothing, stay out of its way.
CREATE INDEX usage_events_unpaid_at ON usage_events (budget, at) INCLUDE (unpaid_microdollars)
    WHERE unpaid_microdollars > 0;

-- The e-mails sent to the admins, one a day at most for each kind.
CREATE TABLE alerts (
    day date NOT NULL,
    kind text NOT NULL,
    sent_at timestamptz NOT NULL DEFAULT now(),
    PRIMARY KEY (day, kind)
);
