#!/usr/bin/env bash
# Proves backup.sh, alert.sh, restore-check.sh, restore.sh, support.sh and the Caddy setup on a throwaway copy of the
# VPS configuration:
# its own compose project, ports, image tag and folders, all removed at the end. Needs Docker and curl only (rclone
# runs from its image), calls nothing outside. Usage: server/deploy/test.sh
set -euo pipefail
cd "$(dirname "$0")"

work="$(mktemp -d)"
https_port="${SOUFFLE_TEST_HTTPS_PORT:-18443}"
export COMPOSE_PROJECT_NAME=souffle-deploy-test SOUFFLE_API_TAG=deploy-test
export COMPOSE_FILE="compose.yaml:compose.vps.yaml:$work/ports.yaml"
export SOUFFLE_DOMAIN=localhost SOUFFLE_PUBLIC_URL=https://localhost SOUFFLE_MAIL_FROM=souffle@example.fr
export SOUFFLE_SECRETS_DIR="$work/secrets" SOUFFLE_BACKUP_DIR="$work/backups" SOUFFLE_BACKUP_KEEP_DAYS=14
export SOUFFLE_BACKUP_REMOTE="" SOUFFLE_EUR_PER_USD=0.86 SOUFFLE_ADMIN_EMAILS="admin@example.fr, second@example.fr"
# What Caddy says to the api on each request; and few sign-ins per address, to see whose address a request counts under.
export SOUFFLE_PROXY_SECRET=a-proxy-secret-for-this-test-only-0123456789 SOUFFLE_SIGN_INS_PER_IP_PER_HOUR=3
mkdir -p "$work"/{bin,secrets,backups,remote,server}

clean_up() {
  docker compose down -v >/dev/null 2>&1 || true
  docker image rm souffle-api:deploy-test >/dev/null 2>&1 || true
  cd / && rm -rf "$work"
}
trap clean_up EXIT

cat >"$work/ports.yaml" <<YAML
services:
  caddy:
    ports: !override ["127.0.0.1:$https_port:443"]
YAML
printf test-password >"$work/secrets/postgres.password"
printf 'postgres://souffle:test-password@postgres:5432/souffle' >"$work/secrets/database.url"
for name in brevo elevenlabs anthropic; do printf "fake-$name" >"$work/secrets/$name.key"; done
printf 'a-trial-history-key-for-this-test-only' >"$work/secrets/trial-history.key"

# Le vrai rclone, sans l'installer : mêmes chemins dans le conteneur que dehors.
cat >"$work/bin/rclone" <<RCLONE
#!/bin/sh
exec docker run --rm --user "$(id -u):$(id -g)" -v "$work:$work" rclone/rclone:1 --config /dev/null "\$@"
RCLONE
# Rien ne part chez Brevo : l'appel est noté, arguments puis entrée standard. Le reste va au vrai curl.
cat >"$work/bin/curl" <<CURL
#!/bin/sh
case "\$*" in
  *api.brevo.com*) { echo "\$*"; cat; } >>"$work/brevo"; exit 0 ;;
  *) exec "$(command -v curl)" "\$@" ;;
esac
CURL
chmod +x "$work/bin/rclone" "$work/bin/curl"
export PATH="$work/bin:$PATH"

passed=0
check() { # check <what> <expected> <actual>
  if [ "$2" != "$3" ]; then
    echo "FAILED: $1: expected '$2', got '$3'" >&2
    exit 1
  fi
  passed=$((passed + 1))
  echo "ok: $1"
}
exit_code() { "$@" >"$work/out" 2>&1 && echo 0 || echo $?; }
fails() { [ "$(exit_code "$@")" != 0 ] && echo yes || echo no; }
says() { grep -q -- "$1" "$work/out" && echo yes || echo no; }
exists() { [ -e "$1" ] && echo yes || echo no; }
sql() { docker compose exec -T postgres psql -U souffle -d "${2:-souffle}" -tAc "$1"; }
add_account() { sql "INSERT INTO accounts (email, mailbox, trial_ends_at) VALUES ('$1', '$1', now())" >/dev/null; }
accounts() { sql 'SELECT count(*) FROM accounts' "${1:-souffle}"; }
days_ago() { date -u -v-"$1"d +"$2" 2>/dev/null || date -u -d "$1 days ago" +"$2"; }
dump_name() { echo "souffle-$(days_ago "$1" %Y-%m-%dT%H%M%SZ).dump"; } # dump_name <age in days>
aged_file() { # aged_file <path> <days>
  mkdir -p "$(dirname "$1")"
  TZ=UTC touch -t "$(days_ago "$2" %Y%m%d%H%M)" "$1"
}
nightly_dumps() { # nightly_dumps <folder> <youngest> <oldest>
  local age
  for age in $(seq "$2" "$3"); do aged_file "$1/$(dump_name "$age")" "$age"; done
}
dumps_in() { find "$1" -maxdepth 1 -name 'souffle-2*.dump' | wc -l | tr -d ' '; }
newest_dump() { find "$SOUFFLE_BACKUP_DIR" -name 'souffle-2*.dump' | sort | tail -1; }
new_folders() { # new_folders <scenario>: this scenario's own dumps, here and off the VPS
  export SOUFFLE_BACKUP_DIR="$work/$1/here" SOUFFLE_BACKUP_REMOTE="$work/$1/remote"
  mkdir -p "$SOUFFLE_BACKUP_DIR" "$SOUFFLE_BACKUP_REMOTE"
}

