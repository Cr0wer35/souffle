-- The sessions of the back office, apart from those of the app: one never opens what the other does.
-- An address rather than an account: reading the numbers takes no Souffle account.

CREATE TABLE admin_sessions (
    token_hash bytea PRIMARY KEY,
    mailbox text NOT NULL,
    expires_at timestamptz NOT NULL
);
