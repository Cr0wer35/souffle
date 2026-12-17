#!/bin/bash
# The two roles of Souffle's database, and what each may do. Mounted in Postgres's container (compose.yaml), run as its
# superuser through the socket:
#   (nothing)        by the postgres image, once, the first time it starts on an empty volume: both roles, the database
#                    `souffle` and what the api's role may do in it
#   open             at each deploy (deploy/vps/apply.sh), once the api that ran is stopped and before the dump: both
#                    roles as they must be, and the database open
#   database <name>  an empty database owned as `souffle` is, for restore.sh to restore a dump in
#
# `souffle_owner` owns the database and every object in it, and only the migrations connect as it, once per deploy,
# before the api starts (the service souffle-migrate: migrate.sh, git's SQL files, psql). `souffle` is the api's: it reads and writes the rows of
# the tables `souffle_owner` makes, and owns nothing, so it can neither change a table nor take a right back, add a
# trigger, force row security, or close the database. Neither is a superuser: Postgres's superuser keeps a password of
# its own (POSTGRES_PASSWORD), which no other container holds.
# Passwords: SOUFFLE_DB_PASSWORD and SOUFFLE_OWNER_PASSWORD, or the files named by their _FILE. Never an argument,
# which `ps` would show.
set -euo pipefail

password() { # password <NAME>: NAME, or the content of the file NAME_FILE names
  local file="$1_FILE"
  if [ -n "${!file:-}" ]; then cat "${!file}"; else printf %s "${!1:-}"; fi
}
SOUFFLE_DB_PASSWORD="$(password SOUFFLE_DB_PASSWORD)"
SOUFFLE_OWNER_PASSWORD="$(password SOUFFLE_OWNER_PASSWORD)"
[ -n "$SOUFFLE_DB_PASSWORD" ] && [ -n "$SOUFFLE_OWNER_PASSWORD" ] || {
  echo "ERROR: a password is missing: SOUFFLE_DB_PASSWORD and SOUFFLE_OWNER_PASSWORD, or their _FILE" >&2
  exit 1
}
export SOUFFLE_DB_PASSWORD SOUFFLE_OWNER_PASSWORD

# A role changed by a session that has not committed keeps the next change waiting: 10 s, less than a deploy gives this
# script, so that one cut by a deploy leaves nothing behind that would change the roles later, across the next one.
as_superuser() { PGOPTIONS='-c lock_timeout=10s' psql -X -q -v ON_ERROR_STOP=1 --username "${POSTGRES_USER:-postgres}" --dbname postgres "$@"; }

# Made, or put back as they must be: the api's role may change its own password, which would keep the next api out.
roles() {
  as_superuser <<'SQL'
\getenv api_password SOUFFLE_DB_PASSWORD
\getenv owner_password SOUFFLE_OWNER_PASSWORD
SELECT format('CREATE ROLE %I', name) FROM (VALUES ('souffle'), ('souffle_owner')) AS wanted (name)
  WHERE NOT EXISTS (SELECT FROM pg_catalog.pg_roles WHERE rolname = name) \gexec
ALTER ROLE souffle LOGIN NOSUPERUSER NOCREATEDB NOCREATEROLE NOREPLICATION NOBYPASSRLS CONNECTION LIMIT -1
  VALID UNTIL 'infinity' PASSWORD :'api_password';
ALTER ROLE souffle_owner LOGIN NOSUPERUSER NOCREATEDB NOCREATEROLE NOREPLICATION NOBYPASSRLS CONNECTION LIMIT -1
  VALID UNTIL 'infinity' PASSWORD :'owner_password';
-- Every password the api's role was given, by its fingerprint: after a bad build the new one must be none of them
-- (rebuild.sh), whatever that build then made of the role's password. In the database postgres, the superuser's.
CREATE TABLE IF NOT EXISTS public.souffle_api_passwords (
    sha256 text PRIMARY KEY,
    given_on timestamptz NOT NULL DEFAULT now()
);
INSERT INTO public.souffle_api_passwords (sha256)
  VALUES (encode(sha256(convert_to(:'api_password', 'UTF8')), 'hex')) ON CONFLICT DO NOTHING;
-- What each left on itself: every session of it would get it (statement_timeout, default_transaction_read_only).
ALTER ROLE souffle RESET ALL;
ALTER ROLE souffle_owner RESET ALL;
-- Their own databases and no other: these two let anybody in by default.
REVOKE CONNECT ON DATABASE postgres, template1 FROM PUBLIC;
SQL
}

database() { # database <name>: owned by souffle_owner, which the api's role may connect to and nobody else
  as_superuser -v name="$1" <<'SQL'
CREATE DATABASE :"name" OWNER souffle_owner;
REVOKE ALL ON DATABASE :"name" FROM PUBLIC;
GRANT CONNECT ON DATABASE :"name" TO souffle;
SQL
}

# What souffle may do in the tables souffle_owner makes from now on, said by souffle_owner itself in its own database:
# rows and sequences, nothing else. The migrations' own table is made here first, so that the api reads it only (a
# version it removed would have the next migration run twice, one it added skipped). Its columns are sqlx's own
# (sqlx-postgres 0.9.1, migrate.rs), whose CREATE TABLE IF NOT EXISTS then finds it.
schema() { # schema <name>
  psql -X -q -v ON_ERROR_STOP=1 --username souffle_owner --dbname "$1" <<'SQL'
CREATE TABLE public._sqlx_migrations (
    version BIGINT PRIMARY KEY,
    description TEXT NOT NULL,
    installed_on TIMESTAMPTZ NOT NULL DEFAULT now(),
    success BOOLEAN NOT NULL,
    checksum BYTEA NOT NULL,
    execution_time BIGINT NOT NULL
);
GRANT SELECT ON public._sqlx_migrations TO souffle;
GRANT USAGE ON SCHEMA public TO souffle;
ALTER DEFAULT PRIVILEGES IN SCHEMA public GRANT SELECT, INSERT, UPDATE, DELETE ON TABLES TO souffle;
ALTER DEFAULT PRIVILEGES IN SCHEMA public GRANT USAGE, SELECT ON SEQUENCES TO souffle;
SQL
}

# What the owner may say of its database to keep the api or a dump from it: no connection allowed, a limit, the api's
# right to connect taken back, a setting every session gets. From the database postgres: the superuser never connects
# to Souffle's, where what the owner wrote would run with its rights.
open_database() {
  as_superuser <<'SQL'
ALTER DATABASE souffle WITH ALLOW_CONNECTIONS true CONNECTION LIMIT -1 IS_TEMPLATE false;
ALTER DATABASE souffle RESET ALL;
ALTER ROLE souffle IN DATABASE souffle RESET ALL;
ALTER ROLE souffle_owner IN DATABASE souffle RESET ALL;
REVOKE ALL ON DATABASE souffle FROM PUBLIC;
GRANT CONNECT ON DATABASE souffle TO souffle, souffle_owner;
SQL
}

case "${1:-}:$#" in
:0)
  roles
  database souffle
  schema souffle
  ;;
open:1)
  roles
  open_database
  ;;
database:2) database "$2" ;;
*)
  echo "usage: postgres-init.sh [open | database <name>]" >&2
  exit 64
  ;;
esac
