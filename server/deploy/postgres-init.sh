#!/bin/bash
# The role the api connects as, and its database. Run once by the postgres image, as its superuser, the first time it
# starts on an empty volume: compose.yaml mounts this file in /docker-entrypoint-initdb.d.
# The api's image is a build's. Connected as the superuser, its code ran programs in this container (COPY … TO
# PROGRAM), rewrote the server's settings (ALTER SYSTEM) and read every file the server reads. So it gets a role that
# can do none of that and owns one database; the superuser keeps a password the api's container never holds
# (POSTGRES_PASSWORD), and the scripts beside this file reach it through the socket, from inside this container.
# Its password: SOUFFLE_DB_PASSWORD, or the file named by SOUFFLE_DB_PASSWORD_FILE. The one written in DATABASE_URL.
set -euo pipefail

if [ -n "${SOUFFLE_DB_PASSWORD_FILE:-}" ]; then
  SOUFFLE_DB_PASSWORD="$(cat "$SOUFFLE_DB_PASSWORD_FILE")"
fi
[ -n "${SOUFFLE_DB_PASSWORD:-}" ] || {
  echo "ERROR: no password for the api's role: SOUFFLE_DB_PASSWORD or SOUFFLE_DB_PASSWORD_FILE" >&2
  exit 1
}
export SOUFFLE_DB_PASSWORD

# \getenv: the password is never an argument, which `ps` would show.
psql -X -q -v ON_ERROR_STOP=1 --username "$POSTGRES_USER" --dbname postgres <<'SQL'
\getenv password SOUFFLE_DB_PASSWORD
CREATE ROLE souffle LOGIN NOSUPERUSER NOCREATEDB NOCREATEROLE NOREPLICATION NOBYPASSRLS PASSWORD :'password';
CREATE DATABASE souffle OWNER souffle;
-- Its own database and no other: these two let anybody in by default.
REVOKE CONNECT ON DATABASE postgres, template1 FROM PUBLIC;
SQL
