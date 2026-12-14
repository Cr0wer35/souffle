#!/usr/bin/env bash
# Disaster only: replaces the live database with a dump. Everything since that dump is lost.
# Usage: restore.sh <dump>. The dump is restored beside the live database, which is then renamed, not dropped:
# a dump that does not restore changes nothing, and the previous database stays until you drop it.
set -euo pipefail

dump="$(realpath "${1:?usage: restore.sh <dump>}")"
cd "$(dirname "$0")" # compose y lit .env, donc COMPOSE_FILE
previous="souffle_before_$(date -u +%Y%m%d%H%M%S)"

in_postgres() { docker compose exec -T postgres "$@"; }

docker compose up -d --wait postgres
in_postgres dropdb -U souffle --if-exists souffle_restoring
in_postgres createdb -U souffle souffle_restoring
in_postgres pg_restore -U souffle -d souffle_restoring --no-owner --exit-on-error <"$dump"
accounts="$(in_postgres psql -U souffle -d souffle_restoring -tAc 'SELECT count(*) FROM accounts')"

# La base vivante n'existe plus du tout : en créer une vide, que l'échange met de côté.
live="$(in_postgres psql -U souffle -d postgres -tAc "SELECT 1 FROM pg_database WHERE datname = 'souffle'")"
[ -n "$live" ] || in_postgres createdb -U souffle souffle

# L'api tient des connexions : l'arrêter le temps du renommage, la relancer même s'il échoue.
start_api() { docker compose up -d --no-build --wait api; }
trap 'echo "ERROR: not restored, the live database is unchanged" >&2; start_api' EXIT
docker compose stop api
in_postgres psql -U souffle -d postgres -v ON_ERROR_STOP=1 --single-transaction \
  -c "ALTER DATABASE souffle RENAME TO $previous" \
  -c "ALTER DATABASE souffle_restoring RENAME TO souffle"
trap - EXIT

# Said before the api starts: from here the database is replaced, whatever the api does.
echo "restored: $accounts accounts from $dump"
echo "previous database kept as $previous; once the service is checked, drop it:"
echo "  docker compose exec postgres dropdb -U souffle $previous"
start_api || {
  echo "ERROR: the database WAS replaced, but the api does not start: docker compose logs --tail 50 api" >&2
  echo "The previous database is $previous; RUNNING.md, « Restore », says how to go back to it." >&2
  exit 1
}
