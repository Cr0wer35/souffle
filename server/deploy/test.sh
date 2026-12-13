#!/usr/bin/env bash
# Proves backup.sh, restore-check.sh and restore.sh on a throwaway stack: its own compose project, port, image tag
# and folders, all removed at the end. Needs Docker only (rclone runs from its image). Usage: server/deploy/test.sh
set -euo pipefail
cd "$(dirname "$0")"

work="$(mktemp -d)"
export COMPOSE_PROJECT_NAME=souffle-deploy-test COMPOSE_FILE=compose.yaml
export SOUFFLE_API_TAG=deploy-test SOUFFLE_API_PORT="${SOUFFLE_API_PORT:-18090}" SOUFFLE_MAILER=console
export SOUFFLE_SECRETS_DIR="$work/secrets" SOUFFLE_BACKUP_DIR="$work/backups" SOUFFLE_BACKUP_KEEP_DAYS=14
export SOUFFLE_BACKUP_REMOTE=""
mkdir -p "$work"/{bin,secrets,backups,remote}

clean_up() {
  docker compose down -v --rmi local >/dev/null 2>&1 || true
  docker image rm souffle-api:deploy-test >/dev/null 2>&1 || true
  rm -rf "$work"
}
trap clean_up EXIT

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
says() { grep -q "$1" "$work/out" && echo yes || echo no; }
sql() { docker compose exec -T postgres psql -U souffle -d "${2:-souffle}" -tAc "$1"; }
add_account() { sql "INSERT INTO accounts (email, trial_ends_at) VALUES ('$1', now())" >/dev/null; }
accounts() { sql 'SELECT count(*) FROM accounts' "${1:-souffle}"; }
newest_dump() { find "$work/backups" -name 'souffle-2*.dump' | sort | tail -1; }
aged_file() { # aged_file <path> <days>
  local stamp
  stamp="$(date -v-"$2"d +%Y%m%d%H%M 2>/dev/null || date -d "$2 days ago" +%Y%m%d%H%M)"
  touch -t "$stamp" "$1"
}

docker compose up -d --build --wait
for name in camille dominique sacha; do add_account "$name@example.fr"; done

check "backup succeeds without an off-VPS target" 0 "$(exit_code ./backup.sh)"
check "and warns about it" yes "$(says 'WARNING: NO COPY OFF THE VPS')"
dump="$(newest_dump)"
check "a fresh dump restores with the same counts" 0 "$(exit_code ./restore-check.sh "$dump")"
check "three accounts on both sides" yes "$(says 'accounts: restored 3, live 3')"

add_account claude@example.fr
check "a dump that differs from the live database is refused" 1 "$(exit_code ./restore-check.sh "$dump")"

aged_file "$work/backups/souffle-old.dump" 15
aged_file "$work/backups/souffle-kept.dump" 13
docker compose stop postgres >/dev/null 2>&1
check "a backup without database fails" yes "$([ "$(exit_code ./backup.sh)" != 0 ] && echo yes)"
check "and says so" yes "$(says 'ERROR: backup failed')"
check "and removes nothing, leaves nothing half-written" 3 "$(find "$work/backups" -type f | wc -l | tr -d ' ')"
docker compose up -d --wait postgres >/dev/null 2>&1

aged_file "$work/remote/souffle-old.dump" 15
aged_file "$work/remote/somebody-else.txt" 15
export SOUFFLE_BACKUP_REMOTE="$work/remote"
check "backup succeeds with an off-VPS target" 0 "$(exit_code ./backup.sh)"
check "without the warning" no "$(says WARNING)"
check "the copy is the dump" 0 "$(exit_code cmp "$(newest_dump)" "$work/remote/$(basename "$(newest_dump)")")"
check "15 days: removed here" no "$([ -e "$work/backups/souffle-old.dump" ] && echo yes || echo no)"
check "13 days: kept here" yes "$([ -e "$work/backups/souffle-kept.dump" ] && echo yes || echo no)"
check "15 days: removed there" no "$([ -e "$work/remote/souffle-old.dump" ] && echo yes || echo no)"
check "other files there are left alone" yes "$([ -e "$work/remote/somebody-else.txt" ] && echo yes || echo no)"
export SOUFFLE_BACKUP_REMOTE=missing-remote:souffle
check "a failed copy fails the backup" yes "$([ "$(exit_code ./backup.sh)" != 0 ] && echo yes)"

echo "not a dump" >"$work/broken.dump"
check "a broken dump is refused" yes "$([ "$(exit_code ./restore.sh "$work/broken.dump")" != 0 ] && echo yes)"
check "and the live database is untouched" 4 "$(accounts)"
check "restore succeeds" 0 "$(exit_code ./restore.sh "$dump")"
check "the live database is the dump" 3 "$(accounts)"
previous="$(sql "SELECT datname FROM pg_database WHERE datname LIKE 'souffle_before_%'" postgres)"
check "the previous database is kept" 4 "$(accounts "$previous")"
check "the api answers on the restored database" ok "$(curl -fsS "http://127.0.0.1:$SOUFFLE_API_PORT/health")"

echo "$passed checks passed"