alerts() { if [ -e "$work/brevo" ]; then grep -c api.brevo.com "$work/brevo"; else echo 0; fi; }
# Ce que l'api lit, compose doit le passer ; sauf l'adresse d'écoute, fixe dans le conteneur.
not_passed() {
  local name
  for name in $(grep -oE '"SOUFFLE_[A-Z_]+"' ../src/config.rs | tr -d '"' | sort -u); do
    [ "$name" = SOUFFLE_BIND ] || grep -q "^ *$name:" compose.yaml || echo "$name"
  done
}
check "compose passes every setting the api reads" "" "$(not_passed)"

docker compose build api
# La suite tourne sur une copie : un scénario modifie le Caddyfile.
cp -R . "$work/server/deploy"
cd "$work/server/deploy"
docker compose up -d --no-build --wait
for name in camille dominique sacha; do add_account "$name@example.fr"; done

echo "--- a backup and its check"
check "backup succeeds without an off-VPS target" 0 "$(exit_code ./backup.sh)"
check "and warns about it" yes "$(says 'WARNING: NO COPY OFF THE VPS')"
dump="$(newest_dump)"
check "a fresh dump restores with the same counts" 0 "$(exit_code ./restore-check.sh "$dump")"
check "three accounts on both sides" yes "$(says 'accounts: restored 3, live 3')"
add_account claude@example.fr
check "a dump that differs from the live database is refused" 1 "$(exit_code ./restore-check.sh "$dump")"
docker run -d --name souffle-restore-check postgres:17 true >/dev/null
check "a container left by a killed check does not block the next one" 1 "$(exit_code ./restore-check.sh "$dump")"

echo "--- an ordinary night"
new_folders ordinary
nightly_dumps "$SOUFFLE_BACKUP_DIR" 1 20
nightly_dumps "$SOUFFLE_BACKUP_REMOTE" 1 20
aged_file "$SOUFFLE_BACKUP_REMOTE/somebody-else.txt" 15
aged_file "$SOUFFLE_BACKUP_REMOTE/archive/$(dump_name 15)" 15
archived="$SOUFFLE_BACKUP_REMOTE/archive"
check "backup succeeds with an off-VPS target" 0 "$(exit_code ./backup.sh)"
check "without the warning" no "$(says WARNING)"
check "the copy is the dump" 0 "$(exit_code cmp "$(newest_dump)" "$SOUFFLE_BACKUP_REMOTE/$(basename "$(newest_dump)")")"
check "14 days of dumps stay here" 14 "$(dumps_in "$SOUFFLE_BACKUP_DIR")"
check "14 days of dumps stay there" 14 "$(dumps_in "$SOUFFLE_BACKUP_REMOTE")"
check "an old dump in a subfolder there stays" 1 "$(dumps_in "$archived")"
check "other files there are left alone" yes "$(exists "$SOUFFLE_BACKUP_REMOTE/somebody-else.txt")"

echo "--- a rebuilt server, its last real dumps 15 days old"
new_folders rebuilt
nightly_dumps "$SOUFFLE_BACKUP_DIR" 15 15
nightly_dumps "$SOUFFLE_BACKUP_REMOTE" 15 15
check "its first backup succeeds" 0 "$(exit_code ./backup.sh)"
check "the real dump stays here" 2 "$(dumps_in "$SOUFFLE_BACKUP_DIR")"
check "the real dump stays there" 2 "$(dumps_in "$SOUFFLE_BACKUP_REMOTE")"

echo "--- failed nights"
new_folders failed
nightly_dumps "$SOUFFLE_BACKUP_DIR" 15 34
nightly_dumps "$SOUFFLE_BACKUP_REMOTE" 15 34
docker compose stop postgres >/dev/null 2>&1
check "a backup without database fails" yes "$(fails ./backup.sh)"
check "and says so" yes "$(says 'ERROR: backup failed')"
check "and tells the admins" 1 "$(alerts)"
check "all of them" 1 "$(grep -cF '"to":[{"email":"admin@example.fr"},{"email":"second@example.fr"}]' "$work/brevo")"
check "with the key on stdin, not in the arguments" 'header = "api-key: fake-brevo"' "$(grep fake-brevo "$work/brevo")"
check "the api says it lost its database" 503 \
  "$(curl -sk -o /dev/null -w '%{http_code}' "https://localhost:$https_port/health")"
