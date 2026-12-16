#!/usr/bin/env bash
# What support does to an account, by hand, on the VPS. Every change leaves a row in admin_actions, with its reason and
# who did it. No HTTP route does this: it takes a shell on the server.
set -euo pipefail

usage() {
  cat >&2 <<'USAGE'
usage: support.sh find <part of an address>
       support.sh extend <address> <days> <reason>    more trial, from its end or from now
       support.sh free <address> <days> <reason>      wide limits for a friend or a tester; 0 ends it now
       support.sh block <address> <reason>
       support.sh unblock <address> <reason>
       support.sh block|unblock <deleted account id>  a deleted account, by the id « costs » shows
       support.sh costs [YYYY-MM-DD]                  the 20 most expensive accounts of a day in Paris, today by default
       support.sh refunds                             money owed back and not settled: each request, each payment
       support.sh settle <request id|pi_…> <reason>   paid back outside Stripe (a bank transfer): what is left of it
USAGE
  exit 2
}

# The SQL comes on stdin: psql only replaces :'name', quoted as it must be, when it reads a script.
run_sql() { # run_sql [-v name=value]…
  docker compose exec -T postgres psql -U souffle -d souffle -X -q -v ON_ERROR_STOP=1 "$@"
}

check_days() { # a whole number, ten years at most
  if ! [[ "$1" =~ ^[0-9]{1,4}$ ]] || [ "$((10#$1))" -gt 3650 ]; then
    echo "ERROR: not a number of days: $1" >&2
    exit 2
  fi
}

# change <address> <action> <reason> <days> <what to set>: the change and its row are one statement, both or neither.
change() {
  local address="$1" action="$2" reason="$3" days="$4" set="$5" changed
  [[ "$reason" =~ [^[:space:]] ]] || { echo "ERROR: a reason is needed" >&2; exit 2; }
  changed="$(
    run_sql -At -F ' | ' -v address="$address" -v action="$action" -v reason="$reason" -v days="$days" \
      -v done_by="${SUDO_USER:-$(id -un)}" <<SQL
WITH changed AS (
  UPDATE accounts SET $set
  WHERE lower(trim(:'address')) IN (email, mailbox)
  RETURNING id, email, trial_ends_at, free_until, blocked_at
), logged AS (
  INSERT INTO admin_actions (account_id, action, reason, done_by)
  SELECT id, :'action', :'reason', :'done_by' FROM changed
)
SELECT email, 'trial until ' || trial_ends_at::date, 'free until ' || COALESCE(free_until::date::text, '-'),
  CASE WHEN blocked_at IS NULL THEN 'not blocked' ELSE 'BLOCKED' END
FROM changed;
SQL
  )"
  [ -n "$changed" ] || { echo "ERROR: no account for $address; try: support.sh find <part of it>" >&2; exit 1; }
  echo "$action: $changed"
}

find_accounts() {
  run_sql -v part="$1" <<'SQL'
SELECT id, email, created_at::date AS created, trial_ends_at::date AS trial_until, free_until::date AS free_until,
  blocked_at::date AS blocked, (SELECT max(last_seen_at)::date FROM sessions s WHERE s.account_id = a.id) AS last_seen,
  (SELECT string_agg(at::date || ' ' || action || ' by ' || done_by || ': ' || reason, E'\n' ORDER BY at)
   FROM admin_actions l WHERE l.account_id = a.id) AS done
FROM accounts a
WHERE strpos(email, lower(trim(:'part'))) > 0 OR strpos(mailbox, lower(trim(:'part'))) > 0
ORDER BY created_at DESC LIMIT 20;
SQL
}

# block_deleted <id> <blocked_at>: someone who deleted the account to escape a block finds it waiting when they return.
# They may be back already, with the same id: their account changes too. No row in admin_actions: it names an account.
block_deleted() {
  local changed
  changed="$(run_sql -At -v id="$1" <<SQL
WITH back AS (
  UPDATE accounts SET blocked_at = $2 WHERE id::text = :'id' RETURNING email
)
UPDATE trial_history SET blocked_at = $2 WHERE account_id::text = :'id'
RETURNING account_id || COALESCE(' | already back as ' || (SELECT email FROM back), ' | not back yet')
  || CASE WHEN blocked_at IS NULL THEN ' | not blocked' ELSE ' | BLOCKED' END;
SQL
  )"
  [ -n "$changed" ] || { echo "ERROR: no deleted account $1" >&2; exit 1; }
  echo "$changed"
}

