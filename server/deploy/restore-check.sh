#!/usr/bin/env bash
# Restores a dump into a throwaway Postgres container and compares its row counts with the live database.
# Usage: restore-check.sh <dump>. Touches nothing live: the live database is only read (SELECT count).
set -euo pipefail

dump="$(realpath "${1:?usage: restore-check.sh <dump>}")"
cd "$(dirname "$0")" # compose y lit .env, donc COMPOSE_FILE
scratch="souffle-restore-check"

remove_scratch() { docker rm -fv "$scratch" >/dev/null 2>&1 || true; }
remove_scratch # laissé par un contrôle tué en route
trap remove_scratch EXIT
# A dump holds what the api's role defined (a function behind an index runs when it is restored): the scratch server
# reaches nothing and holds no capability. Its data is an anonymous volume, so on the disk the VPS's projects share and
# never on Souffle's own, where a restore short of room would stop the live Postgres: RUNNING.md says to look first.
docker run -d --name "$scratch" --network none --user postgres --cap-drop ALL --security-opt no-new-privileges:true \
  -e POSTGRES_PASSWORD=restore-check postgres:17 >/dev/null

# TCP only: the image's first-run server listens on the socket alone, before the real start.
for _ in $(seq 60); do
  docker exec "$scratch" pg_isready -h 127.0.0.1 -U postgres >/dev/null 2>&1 && break
  sleep 1
done
docker exec "$scratch" createdb -h 127.0.0.1 -U postgres souffle
# Without the rights the dump gives Souffle's two roles, which this server does not have.
docker exec -i "$scratch" pg_restore -h 127.0.0.1 -U postgres -d souffle --no-owner --no-privileges --exit-on-error <"$dump"

status=0
for table in accounts usage_events; do
  restored="$(docker exec "$scratch" psql -h 127.0.0.1 -U postgres -d souffle -tAc "SELECT count(*) FROM $table")"
  live="$(docker compose exec -T postgres psql -U souffle_owner -d souffle -tAc "SELECT count(*) FROM $table")"
  echo "$table: restored $restored, live $live"
  # Une écriture entre le dump et ce contrôle fait échouer : le lancer juste après le dump.
  [ "$restored" = "$live" ] || status=1
done
exit "$status"