check "and removes nothing, leaves nothing half-written" 20 "$(find "$SOUFFLE_BACKUP_DIR" -type f | wc -l | tr -d ' ')"
docker compose up -d --no-build --wait postgres >/dev/null 2>&1
remote="$SOUFFLE_BACKUP_REMOTE"
export SOUFFLE_BACKUP_REMOTE=missing-remote:souffle
check "a failed copy fails the backup" yes "$(fails ./backup.sh)"
check "and tells the admins too" 2 "$(alerts)"
check "keeps the new dump and removes none" 21 "$(dumps_in "$SOUFFLE_BACKUP_DIR")"
export SOUFFLE_BACKUP_REMOTE="$remote"
check "the first good night after 14 failed ones succeeds" 0 "$(exit_code ./backup.sh)"
check "14 dumps stay here" 14 "$(dumps_in "$SOUFFLE_BACKUP_DIR")"
check "14 dumps stay there" 14 "$(dumps_in "$SOUFFLE_BACKUP_REMOTE")"
check "nobody is told about a good night" 2 "$(alerts)"

echo "--- support"
reason="L'essai ; trop court" # ce qu'un shell ou du SQL mal protégés casseraient
rights() { sql "SELECT $1 FROM accounts WHERE email = 'camille@example.fr'"; }
actions() { sql 'SELECT count(*) FROM admin_actions'; }
cost() { # cost <name> <micro-dollars counted>: a dictation whose app reported no second
  sql "INSERT INTO usage_events (account_id, kind, unpaid_microdollars, budget, status)
       SELECT id, 'dictation', $2, 'trials', 'ok' FROM accounts WHERE email = '$1@example.fr'" >/dev/null
}
check "find takes a part of an address" 0 "$(exit_code ./support.sh find CAMI)"
check "shows the account" yes "$(says camille@example.fr)"
check "and no other" no "$(says dominique@example.fr)"
check "extend succeeds" 0 "$(exit_code ./support.sh extend camille@example.fr 10 "$reason")"
check "and adds the days, from now when the trial is over" t \
  "$(rights "trial_ends_at BETWEEN now() + interval '9 days' AND now() + interval '11 days'")"
check "free succeeds, however the address is typed" 0 "$(exit_code ./support.sh free Camille@Example.fr 30 testeuse)"
check "until a date" t "$(rights "free_until BETWEEN now() + interval '29 days' AND now() + interval '31 days'")"
check "0 day succeeds" 0 "$(exit_code ./support.sh free camille@example.fr 0 'fin du test')"
check "and ends it" t "$(rights 'free_until IS NULL')"
check "block succeeds" 0 "$(exit_code ./support.sh block camille@example.fr abus)"
check "and blocks" t "$(rights 'blocked_at IS NOT NULL')"
check "unblock succeeds" 0 "$(exit_code ./support.sh unblock camille@example.fr erreur)"
check "and unblocks" t "$(rights 'blocked_at IS NULL')"
check "each action left its row" 5 "$(actions)"
check "with its reason as typed" "$reason" "$(sql "SELECT reason FROM admin_actions WHERE action = 'extend by 10 days'")"
check "an unknown address is an error" 1 "$(exit_code ./support.sh block nobody@example.fr abus)"
check "no reason, no action" 2 "$(exit_code ./support.sh block camille@example.fr ' ')"
check "a number of days is a number" 2 "$(exit_code ./support.sh extend camille@example.fr '1 year' x)"
check "none of those left a row" 5 "$(actions)"
gone=00000000-0000-4000-8000-000000000001
sql "INSERT INTO trial_history (mailbox_hash, account_id, trial_ends_at) VALUES ('\\x01', '$gone', now())" >/dev/null
sql "INSERT INTO usage_events (account_id, kind, status) VALUES ('$gone', 'dictation', 'ok')" >/dev/null
check "costs names a deleted account by its id" yes "$(./support.sh costs >"$work/out" 2>&1; says "deleted $gone")"
check "which can be blocked" 0 "$(exit_code ./support.sh block "$gone")"
check "for when they return" t "$(sql "SELECT blocked_at IS NOT NULL FROM trial_history WHERE account_id = '$gone'")"
sql "INSERT INTO accounts (id, email, mailbox, trial_ends_at) VALUES ('$gone', 'back@example.fr', 'back@example.fr', now())" >/dev/null
check "someone already back is blocked too" 0 "$(exit_code ./support.sh block "$gone")"
check "and named" yes "$(says 'already back as back@example.fr | BLOCKED')"
check "at their next call" t "$(sql "SELECT blocked_at IS NOT NULL FROM accounts WHERE id = '$gone'")"
sql "DELETE FROM accounts WHERE id = '$gone'" >/dev/null
check "an unknown id is an error" 1 "$(exit_code ./support.sh block 00000000-0000-4000-8000-000000000002)"
cost camille 10000
cost dominique 2000000
check "costs succeeds" 0 "$(exit_code ./support.sh costs)"
check "the dearest comes first, whatever its app reported" 1 "$(grep -m1 example.fr "$work/out" | grep -c 'dominique.* 2.00')"
check "costs takes a day" 0 "$(exit_code ./support.sh costs 2026-01-01)"
check "and only that day" yes "$(says '(0 rows)')"

