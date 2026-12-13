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

# L'api tient des connexions : l'arrêter le temps du renommage, la relancer même s'il échoue.
start_api() { docker compose up -d --no-build --wait api; }
trap start_api EXIT
docker compose stop api
in_postgres psql -U souffle -d postgres -v ON_ERROR_STOP=1 --single-transaction \
  -c "ALTER DATABASE souffle RENAME TO $previous" \
  -c "ALTER DATABASE souffle_restoring RENAME TO souffle"
trap - EXIT
start_api

echo "restored: $accounts accounts from $dump"
echo "previous database kept as $previous; once the service is checked, drop it:"
echo "  docker compose exec postgres dropdb -U souffle $previous"
