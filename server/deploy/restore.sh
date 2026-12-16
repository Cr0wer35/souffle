#!/usr/bin/env bash
# Disaster only: replaces the live database with a dump. Everything since that dump is lost.
# Usage: restore.sh <dump>. The dump is restored beside the live database, which is then renamed, not dropped:
# a dump that does not restore changes nothing, and the previous database stays until you drop it.
set -euo pipefail

dump="$(realpath "${1:?usage: restore.sh <dump>}")"
cd "$(dirname "$0")" # compose y lit .env, donc COMPOSE_FILE
previous="souffle_before_$(date -u +%Y%m%d%H%M%S)"

in_postgres() { docker compose exec -T postgres "$@"; }
# The superuser makes and renames databases, from the database `postgres`: it never connects to Souffle's, where what
# the owner's role wrote (a trigger, a function, a search path) would run with its rights. The dump is restored as that
# role, which owns everything in it; the api's rights come with the dump.
as_superuser() { in_postgres psql -U postgres -d postgres -X -v ON_ERROR_STOP=1 "$@"; }
new_database() { in_postgres /docker-entrypoint-initdb.d/souffle-roles.sh database "$1"; } # owned as postgres-init.sh says

docker compose up -d --wait postgres
in_postgres dropdb -U postgres --if-exists souffle_restoring
new_database souffle_restoring
# The api may run until the swap, and its role enters the live database only: not this one yet, nor the one the swap puts
# aside, where a session of it would outlive what a deploy clears.
as_superuser -q -c 'REVOKE CONNECT ON DATABASE souffle_restoring FROM souffle'
# Of the dump, nothing the api's role made: it owns no table, and what any role may leave in a database (privileges said in
# advance, a large object) is in the dump under its name, where the owner's role may not put it back. The last word of
# each line of the list is the owner.
in_postgres pg_restore -l <"$dump" | grep -v ' souffle$' | in_postgres sh -c 'cat >/tmp/restore.toc'
in_postgres pg_restore -U souffle_owner -d souffle_restoring --no-owner --exit-on-error -L /tmp/restore.toc <"$dump"
in_postgres rm /tmp/restore.toc
accounts="$(in_postgres psql -U souffle_owner -d souffle_restoring -X -tAc 'SELECT count(*) FROM accounts')"

# La base vivante n'existe plus du tout : en créer une vide, que l'échange met de côté.
live="$(as_superuser -tAc "SELECT 1 FROM pg_database WHERE datname = 'souffle'")"
[ -n "$live" ] || new_database souffle

# L'api tient des connexions : l'arrêter le temps du renommage, la relancer même s'il échoue.
start_api() { docker compose up -d --no-build --wait souffle-api; }
trap 'echo "ERROR: not restored, the live database is unchanged" >&2; start_api' EXIT
docker compose stop souffle-api
as_superuser --single-transaction \
  -c "ALTER DATABASE souffle RENAME TO $previous" \
  -c "REVOKE CONNECT ON DATABASE $previous FROM souffle" \
  -c "ALTER DATABASE souffle_restoring RENAME TO souffle" \
  -c 'GRANT CONNECT ON DATABASE souffle TO souffle'
trap - EXIT

# Said before the api starts: from here the database is replaced, whatever the api does.
echo "restored: $accounts accounts from $dump"
echo "previous database kept as $previous; once the service is checked, drop it:"
echo "  docker compose exec postgres dropdb -U postgres $previous"
start_api || {
  echo "ERROR: the database WAS replaced, but the api does not start: docker compose logs --tail 50 souffle-api" >&2
  echo "The previous database is $previous; RUNNING.md, « Restore », says how to go back to it." >&2
  exit 1
}
