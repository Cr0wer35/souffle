#!/usr/bin/env bash
# After a bad build of the api ran: a new database volume, holding nothing its code could write but rows.
# Usage: rebuild.sh <dump>, a dump made BEFORE the bad deploy (the one a deploy makes before it starts an image).
# Everything since that dump is lost. See RUNNING.md, « After a bad build of the api », for what comes before and after.
#
# The api's role cannot leave the database (postgres-init.sh), but inside it a trigger, a function, a rule or a setting
# of its own outlives the image that wrote it, and a clean deploy does not remove them. So nothing of the old volume is
# kept, and nothing of a dump but its rows:
#   1. the api stops;
#   2. Postgres starts on a new volume: the roles are made again, with the passwords of today's secret files;
#   3. the schema comes from the migrations of the image named in .env, started for that alone, reachable by nobody;
#   4. the rows come from the dump, data only: no function, no trigger, no rule of the dump is read;
#   5. everybody is signed out, and the api starts.
# The old volume is not removed: the last lines say how, once the service is checked.
set -euo pipefail
umask 077 # .env is rewritten

dump="$(realpath "${1:?usage: rebuild.sh <dump>}")"
cd "$(dirname "$0")" # compose y lit .env, donc COMPOSE_FILE
schema=souffle-rebuild-schema
toc="$(mktemp)"

settings="$(docker compose config --environment)"
setting() { sed -n "s/^$1=//p" <<<"$settings"; }
project="$(setting COMPOSE_PROJECT_NAME)"
secrets="$(setting SOUFFLE_SECRETS_DIR)"
old_volume="$(setting SOUFFLE_POSTGRES_VOLUME)"
old_volume="${old_volume:-postgres-data}"
new_volume="postgres-$(date -u +%Y%m%dT%H%M%SZ)"

in_postgres() { docker compose exec -T postgres "$@"; }
as_api_role() { in_postgres psql -U souffle -d souffle -X -q -v ON_ERROR_STOP=1 "$@"; }
use_volume() { # use_volume <name>: the volume Postgres starts on from now, written in .env
  { grep -v '^SOUFFLE_POSTGRES_VOLUME=' .env 2>/dev/null || true; echo "SOUFFLE_POSTGRES_VOLUME=$1"; } >.env.rebuild
  mv .env.rebuild .env
}
migrations_of_dump() { # the versions in the dump's _sqlx_migrations, read from its rows without restoring anything
  in_postgres pg_restore --data-only -t _sqlx_migrations -f - <"$dump" | sed -n '/^COPY /,/^\\\.$/p' | sed '1d;$d' | cut -f 1 | sort
}

give_up() {
  local status=$?
  rm -f "$toc"
  docker rm -f "$schema" >/dev/null 2>&1 || true
  [ "$status" != 0 ] && [ -n "$started" ] || return 0
  # The volume of before comes back under Postgres, for a second try; the api stays stopped: its password has changed.
  use_volume "$old_volume"
  docker compose up -d --wait postgres || true
  echo "ERROR: not rebuilt. Postgres is back on ${project}_$old_volume and the api is stopped;" >&2
  echo "the volume that was started, to remove: docker volume rm ${project}_$started" >&2
}
started="" # the new volume, once Postgres has been started on it
trap give_up EXIT

# The password the new volume gives the api's role must not be the one the bad build read: it is tried on the
# database of before, over the network as the api comes. On stdin: as an argument, `ps` would show it.
docker compose up -d --wait postgres
# shellcheck disable=SC2016 # expanded in the container
if in_postgres sh -c 'PGPASSWORD="$(cat)" psql -h souffle-postgres -U souffle -d souffle -X -tAc "SELECT 1"' \
  <"${secrets:-/etc/souffle/secrets}/database.password" >/dev/null 2>&1; then
  echo "ERROR: database.password still opens the database of before: write a new one first (RUNNING.md)" >&2
  exit 1
fi
# The dump is read whole before anything stops: a file that is no dump changes nothing.
in_postgres pg_restore -l <"$dump" >"$toc"

docker compose stop --timeout 10 souffle-api
use_volume "$new_volume"
started="$new_volume"
docker compose up -d --wait postgres

# The schema: the api of the image named in .env applies its migrations as it does at every start. It listens on its
# own loopback, on another port than the one the proxy and the health check call: nobody reaches it meanwhile.
docker compose run -d --no-deps --name "$schema" -e SOUFFLE_BIND=127.0.0.1:8081 souffle-api >/dev/null
for _ in $(seq 120); do
  if docker exec "$schema" curl -fsS -o /dev/null http://127.0.0.1:8081/health 2>/dev/null; then break; fi
  sleep 1
done
docker exec "$schema" curl -fsS -o /dev/null http://127.0.0.1:8081/health
docker rm -f "$schema" >/dev/null

# Rows written under other migrations than these would not fit, or would miss what a later migration did to them.
here="$(as_api_role -tAc 'SELECT version FROM _sqlx_migrations ORDER BY 1')"
there="$(migrations_of_dump)"
if [ "$here" != "$there" ]; then
  echo "ERROR: the dump was made under other migrations than this image's:" >&2
  diff <(echo "$there") <(echo "$here") | sed -n 's/^</  the dump only:/p; s/^>/  this image only:/p' >&2
  echo "Set SOUFFLE_API_TAG to the image that ran when the dump was made, run this again, then deploy the new one." >&2
  exit 1
fi

# The rows and where each sequence stands, nothing else of the dump; not _sqlx_migrations, which this image just wrote.
# As the superuser, the only time it connects to Souffle's database: a volume the bad build never saw, whose every
# object the migrations made. It takes the superuser to load tables in any order (--disable-triggers: the foreign keys).
grep -E '^[0-9]+; [0-9]+ [0-9]+ (TABLE DATA|SEQUENCE SET) ' "$toc" | grep -v ' TABLE DATA public _sqlx_migrations ' >"$toc.rows"
mv "$toc.rows" "$toc"
in_postgres sh -c 'cat >/tmp/rebuild.toc' <"$toc"
in_postgres pg_restore -U postgres -d souffle --data-only --disable-triggers --single-transaction --exit-on-error \
  -L /tmp/rebuild.toc <"$dump"
in_postgres rm /tmp/rebuild.toc

# The sessions were readable, and could be written: everybody signs in again.
as_api_role -c 'DELETE FROM sessions' -c 'DELETE FROM admin_sessions' -c 'DELETE FROM login_tokens'
accounts="$(as_api_role -tAc 'SELECT count(*) FROM accounts')"

trap - EXIT
rm -f "$toc"
echo "rebuilt: $accounts accounts from $dump, on the new volume ${project}_$new_volume; everybody is signed out"
echo "the volume of before is kept; once the service is checked, remove it, it holds personal data:"
echo "  docker volume rm ${project}_$old_volume"
docker compose up -d --no-build --wait souffle-api || {
  echo "ERROR: the database WAS rebuilt, but the api does not start: docker compose logs --tail 50 souffle-api" >&2
  exit 1
}
