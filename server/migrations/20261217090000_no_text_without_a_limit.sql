-- A limit on every column of any length, so on all the api's role may write: pg_dump holds a value whole in memory, and
-- one of 200 MB, which weighs two or three on the disk, ended every backup and with them every deploy.
-- In bytes, counted without reading the value. Twice what the api accepts at most at four bytes a character, and far more
-- than the rest ever weighs (an address is 254 bytes, an identifier of Stripe 255): no honest request meets one. What is
-- longer is refused whole, to the image before this one too.
-- A list is bounded in what it holds too: empty texts weigh nothing once joined.

ALTER TABLE accounts ADD CONSTRAINT accounts_lengths CHECK (
    octet_length(email) <= 1024 AND octet_length(mailbox) <= 1024 AND octet_length(source) <= 1024
);
ALTER TABLE trial_history ADD CONSTRAINT trial_history_lengths CHECK (octet_length(mailbox_hash) <= 1024);
ALTER TABLE login_tokens ADD CONSTRAINT login_tokens_lengths CHECK (
    octet_length(email) <= 1024 AND octet_length(mailbox) <= 1024 AND octet_length(purpose) <= 1024
    AND octet_length(token_hash) <= 1024 AND octet_length(code_hash) <= 1024
);
ALTER TABLE sessions ADD CONSTRAINT sessions_lengths CHECK (
    octet_length(token_hash) <= 1024 AND octet_length(device_name) <= 1024 AND octet_length(app_version) <= 1024
);
ALTER TABLE admin_sessions ADD CONSTRAINT admin_sessions_lengths CHECK (
    octet_length(token_hash) <= 1024 AND octet_length(mailbox) <= 1024
);
-- A reason is typed by hand (deploy/support.sh), which has no limit of its own but that of a command's argument.
ALTER TABLE admin_actions ADD CONSTRAINT admin_actions_lengths CHECK (
    octet_length(action) <= 1024 AND octet_length(reason) <= 1000000 AND octet_length(done_by) <= 1024
);
ALTER TABLE usage_events ADD CONSTRAINT usage_events_lengths CHECK (
    octet_length(kind) <= 1024 AND octet_length(model) <= 1024 AND octet_length(budget) <= 1024
    AND octet_length(status) <= 1024
);
ALTER TABLE alerts ADD CONSTRAINT alerts_lengths CHECK (octet_length(kind) <= 1024);

-- The api: 2,000 characters of a message, 20,000 of each text of a dictation, 5,000 of an answer.
ALTER TABLE feedback ADD CONSTRAINT feedback_lengths CHECK (
    octet_length(kind) <= 1024 AND octet_length(message) <= 16000 AND octet_length(heard) <= 160000
    AND octet_length(written) <= 160000 AND octet_length(app_version) <= 1024 AND octet_length(os_version) <= 1024
);
ALTER TABLE feedback_replies ADD CONSTRAINT feedback_replies_lengths CHECK (
    octet_length(body) <= 40000 AND octet_length(sent_by) <= 1024
);
ALTER TABLE windows_waitlist ADD CONSTRAINT windows_waitlist_lengths CHECK (
    octet_length(email) <= 1024 AND octet_length(mailbox) <= 1024 AND octet_length(phone) <= 1024
    AND octet_length(confirm_hash) <= 1024 AND octet_length(leave_hash) <= 1024
);

-- Payments. A list read at Stripe holds a hundred at most.
ALTER TABLE customers ADD CONSTRAINT customers_lengths CHECK (
    octet_length(stripe_id) <= 1024 AND octet_length(offer) <= 1024 AND octet_length(state) <= 1024
    AND octet_length(subscription) <= 1024
);
ALTER TABLE withdrawable ADD CONSTRAINT withdrawable_lengths CHECK (
    octet_length(purchase) <= 1024 AND octet_length(stripe_id) <= 1024 AND octet_length(offer) <= 1024
    AND octet_length(subscription) <= 1024
    AND cardinality(refunds_before) <= 1000 AND octet_length(array_to_string(refunds_before, '')) <= 300000
);
ALTER TABLE departures ADD CONSTRAINT departures_lengths CHECK (
    octet_length(stripe_id) <= 1024 AND octet_length(action) <= 1024
    AND cardinality(offers) <= 1000 AND octet_length(array_to_string(offers, '')) <= 300000
    AND cardinality(subscriptions) <= 1000 AND octet_length(array_to_string(subscriptions, '')) <= 300000
);
ALTER TABLE leaving_reasons ADD CONSTRAINT leaving_reasons_lengths CHECK (
    octet_length(action) <= 1024 AND octet_length(reason) <= 1024
);
ALTER TABLE leaving_links ADD CONSTRAINT leaving_links_lengths CHECK (
    octet_length(token_hash) <= 1024 AND octet_length(used_for) <= 1024
);
ALTER TABLE refunds ADD CONSTRAINT refunds_lengths CHECK (
    octet_length(refund) <= 1024 AND octet_length(payment) <= 1024 AND octet_length(offer) <= 1024
    AND octet_length(status) <= 1024
);
-- The note adds up the reasons of every settlement by hand.
ALTER TABLE payments_owed ADD CONSTRAINT payments_owed_lengths CHECK (
    octet_length(payment) <= 1024 AND octet_length(stripe_id) <= 1024 AND octet_length(offer) <= 1024
    AND octet_length(by_hand_note) <= 1000000 AND octet_length(by_hand_by) <= 1024
    AND cardinality(refunds_before) <= 1000 AND octet_length(array_to_string(refunds_before, '')) <= 300000
);
ALTER TABLE payments_settled_by_hand ADD CONSTRAINT payments_settled_by_hand_lengths CHECK (
    octet_length(payment) <= 1024
);
