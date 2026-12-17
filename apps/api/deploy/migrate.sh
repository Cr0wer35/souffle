#!/bin/bash
# Applies the migrations of git (apps/api/migrations, mounted read-only in /migrations) with the psql of postgres:17, as the
# role that owns the schema, and records each in _sqlx_migrations exactly as sqlx 0.9.1 does, so that `souffle-api
# migrate` and `sqlx migrate info` read them as their own. The compose service souffle-migrate, once before the api.
#
# Nothing of a build runs here: neither its binary nor its files. The api's image is the build's; the SQL files are those
# the deploy job took from git, or those of this checkout locally.
#
# As sqlx does, with Souffle's settings (db::migrate: missing migrations ignored):
#   - a version recorded as failed (success = false) stops everything;
#   - a version recorded with another checksum than its file's (SHA-384 of the file's bytes) stops everything;
#   - a version recorded without a file is left as it is (rolling back is starting an older commit on a newer schema);
#   - each file not recorded yet, in version order, runs with its own row in one transaction, then execution_time is
#     written, in nanoseconds.
# Stricter than sqlx, since the files are ours: a name other than <version>_<lowercase words>.sql, a reversible
# migration (.up.sql, .down.sql) or one that asks to run outside a transaction (-- no-transaction) is refused.
# Not done: sqlx's advisory lock. On the VPS deploys take turns (apply.sh); two runs at once still apply nothing twice,
# since the second one's row would clash with the first's and take its transaction back with it.
#
# Connection: PGHOST, PGUSER and PGDATABASE from compose; the owner's password from SOUFFLE_OWNER_PASSWORD or the file
# SOUFFLE_OWNER_PASSWORD_FILE names, never an argument.
set -euo pipefail
export LC_ALL=C PGCLIENTENCODING=UTF8 PGOPTIONS="-c client_min_messages=warning"

folder="${SOUFFLE_MIGRATIONS:-/migrations}"
if [ -n "${SOUFFLE_OWNER_PASSWORD_FILE:-}" ]; then
  PGPASSWORD="$(cat "$SOUFFLE_OWNER_PASSWORD_FILE")"
else
  PGPASSWORD="${SOUFFLE_OWNER_PASSWORD:?SOUFFLE_OWNER_PASSWORD or SOUFFLE_OWNER_PASSWORD_FILE}"
fi
export PGPASSWORD

fail() {
  echo "ERROR: $1; nothing more is applied" >&2
  exit 1
}
query() { psql -X -q -t -A -v ON_ERROR_STOP=1 "$@"; }

# The files, in version order: « version description checksum file ».
files() {
  local path name version words
  for path in "$folder"/*; do
    [ -e "$path" ] || continue
    name="${path##*/}"
    [[ "$name" =~ ^0*([0-9]+)_([a-z0-9_]+)\.sql$ ]] || fail "$name is not <version>_<lowercase words>.sql"
    [ -f "$path" ] || fail "$name is not a file"
    version="${BASH_REMATCH[1]}" words="${BASH_REMATCH[2]}"
    # A version is a BIGINT, as sqlx reads it: 19 digits at most, and no more than the largest. Compared as text,
    # digit by digit: bash counts no further than a BIGINT itself.
    # shellcheck disable=SC2071
    [ "${#version}" -lt 19 ] || { [ "${#version}" = 19 ] && [[ ! "$version" > "9223372036854775807" ]]; } ||
      fail "$name: its version is larger than a BIGINT holds"
    [ "$(head -c 17 "$path")" != "-- no-transaction" ] || fail "$name asks to run outside a transaction"
    printf '%s %s %s %s\n' "$version" "$words" "$(sha384sum "$path" | cut -d ' ' -f 1)" "$name"
  done | sort -n -k 1,1
}

query -c "CREATE TABLE IF NOT EXISTS _sqlx_migrations (
    version BIGINT PRIMARY KEY,
    description TEXT NOT NULL,
    installed_on TIMESTAMPTZ NOT NULL DEFAULT now(),
    success BOOLEAN NOT NULL,
    checksum BYTEA NOT NULL,
    execution_time BIGINT NOT NULL
)"
failed="$(query -c 'SELECT version FROM _sqlx_migrations WHERE success = false ORDER BY version LIMIT 1')"
[ -z "$failed" ] || fail "migration $failed is recorded as failed"
applied="$(query -c "SELECT version || ' ' || encode(checksum, 'hex') FROM _sqlx_migrations ORDER BY version")"
listing="$(files)"
[ -n "$listing" ] || fail "no migration in $folder"

ran=0
while read -r version words checksum name; do
  recorded="$(awk -v version="$version" '$1 "" == version "" { print $2 }' <<<"$applied")" # as text: awk counts in floats
  if [ -n "$recorded" ]; then
    [ "$recorded" = "$checksum" ] || fail "$name was applied with another content than the file's (checksum)"
    continue
  fi
  started="$(date +%s%N)"
  # One transaction: the file, then its row. A failure takes both back. psql reads the file itself, whatever its
  # length, and \gexec sends it whole, as sqlx does: neither split into statements nor read for psql's variables.
  query -1 -v file="$folder/$name" -f - >/dev/null <<SQL || fail "$name did not apply"
\\set migration \`cat :'file'\`
SELECT :'migration' \\gexec
INSERT INTO _sqlx_migrations (version, description, success, checksum, execution_time)
  VALUES ($version, '${words//_/ }', TRUE, decode('$checksum', 'hex'), -1);
SQL
  query -c "UPDATE _sqlx_migrations SET execution_time = $(($(date +%s%N) - started)) WHERE version = $version"
  echo "applied: $name"
  ran=$((ran + 1))
done <<<"$listing"
echo "migrations: $ran applied, $(($(wc -l <<<"$listing") - ran)) already there"
