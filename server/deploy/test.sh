#!/usr/bin/env bash
# Proves backup.sh, restore-check.sh, restore.sh and the Caddy setup on a throwaway copy of the VPS configuration:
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
export SOUFFLE_BACKUP_REMOTE="" SOUFFLE_EUR_PER_USD=0.86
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
for name in brevo elevenlabs anthropic; do printf fake >"$work/secrets/$name.key"; done

# Le vrai rclone, sans l'installer : mêmes chemins dans le conteneur que dehors.
cat >"$work/bin/rclone" <<RCLONE
#!/bin/sh
exec docker run --rm --user "$(id -u):$(id -g)" -v "$work:$work" rclone/rclone:1 --config /dev/null "\$@"
RCLONE
chmod +x "$work/bin/rclone"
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
add_account() { sql "INSERT INTO accounts (email, trial_ends_at) VALUES ('$1', now())" >/dev/null; }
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
check "and removes nothing, leaves nothing half-written" 20 "$(find "$SOUFFLE_BACKUP_DIR" -type f | wc -l | tr -d ' ')"
docker compose up -d --no-build --wait postgres >/dev/null 2>&1
remote="$SOUFFLE_BACKUP_REMOTE"
export SOUFFLE_BACKUP_REMOTE=missing-remote:souffle
check "a failed copy fails the backup" yes "$(fails ./backup.sh)"
check "keeps the new dump and removes none" 21 "$(dumps_in "$SOUFFLE_BACKUP_DIR")"
export SOUFFLE_BACKUP_REMOTE="$remote"
check "the first good night after 14 failed ones succeeds" 0 "$(exit_code ./backup.sh)"
check "14 dumps stay here" 14 "$(dumps_in "$SOUFFLE_BACKUP_DIR")"
check "14 dumps stay there" 14 "$(dumps_in "$SOUFFLE_BACKUP_REMOTE")"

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
sed 's/155s/156s/' Caddyfile >"$work/Caddyfile" && mv "$work/Caddyfile" Caddyfile
# La commande de README.md, « Update » : Compose seul ne voit pas qu'un fichier monté a changé.
docker compose up -d --force-recreate --no-deps --wait caddy >/dev/null 2>&1
docker compose exec -T caddy wget -qO- http://127.0.0.1:2019/config/ >"$work/out"
check "an updated Caddyfile is applied by the update" yes "$(says 156000000000)"

echo "$passed checks passed"
