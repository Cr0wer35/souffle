-- Our answers to a feedback, sent by e-mail from the back office. Kept with the feedback, and gone with it: with the
-- account, and after 12 months (`feedback::record`). Written once the e-mail has left.

CREATE TABLE feedback_replies (
    id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    feedback_id uuid NOT NULL REFERENCES feedback (id) ON DELETE CASCADE,
    body text NOT NULL,
    -- The mailbox of the admin who sent it (`admin_sessions.mailbox`): admins need no account.
    sent_by text NOT NULL,
    sent_at timestamptz NOT NULL DEFAULT now()
);

CREATE INDEX feedback_replies_feedback_id ON feedback_replies (feedback_id, sent_at);
