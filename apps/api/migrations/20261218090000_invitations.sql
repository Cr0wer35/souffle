-- A friend gets three months of Souffle from an admin (`auth::invitation`): a personal link, made in the back office, one
-- use. The friend gives the address he will sign in with on the site's page; at the first sign-in with it, or at once if
-- the account exists, `accounts.free_until` moves three months ahead.
-- The address is kept only as a keyed hash, gone once used or expired; the row goes twelve months after use or expiry.

CREATE TABLE invitations (
    id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    -- SHA-256 of the code after `#` in the link: the code itself is shown once, to the admin who made it.
    code_hash bytea NOT NULL UNIQUE,
    -- A first name, for the admin: who it is for.
    for_whom text NOT NULL,
    -- The mailbox of the admin who made it, as `SOUFFLE_ADMIN_EMAILS` knows it.
    made_by text NOT NULL,
    created_at timestamptz NOT NULL DEFAULT now(),
    -- 30 days to accept it; once accepted, 30 days from then to sign in.
    expires_at timestamptz NOT NULL,
    -- The first time an address was given.
    accepted_at timestamptz,
    -- HMAC of the mailbox given last (`HistoryKey`, prefix `invitation:`); none before it is accepted, once used or expired.
    mailbox_hash bytea,
    used_at timestamptz,
    -- Who got it. Deleting the account never fails on it.
    account_id uuid REFERENCES accounts (id) ON DELETE SET NULL,
    -- The end of the access it gave, once the e-mail a week before it left.
    end_warned_for timestamptz,
    CONSTRAINT invitations_lengths CHECK (
        octet_length(code_hash) <= 1024 AND octet_length(for_whom) <= 1024 AND octet_length(made_by) <= 1024
        AND octet_length(mailbox_hash) <= 1024
    )
);

CREATE INDEX invitations_waiting ON invitations (mailbox_hash) WHERE used_at IS NULL;
CREATE INDEX invitations_account_id ON invitations (account_id);
