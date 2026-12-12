-- One row per relayed call: numbers only, never a text, a prompt or an audio.
-- account_id survives the account as NULL so the totals stay right after a deletion (RGPD).

CREATE TABLE usage_events (
    id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    account_id uuid REFERENCES accounts (id) ON DELETE SET NULL,
    kind text NOT NULL,
    model text,
    seconds_allowed integer,
    seconds_reported integer,
    input_tokens integer,
    output_tokens integer,
    status text NOT NULL,
    at timestamptz NOT NULL DEFAULT now()
);

CREATE INDEX usage_events_account_id_at ON usage_events (account_id, at);
