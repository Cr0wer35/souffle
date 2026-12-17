-- Accounts, single-use sign-in tokens, opaque sessions, and what support does by hand.
-- Append-only from the first deployment on: a released migration is never edited; a mistake is fixed by a new one.

CREATE TABLE accounts (
    id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    -- L'adresse tapée à la première connexion : celle que l'app montre.
    email text NOT NULL,
    -- The mailbox behind it (no +tag, no Gmail dots): one account per mailbox, however the address is written.
    mailbox text NOT NULL UNIQUE,
    -- What the account may use is computed from these three dates (`usage::access`), never stored.
    trial_ends_at timestamptz NOT NULL,
    free_until timestamptz,
    blocked_at timestamptz,
    created_at timestamptz NOT NULL DEFAULT now()
);

-- What outlives a deleted account, so that deleting it brings neither a new trial nor an end to a block.
-- The address is not here: only its HMAC, made with a secret that is not in this database.
CREATE TABLE trial_history (
    mailbox_hash bytea PRIMARY KEY,
    -- A returning person gets the same random id: the calls of the day stay counted.
    account_id uuid NOT NULL,
    trial_ends_at timestamptz NOT NULL,
    blocked_at timestamptz,
    deleted_at timestamptz NOT NULL DEFAULT now()
);

-- Un jeton par demande de lien : seuls les hachages SHA-256 du lien et du code sont gardés.
-- Keyed by address, not by account: the account is created on the first successful sign-in.
CREATE TABLE login_tokens (
    id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    email text NOT NULL,
    mailbox text NOT NULL,
    purpose text NOT NULL DEFAULT 'sign_in',
    -- Given to the app that asked, and to it alone: a code only works, or fails, with its own request.
    request_id uuid NOT NULL UNIQUE,
    token_hash bytea NOT NULL UNIQUE,
    code_hash bytea NOT NULL,
    -- Locks the code, never the link.
    wrong_codes integer NOT NULL DEFAULT 0,
    expires_at timestamptz NOT NULL,
    used_at timestamptz,
    created_at timestamptz NOT NULL DEFAULT now()
);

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

-- One row per action of `deploy/support.sh`. Goes with the account: the reason may say something about the person.
CREATE TABLE admin_actions (
    id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    account_id uuid NOT NULL REFERENCES accounts (id) ON DELETE CASCADE,
    action text NOT NULL,
    reason text NOT NULL,
    done_by text NOT NULL,
    at timestamptz NOT NULL DEFAULT now()
);

CREATE INDEX admin_actions_account_id ON admin_actions (account_id);
