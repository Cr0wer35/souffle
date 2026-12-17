-- Invented people and messages, to see the back office filled on this Mac. For an empty local database only.
INSERT INTO accounts (email, mailbox, trial_ends_at, free_until, blocked_at, created_at, source)
SELECT name || '@exemple.fr', name || '@exemple.fr', now() - n * interval '1 day' + interval '15 days',
       CASE WHEN n = 3 THEN now() + interval '60 days' END, CASE WHEN n = 20 THEN now() - interval '9 days' END,
       now() - n * interval '1 day' - interval '3 hours',
       (ARRAY['google', 'word_of_mouth', 'google', 'linkedin', 'word_of_mouth', NULL, 'article', 'google', 'association',
           NULL, 'other'])[1 + n % 11]
FROM unnest(ARRAY['claire', 'karim', 'nadia', 'leo', 'ines', 'paul', 'sarah', 'hugo', 'amel', 'jules', 'lina', 'marc',
    'elodie', 'samir', 'rose', 'theo', 'yasmine', 'louis', 'fatou', 'gabin', 'manon', 'bilal', 'alice', 'oscar',
    'jeanne', 'noe', 'salome', 'ilan', 'camille', 'victor']) WITH ORDINALITY AS people (name, n);

-- Each works some days, less at the week-end, and dictates nine times between 8 and 20.
WITH worked AS MATERIALIZED (
    SELECT a.id, day, random() AS luck
    FROM accounts a
    CROSS JOIN generate_series(date_trunc('day', now()) - interval '89 days', now(), interval '1 day') AS day
    WHERE day >= a.created_at
), dictated AS MATERIALIZED (
    SELECT id, day + interval '8 hours' + random() * interval '12 hours' AS at, 3000 + (random() * 6000)::int AS cost
    FROM worked CROSS JOIN generate_series(1, 9)
    WHERE luck < CASE WHEN extract(isodow FROM day) > 5 THEN 0.3 ELSE 0.75 END
)
INSERT INTO usage_events (account_id, kind, seconds_allowed, seconds_reported, cost_microdollars, unpaid_microdollars, budget, status, at)
SELECT id, 'dictation', 600, 20 + (random() * 90)::int, cost, cost, 'trials',
       CASE WHEN random() < 0.01 THEN 'upstream_unavailable' ELSE 'ok' END, at
FROM dictated WHERE at <= now();

-- Who pays, after the trial. Their calls leave the shared budgets.
INSERT INTO customers (stripe_id, account_id, offer, state, ends_at, paid_until, lifetime_at)
SELECT 'cus_demo_' || n, id, CASE WHEN n % 5 = 0 THEN NULL WHEN n % 3 = 0 THEN 'year' ELSE 'month' END,
       CASE WHEN n % 5 = 0 THEN NULL WHEN n = 7 THEN 'card_refused' WHEN n = 8 THEN 'ending' ELSE 'active' END,
       CASE WHEN n % 5 = 0 THEN NULL ELSE now() + interval '12 days' END,
       CASE WHEN n % 5 = 0 THEN NULL ELSE now() + interval '15 days' END,
       CASE WHEN n % 5 = 0 THEN now() - interval '20 days' END
FROM (SELECT id, row_number() OVER (ORDER BY created_at) AS n FROM accounts) AS oldest WHERE n <= 10;
UPDATE usage_events SET budget = NULL WHERE account_id IN (SELECT account_id FROM customers);
UPDATE usage_events SET budget = 'free' WHERE budget IS NOT NULL AND account_id IN (
    SELECT id FROM accounts WHERE trial_ends_at < now());

-- The clean-up of each dictation, a bad day nine days ago.
INSERT INTO usage_events (account_id, kind, model, cost_microdollars, budget, status, duration_ms, at)
SELECT account_id, 'messages', 'claude-haiku-5-5', 400, budget, CASE WHEN luck < 0.004 THEN 'daily_limit_reached' ELSE 'ok' END,
       (380 + luck * 420 + CASE WHEN luck > 0.94 THEN 900 ELSE 0 END)
           * CASE WHEN at::date = current_date - 9 THEN 1.7 ELSE 1 END, at
FROM (SELECT account_id, budget, at, random() AS luck FROM usage_events WHERE status = 'ok') AS dictated;

INSERT INTO sessions (account_id, token_hash, device_name, app_version)
SELECT id, sha256(mailbox::bytea), 'Mac', (ARRAY['1.0.2', '1.0.2', '1.0.2', '1.0.1', '1.0.0'])[1 + (random() * 4)::int] FROM accounts;

INSERT INTO feedback (account_id, kind, message, app_version, os_version, created_at, settled_at)
SELECT a.id, f.kind, f.message, '1.0.2', '27.0', now() - f.ago, CASE WHEN f.settled THEN now() - f.ago / 2 END
FROM (VALUES
    ('claire', 'bug', 'Quand je dicte dans Notes, la première phrase perd sa majuscule.', interval '20 minutes', false),
    ('karim', 'idea', E'Pouvoir dicter en espagnol avec ma belle-famille.\n\nOu au moins reconnaître les prénoms espagnols.', interval '1 day', false),
    ('nadia', 'bug', 'Après une réunion, la musique ne revient pas toujours. <script>document.title = "raté"</script><img src=x onerror="document.title=''raté''">', interval '1 day 4 hours', false),
    ('leo', 'love', 'J’ai répondu à tous mes mails dans le train. Merci !', interval '3 days', false),
    ('ines', 'idea', 'Un raccourci pour ma signature selon l’app.', interval '4 days', false),
    ('paul', 'bug', 'La pastille reste à l’écran après la mise en veille.', interval '12 days', true)
) AS f (who, kind, message, ago, settled) JOIN accounts a ON a.mailbox = f.who || '@exemple.fr';

INSERT INTO feedback (account_id, kind, message, heard, written, app_version, os_version, created_at)
SELECT id, 'dictation', 'On se voit chez Maëlle à 14 h.', 'on se voit chez Maëlle à quatorze heures', 'On se voit chez ma elle à 14 h.',
       '1.0.2', '27.0', now() - interval '5 minutes'
FROM accounts WHERE mailbox = 'lina@exemple.fr';

INSERT INTO leaving_reasons (day, action, reason, times)
SELECT (now() AT TIME ZONE 'Europe/Paris')::date - ago, action, reason, times
FROM (VALUES
    (2, 'stop', 'little_use', 2), (5, 'stop', 'too_expensive', 1), (9, 'stop', 'unsaid', 2),
    (11, 'stop', 'missing_feature', 1), (4, 'withdraw', 'works_badly', 1), (16, 'withdraw', 'little_use', 1)
) AS l (ago, action, reason, times);

INSERT INTO windows_waitlist (email, mailbox, confirm_hash, leave_hash, confirmed_at)
SELECT n || '@exemple.fr', n || '@exemple.fr', sha256(('confirm' || n)::bytea), sha256(('leave' || n)::bytea), now()
FROM generate_series(1, 14) AS n;