# « dollars » believes the seconds the app reported; « counted » does not (usage::budget). Far apart, the app may lie.
costs() {
  run_sql -v day="$1" <<'SQL'
WITH day AS (
  SELECT COALESCE(NULLIF(:'day', '')::date, (now() AT TIME ZONE 'Europe/Paris')::date)::timestamp AS starts
)
SELECT COALESCE(a.email, 'deleted ' || u.account_id, '(forgotten)') AS account,
  round(sum(cost_microdollars) / 1e6, 2) AS dollars, round(sum(unpaid_microdollars) / 1e6, 2) AS counted,
  count(*) FILTER (WHERE status = 'ok' AND kind = 'dictation') AS dictations,
  count(*) FILTER (WHERE status = 'ok' AND kind LIKE 'meeting%') AS meeting_tokens,
  count(*) FILTER (WHERE status = 'ok' AND kind = 'messages') AS texts,
  count(*) FILTER (WHERE status NOT IN ('ok', 'running')) AS refused
FROM usage_events u CROSS JOIN day LEFT JOIN accounts a ON a.id = u.account_id
WHERE u.at >= starts AT TIME ZONE 'Europe/Paris' AND u.at < (starts + interval '1 day') AT TIME ZONE 'Europe/Paris'
GROUP BY u.account_id, a.email
ORDER BY greatest(sum(cost_microdollars), sum(unpaid_microdollars)) DESC LIMIT 20;
SQL
}

# What is owed back and not settled, withdrawal by withdrawal (or paid for nothing), payment by payment. No address:
# the customer's is in Stripe's dashboard, under its cus_… id.
refunds() {
  run_sql <<'SQL'
SELECT COALESCE(d.id::text, 'paid for nothing') AS request,
  to_char(COALESCE(d.asked_at, o.since) AT TIME ZONE 'Europe/Paris', 'YYYY-MM-DD HH24:MI') AS asked,
  o.stripe_id AS customer, o.payment, o.offer, o.cents AS owed, s.given_cents AS by_stripe, s.by_hand_cents AS by_hand,
  CASE WHEN s.taken_back THEN 'taken back by the bank' WHEN s.is_settled THEN 'settled'
       WHEN s.waits THEN 'a refund waits' ELSE 'owed' END AS state,
  (SELECT count(*) FROM refunds r WHERE r.payment = o.payment AND r.status = 'failed') AS failed_refunds
FROM payments_owed o JOIN payments_owed_standing s USING (payment) LEFT JOIN departures d ON d.id = o.departure_id
WHERE NOT s.is_settled OR d.done_at IS NULL
ORDER BY COALESCE(d.asked_at, o.since), o.payment;
SQL
}

# settle <request id|pi_…> <reason>: what is left of each payment not settled, given back outside Stripe. Refused while a
# refund of it waits at Stripe: it may still leave, and the money would go twice. The api ends the request the next
# night (or at its next start) and writes « parti » with the amount settled.
settle() {
  local target="$1" reason="$2" waiting settled
  [[ "$reason" =~ [^[:space:]] ]] || { echo "ERROR: a reason is needed" >&2; exit 2; }
  waiting="$(run_sql -At -v target="$target" <<'SQL'
SELECT string_agg(payment, ' ') FROM payments_owed_standing
WHERE NOT is_settled AND waits AND (payment = :'target' OR departure_id::text = :'target');
SQL
  )"
  if [ -n "$waiting" ]; then
    echo "ERROR: a refund of $waiting waits at Stripe: top up the balance and it leaves, or settle once it failed" >&2
    exit 1
  fi
  settled="$(
    run_sql -At -F ' | ' -v target="$target" -v reason="$reason" -v done_by="${SUDO_USER:-$(id -un)}" <<'SQL'
UPDATE payments_owed o SET by_hand_cents = o.cents - s.given_cents, by_hand_at = now(), by_hand_note = :'reason',
  by_hand_by = :'done_by'
FROM payments_owed_standing s
WHERE s.payment = o.payment AND NOT s.is_settled AND (o.payment = :'target' OR o.departure_id::text = :'target')
RETURNING COALESCE(o.departure_id::text, 'paid for nothing'), o.payment, o.by_hand_cents || ' cents settled by hand';
SQL
  )"
  [ -n "$settled" ] || { echo "ERROR: nothing owed under $target; try: support.sh refunds" >&2; exit 1; }
  echo "$settled"
  echo "The request ends tonight, or at the api's next start (docker compose restart souffle-api), and « parti » leaves."
}

cd "$(dirname "$0")" # compose y lit .env, donc COMPOSE_FILE
case "${1:-}:$#" in
  find:2) find_accounts "$2" ;;
  extend:4)
    check_days "$3"
    change "$2" "extend by $3 days" "$4" "$3" "trial_ends_at = greatest(trial_ends_at, now()) + make_interval(days => :'days'::int)"
    ;;
  free:4)
    check_days "$3"
    change "$2" "free for $3 days" "$4" "$3" "free_until = now() + NULLIF(:'days'::int, 0) * interval '1 day'"
    ;;
  block:3) change "$2" block "$3" 0 "blocked_at = COALESCE(blocked_at, now())" ;;
  unblock:3) change "$2" unblock "$3" 0 "blocked_at = NULL" ;;
  block:2) block_deleted "$2" "COALESCE(blocked_at, now())" ;;
  unblock:2) block_deleted "$2" NULL ;;
  costs:1) costs "" ;;
  costs:2) costs "$2" ;;
  refunds:1) refunds ;;
  settle:3) settle "$2" "$3" ;;
  *) usage ;;
esac
