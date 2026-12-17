-- Who wants to hear the day Souffle exists on Windows (`windows::waitlist`), by double opt-in: an entry counts once its
-- link is confirmed. Unconfirmed, it goes within 48 hours; confirmed, after 24 months at most. Leaving deletes the row.

CREATE TABLE windows_waitlist (
    id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    -- Where the e-mails go, as typed (trimmed, lowercased).
    email text NOT NULL,
    -- One entry per mailbox (`auth::address`), however the address is written.
    mailbox text NOT NULL UNIQUE,
    -- Optional; « + » then digits only.
    phone text,
    -- SHA-256 of the link in the confirmation e-mail, and of the link to leave in every e-mail.
    confirm_hash bytea NOT NULL UNIQUE,
    leave_hash bytea NOT NULL UNIQUE,
    -- When the latest confirmation e-mail was asked for: its link lives 24 hours from there.
    created_at timestamptz NOT NULL DEFAULT now(),
    confirmed_at timestamptz
);

CREATE INDEX windows_waitlist_created_at ON windows_waitlist (created_at) WHERE confirmed_at IS NULL;