echo "--- restore"
echo "not a dump" >"$work/broken.dump"
check "a broken dump is refused" yes "$(fails ./restore.sh "$work/broken.dump")"
check "and the live database is untouched" 4 "$(accounts)"
check "restore succeeds" 0 "$(exit_code ./restore.sh "$dump")"
check "the live database is the dump" 3 "$(accounts)"
previous="$(sql "SELECT datname FROM pg_database WHERE datname LIKE 'souffle_before_%'" postgres)"
check "the previous database is kept" 4 "$(accounts "$previous")"
check "the api answers on the restored database" ok "$(curl -fsSk "https://localhost:$https_port/health")"
docker compose stop api >/dev/null 2>&1
sql 'ALTER DATABASE souffle RENAME TO souffle_gone' postgres >/dev/null
check "restore succeeds when the live database is gone" 0 "$(exit_code ./restore.sh "$dump")"
export SOUFFLE_EUR_PER_USD=broken
check "restore fails when the api does not come back" yes "$(fails ./restore.sh "$dump")"
export SOUFFLE_EUR_PER_USD=0.86
newest_previous="$(sql "SELECT max(datname) FROM pg_database WHERE datname LIKE 'souffle_before_%'" postgres)"
check "but says the database was replaced" yes "$(says 'restored: 3 accounts')"
check "and names the previous one" yes "$(says "$newest_previous")"

echo "--- Caddy"
docker compose stop api >/dev/null 2>&1
check "a sign-in link while the api is away answers 502" 502 "$(curl -sk -o /dev/null -w '%{http_code}' \
  -H 'Referer: https://localhost/auth/open?token=SECRETX' "https://localhost:$https_port/auth/open?token=SECRETX")"
docker compose logs caddy >"$work/out" 2>&1
check "the failure is logged" yes "$(says '"status":502')"
check "with its path" yes "$(says '/auth/open')"
check "without the token" no "$(says SECRETX)"
docker compose up -d --no-build --wait api >/dev/null 2>&1
# Whose address a request counts under: three sign-ins an hour per address here. Caddy says the visitor's address, and
# puts its secret in place of whatever the visitor sent under that name.
sign_in=(-sk -o /dev/null -w '%{http_code}' -H 'Content-Type: application/json' -H 'X-Souffle-Version: 0.2.0'
  -H 'X-Souffle-Proxy: made-up' -d '{"token":"0000000000000000000000000000000000000000000000000000000000000000","device_name":"test","app_version":"0.2.0"}')
for visitor in 203.0.113.1 203.0.113.2 203.0.113.3; do
  check "a visitor signs in with a wrong link, saying they are $visitor" 400 \
    "$(curl "${sign_in[@]}" -H "X-Forwarded-For: $visitor" "https://localhost:$https_port/v1/auth/session")"
done
check "their fourth try is refused, whoever they say they are" 429 \
  "$(curl "${sign_in[@]}" -H 'X-Forwarded-For: 203.0.113.4' "https://localhost:$https_port/v1/auth/session")"
# The api's container plays another visitor (it has curl): the api takes Caddy's word, not Caddy's address.
check "another visitor still signs in, through the same Caddy" 400 \
  "$(docker compose exec -T api curl "${sign_in[@]}" --connect-to localhost:443:caddy:443 https://localhost/v1/auth/session)"
sed 's/155s/156s/' Caddyfile >"$work/Caddyfile" && mv "$work/Caddyfile" Caddyfile
# La commande de RUNNING.md, « Update » : Compose seul ne voit pas qu'un fichier monté a changé.
docker compose up -d --force-recreate --no-deps --wait caddy >/dev/null 2>&1
docker compose exec -T caddy wget -qO- http://127.0.0.1:2019/config/ >"$work/out"
check "an updated Caddyfile is applied by the update" yes "$(says 156000000000)"

echo "$passed checks passed"
