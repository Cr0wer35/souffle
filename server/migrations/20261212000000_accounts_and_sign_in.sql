-- Accounts, single-use sign-in tokens and opaque sessions.
-- Append-only: a released migration is never edited; a mistake is fixed by a new migration.

CREATE TABLE accounts (
    id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    email text NOT NULL UNIQUE,
    plan text NOT NULL DEFAULT 'trial',
    trial_ends_at timestamptz NOT NULL,
    created_at timestamptz NOT NULL DEFAULT now()
);

-- Un jeton par demande de lien : seuls les hachages SHA-256 du lien et du code sont gardés.
-- Keyed by e-mail, not by account: the account is created on the first successful sign-in.
CREATE TABLE login_tokens (
    id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    email text NOT NULL,
    purpose text NOT NULL DEFAULT 'sign_in',
    token_hash bytea NOT NULL UNIQUE,
    code_hash bytea NOT NULL,
    failed_attempts integer NOT NULL DEFAULT 0,
    expires_at timestamptz NOT NULL,
    used_at timestamptz,
    created_at timestamptz NOT NULL DEFAULT now()
);

CREATE INDEX login_tokens_email_created_at ON login_tokens (email, created_at DESC);

CREATE TABLE sessions (
    id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    account_id uuid NOT NULL REFERENCES accounts (id) ON DELETE CASCADE,
    token_hash bytea NOT NULL UNIQUE,
    device_name text NOT NULL,
    app_version text NOT NULL,
    created_at timestamptz NOT NULL DEFAULT now(),
    last_seen_at timestamptz NOT NULL DEFAULT now()
);

CREATE INDEX sessions_account_id ON sessions (account_id);
