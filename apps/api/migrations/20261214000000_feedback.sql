-- What people write to us from the app. Goes with the account, and after 12 months (`feedback::record`).

CREATE TABLE feedback (
    id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    account_id uuid NOT NULL REFERENCES accounts (id) ON DELETE CASCADE,
    -- 'bug', 'idea' or 'love'.
    kind text NOT NULL,
    message text NOT NULL,
    app_version text NOT NULL,
    os_version text NOT NULL,
    settled_at timestamptz,
    created_at timestamptz NOT NULL DEFAULT now()
);

CREATE INDEX feedback_account_id ON feedback (account_id, created_at);
CREATE INDEX feedback_created_at ON feedback (created_at);
