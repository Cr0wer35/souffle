#!/usr/bin/env bash
# Proves backup.sh, alert.sh, restore-check.sh, restore.sh, rebuild.sh, support.sh, what the api's role may do to the
# database and the Caddy setup on a throwaway copy of the VPS configuration, with the real api:
# its own compose project, ports, image tag and folders, all removed at the end. Needs Docker and curl only (rclone
# runs from its image), calls nothing outside. Usage: apps/api/deploy/test.sh
set -euo pipefail
cd "$(dirname "$0")"

work="$(mktemp -d)"
https_port="${SOUFFLE_TEST_HTTPS_PORT:-18443}"
export COMPOSE_PROJECT_NAME=souffle-deploy-test SOUFFLE_API_TAG=deploy-test
export COMPOSE_FILE="compose.yaml:compose.vps.yaml:$work/ports.yaml"
export SOUFFLE_DOMAIN=localhost SOUFFLE_PUBLIC_URL=https://localhost SOUFFLE_MAIL_FROM=souffle@example.fr
export SOUFFLE_SECRETS_DIR="$work/secrets" SOUFFLE_BACKUP_DIR="$work/backups" SOUFFLE_BACKUP_KEEP_DAYS=14
export SOUFFLE_BACKUP_REMOTE="" SOUFFLE_EUR_PER_USD=0.86 SOUFFLE_ADMIN_EMAILS="admin@example.fr, second@example.fr"
# What Caddy says to the api on each request; and few sign-ins per address, to see whose address a request counts under.
export SOUFFLE_PROXY_SECRET=a-proxy-secret-for-this-test-only-0123456789 SOUFFLE_SIGN_INS_PER_IP_PER_HOUR=3
mkdir -p "$work"/{bin,secrets,backups,remote,server}

clean_up() {
  docker compose down -v >/dev/null 2>&1 || true
  # rebuild.sh starts new volumes and keeps those of before: every one this project made.
  docker volume ls -q --filter "label=com.docker.compose.project=$COMPOSE_PROJECT_NAME" | xargs docker volume rm >/dev/null 2>&1 || true
  docker image rm souffle-api:deploy-test >/dev/null 2>&1 || true
  cd / && rm -rf "$work"
}
trap clean_up EXIT

cat >"$work/ports.yaml" <<YAML
services:
  caddy:
    ports: !override ["127.0.0.1:$https_port:443"]
YAML
printf the-superuser-password-of-this-test >"$work/secrets/postgres.password"
role_password() { # role_password <database | owner> <password>: the files of that role, replaced as `install` does
  printf %s "$2" >"$work/secrets/$1.password.new"
  mv "$work/secrets/$1.password.new" "$work/secrets/$1.password"
  if [ "$1" = database ]; then # the api's address, which holds it too
    printf 'postgres://souffle:%s@souffle-postgres:5432/souffle' "$2" >"$work/secrets/database.url.new"
    mv "$work/secrets/database.url.new" "$work/secrets/database.url"
  fi
}
role_password database test-password
role_password owner the-owner-password-of-this-test
for name in brevo elevenlabs anthropic; do printf "fake-$name" >"$work/secrets/$name.key"; done
printf 'a-trial-history-key-for-this-test-only' >"$work/secrets/trial-history.key"

# Le vrai rclone, sans l'installer : mêmes chemins dans le conteneur que dehors.
cat >"$work/bin/rclone" <<RCLONE
#!/bin/sh
exec docker run --rm --user "$(id -u):$(id -g)" -v "$work:$work" rclone/rclone:1 --config /dev/null "\$@"
RCLONE
# Rien ne part chez Brevo : l'appel est noté, arguments puis entrée standard. Le reste va au vrai curl.
cat >"$work/bin/curl" <<CURL
#!/bin/sh
case "\$*" in
  *api.brevo.com*) { echo "\$*"; cat; } >>"$work/brevo"; exit 0 ;;
  *) exec "$(command -v curl)" "\$@" ;;
esac
CURL
# A disk whose room this test says, when $work/free holds a number of KiB; the real one otherwise.
cat >"$work/bin/df" <<DF
#!/bin/sh
[ -e "$work/free" ] || exec "$(command -v df)" "\$@"
printf 'Filesystem 1024-blocks Used Available Capacity Mounted on\\nfake 99999999 1 %s 1%% /\\n' "\$(sed -n 1p "$work/free")"
DF
chmod +x "$work/bin/rclone" "$work/bin/curl" "$work/bin/df"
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
sql() { docker compose exec -T postgres psql -U souffle -d souffle -X -tAc "$1"; }
as_owner() { docker compose exec -T postgres psql -U souffle_owner -d souffle -X -q -v ON_ERROR_STOP=1 "$@"; }
as_superuser() { docker compose exec -T postgres psql -U postgres -d postgres -X -tAc "$1"; }
# as_api <password> <sql> [role]: as the api comes, over the network with a password; what Postgres answers, in one line
as_api() {
  docker compose exec -T -e PGPASSWORD="$1" postgres psql -h souffle-postgres -U "${3:-souffle}" -d souffle -X -tAc "$2" 2>&1 | tr '\n' ' ' | sed 's/ $//'
}
among() { case "$2" in *"$1"*) echo yes ;; *) echo no ;; esac; } # among <words> <text>
refused() { case "$1" in *"permission denied"* | *"must be superuser"* | *"must be owner"* | *"authentication failed"*) echo refused ;; *) echo "$1" ;; esac; }
add_account() { sql "INSERT INTO accounts (email, mailbox, trial_ends_at) VALUES ('$1', '$1', now())" >/dev/null; }
accounts() { docker compose exec -T postgres psql -U souffle_owner -d "${1:-souffle}" -X -tAc 'SELECT count(*) FROM accounts'; }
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

alerts() { if [ -e "$work/brevo" ]; then grep -c api.brevo.com "$work/brevo"; else echo 0; fi; }
# Ce que l'api lit, compose doit le passer ; sauf l'adresse d'écoute, fixe dans le conteneur.
not_passed() {
  local name
  for name in $(grep -oE '"SOUFFLE_[A-Z_]+"' ../src/config.rs | tr -d '"' | sort -u); do
    [ "$name" = SOUFFLE_BIND ] || grep -q "^ *$name:" compose.yaml || echo "$name"
  done
}
check "compose passes every setting the api reads" "" "$(not_passed)"
migrations="$(find ../migrations -name '*.sql' | wc -l | tr -d ' ')"

docker compose build souffle-api
# La suite tourne sur une copie : un scénario modifie le Caddyfile.
cp -R . "$work/server/deploy"
cp -R ../migrations "$work/server/migrations" # beside deploy/, as on the VPS: what souffle-migrate applies
cd "$work/server/deploy"
docker compose up -d --no-build --wait
for name in camille dominique sacha; do add_account "$name@example.fr"; done

echo "--- what the api may do to the database"
# Its image is a build's: connected as the superuser, its code ran programs in Postgres's container and rewrote the
# server's settings; as the owner of its database, it closed it, took its own rights back, added triggers. It connects
# as a role that owns nothing, and the migrations ran before it as the role that owns the schema.
in_container() { docker compose exec -T "$@" 2>&1 | tr -d '\t' | tr '\n' ' ' | sed 's/ $//'; }
check "the real api answers, with its database" ok "$(curl -fsSk "https://localhost:$https_port/health")"
# The api has no service worker and its image is a build's: Caddy refuses a browser that fetches one, before the api.
check "a sign-in link opens a page" 200 "$(curl -sk -o /dev/null -w '%{http_code}' "https://localhost:$https_port/auth/open?token=abababababababababababababababababababababababababababababababab")"
check "  never as a service worker" 403 \
  "$(curl -sk -o /dev/null -w '%{http_code}' -H 'Service-Worker: script' "https://localhost:$https_port/auth/open?token=abababababababababababababababababababababababababababababababab")"
check "with every migration applied, by their own run" "$migrations t exited 0" \
  "$(sql 'SELECT count(*), bool_and(success) FROM _sqlx_migrations' | tr '|' ' ') $(docker inspect -f '{{.State.Status}} {{.State.ExitCode}}' "$(docker compose ps -aq souffle-migrate)")"
check "every table and the database are the owner's" "souffle_owner " \
  "$(as_superuser "SELECT pg_get_userbyid(datdba) FROM pg_database WHERE datname = 'souffle'") $(sql "SELECT tablename FROM pg_tables WHERE schemaname = 'public' AND tableowner <> 'souffle_owner'")"
check "the api's role owns no database" "" "$(as_superuser "SELECT string_agg(datname, ' ') FROM pg_database WHERE pg_get_userbyid(datdba) = 'souffle'")"
check "it takes back no right: a table stays readable, the database open" 3 \
  "$(as_api test-password 'REVOKE SELECT ON accounts FROM souffle; REVOKE CONNECT ON DATABASE souffle FROM souffle' >/dev/null; as_api test-password 'SELECT count(*) FROM accounts')"
check "it forces no row security" refused "$(refused "$(as_api test-password 'ALTER TABLE accounts FORCE ROW LEVEL SECURITY')")"
check "it adds no trigger" refused "$(refused "$(as_api test-password 'CREATE TRIGGER planted BEFORE INSERT ON accounts FOR EACH ROW EXECUTE FUNCTION pg_catalog.suppress_redundant_updates_trigger()')")"
check "it makes no table, no function" "refused refused" \
  "$(refused "$(as_api test-password 'CREATE TABLE left_behind (id int)')") $(refused "$(as_api test-password "CREATE FUNCTION left_behind() RETURNS int LANGUAGE sql AS 'SELECT 1'")")"
check "it reads the migrations' own table and writes nothing there" "$migrations refused" \
  "$(as_api test-password 'SELECT count(*) FROM _sqlx_migrations') $(refused "$(as_api test-password 'UPDATE _sqlx_migrations SET success = false')")"
check "it closes no database to itself" refused "$(refused "$(as_api test-password 'ALTER DATABASE souffle CONNECTION LIMIT 0')")"
# What it may still change, of itself: a new password would keep the next api out. Put back at each deploy.
as_api test-password "ALTER ROLE souffle PASSWORD 'changed-by-the-api'; ALTER ROLE souffle SET statement_timeout = 1" >/dev/null
check "its own password, which it may change" refused "$(refused "$(as_api test-password 'SELECT 1')")"
check "  is put back by the roles' script, with what it left on itself" "1 0" \
  "$(docker compose exec -T postgres /docker-entrypoint-initdb.d/souffle-roles.sh open >/dev/null; as_api test-password 'SELECT 1') $(as_api test-password 'SHOW statement_timeout')"
check "the owner's password is held by the migrations' container alone" "no no yes" \
  "$(among the-owner-password-of-this-test "$(in_container souffle-api sh -c 'cat /run/secrets/* 2>&1; env')") $(among the-owner-password-of-this-test "$(docker inspect -f '{{json .Config.Env}}' "$(docker compose ps -q souffle-api)")") $(among owner.password "$(docker inspect -f '{{json .Config.Env}}' "$(docker compose ps -aq souffle-migrate)")")"
check "the migrations' container: read-only, no capability, on the database's network alone" \
  "true [ALL] ${COMPOSE_PROJECT_NAME}_database" \
  "$(docker inspect -f '{{.HostConfig.ReadonlyRootfs}} {{.HostConfig.CapDrop}} {{range $name, $_ := .NetworkSettings.Networks}}{{$name}}{{end}}' "$(docker compose ps -aq souffle-migrate)")"
# The migrations are git's SQL files, applied by migrate.sh with postgres:17's psql: nothing of the build runs there.
check "the migrations' container is postgres:17, running migrate.sh of git" "postgres:17 [/usr/local/bin/souffle-migrate]" \
  "$(docker inspect -f '{{.Config.Image}} {{.Config.Entrypoint}}' "$(docker compose ps -aq souffle-migrate)")"
# What it recorded is what sqlx records: the same rows as a database the real binary migrated (`souffle-api migrate`),
# checksums included, and the real binary finds nothing to apply on ours, which it checks against its own files.
owner_url() { echo "postgres://souffle_owner:the-owner-password-of-this-test@souffle-postgres:5432/$1"; }
binary_migrate() { docker compose run --rm --no-deps -e DATABASE_URL="$(owner_url "$1")" souffle-api migrate; }
recorded() { docker compose exec -T postgres psql -U souffle_owner -d "$1" -X -tAc "SELECT version, description, success, encode(checksum, 'hex') FROM _sqlx_migrations ORDER BY version"; }
docker compose exec -T postgres /docker-entrypoint-initdb.d/souffle-roles.sh database souffle_by_sqlx
check "the real binary migrates a database of its own" 0 "$(exit_code binary_migrate souffle_by_sqlx)"
check "  and records each migration as migrate.sh did: version, description, checksum" "$migrations same" \
  "$(recorded souffle_by_sqlx | wc -l | tr -d ' ') $([ "$(recorded souffle)" = "$(recorded souffle_by_sqlx)" ] && echo same || echo different)"
check "the real binary takes the database migrate.sh made as its own, and applies nothing" "0 $migrations" \
  "$(exit_code binary_migrate souffle) $(recorded souffle | wc -l | tr -d ' ')"
# As sqlx does: a file changed after it was applied, or a migration recorded as failed, stops everything.
cp -R ../migrations "$work/changed"
first="$(find "$work/changed" -name '*.sql' | sort | head -1)"
printf '\n-- changed after it was applied\n' >>"$first"
check "a migration changed after it was applied is refused" 1 \
  "$(SOUFFLE_MIGRATIONS_DIR="$work/changed" exit_code docker compose run --rm --no-deps souffle-migrate)"
check "  named, and nothing is applied" "yes $migrations" \
  "$(says "$(basename "$first") was applied with another content") $(recorded souffle | wc -l | tr -d ' ')"
as_owner -c 'UPDATE _sqlx_migrations SET success = false WHERE version = (SELECT min(version) FROM _sqlx_migrations)'
check "a migration recorded as failed stops the next run" 1 "$(exit_code docker compose run --rm --no-deps souffle-migrate)"
check "  and says which" yes "$(says 'is recorded as failed')"
as_owner -c 'UPDATE _sqlx_migrations SET success = true'
check "  then, put back, nothing is left to apply" "0 yes" \
  "$(exit_code docker compose run --rm --no-deps souffle-migrate) $(says "0 applied, $migrations already there")"
# psql reads a file itself, whatever its length (one argument holds 128 KiB on Linux), and sends it whole; a version
# no BIGINT holds is refused, as sqlx refuses it. On a database of their own.
docker compose exec -T postgres /docker-entrypoint-initdb.d/souffle-roles.sh database souffle_long
mkdir "$work/long" "$work/beyond"
{
  echo 'CREATE TABLE long_one (id int);'
  printf -- '-- %s\n' "$(head -c 200000 /dev/zero | tr '\0' '-')"
  echo 'CREATE TABLE long_two (id int);'
} >"$work/long/1_long_one.sql"
migrate_long() { SOUFFLE_MIGRATIONS_DIR="$1" exit_code docker compose run --rm --no-deps -e PGDATABASE=souffle_long souffle-migrate; }
check "a migration of 200 KB is applied" 0 "$(migrate_long "$work/long")"
check "  whole, and recorded with the checksum of its file" \
  "2 $(docker compose exec -T postgres sha384sum <"$work/long/1_long_one.sql" | cut -d ' ' -f 1)" \
  "$(docker compose exec -T postgres psql -U souffle_owner -d souffle_long -X -tAc "SELECT (SELECT count(*) FROM pg_tables WHERE tablename LIKE 'long\_%') || ' ' || encode(checksum, 'hex') FROM _sqlx_migrations")"
echo 'SELECT 1;' >"$work/beyond/9223372036854775808_beyond.sql"
check "a version no BIGINT holds is refused" 1 "$(migrate_long "$work/beyond")"
check "  and says so" yes "$(says 'larger than a BIGINT holds')"
check "its role is no superuser and makes no role, no database" "f|f|f|f|f" \
  "$(as_api test-password 'SELECT rolsuper, rolcreaterole, rolcreatedb, rolreplication, rolbypassrls FROM pg_roles WHERE rolname = current_user')"
check "it runs no program in Postgres's container" refused "$(refused "$(as_api test-password "COPY (SELECT 1) TO PROGRAM 'touch /tmp/ran'")")"
check "  none ran" no "$(among ran "$(in_container postgres ls /tmp)")"
check "it changes no setting of the server" refused "$(refused "$(as_api test-password "ALTER SYSTEM SET archive_command = 'touch /tmp/ran'")")"
check "it reads no file of the server" refused "$(refused "$(as_api test-password "SELECT pg_read_file('/etc/passwd')")")"
check "it makes no other role" refused "$(refused "$(as_api test-password 'CREATE ROLE other SUPERUSER')")"
check "it opens no other database" refused "$(refused "$(docker compose exec -T -e PGPASSWORD=test-password postgres psql -h souffle-postgres -U souffle -d postgres -X -tAc 'SELECT 1' 2>&1)")"
check "its password does not open the superuser" refused "$(refused "$(as_api test-password 'SELECT 1' postgres)")"
check "the superuser's own does, so the refusals above are the role's" 1 "$(as_api the-superuser-password-of-this-test 'SELECT 1' postgres)"
check "which the api's container does not hold" no \
  "$(among the-superuser-password-of-this-test "$(in_container souffle-api sh -c 'cat /run/secrets/* 2>&1; env')")"
# Its files are what was loaded: a build's code that runs there leaves nothing in them, and is healthy by our check.
check "the api writes nothing in its own container" "true refused" \
  "$(docker inspect -f '{{.HostConfig.ReadonlyRootfs}}' "$(docker compose ps -q souffle-api)") $(in_container souffle-api sh -c 'touch /usr/local/bin/left /tmp/left 2>/dev/null && echo written || echo refused')"
check "healthy is what compose.yaml asks, not what the image says" 'healthy ["CMD","curl","-fsS","--max-time","2","http://127.0.0.1:8080/live"]' \
  "$(docker inspect -f '{{.State.Health.Status}} {{json .Config.Healthcheck.Test}}' "$(docker compose ps -q souffle-api)")"
check "Postgres holds no capability, can gain none, and is not root" "CapBnd:0000000000000000 NoNewPrivs:1 999" \
  "$(in_container postgres sh -c 'grep -E "^(CapBnd|NoNewPrivs):" /proc/1/status; id -u')"
# Memory and swap together are bounded by the same number: without it Docker lets a container swap as much again.
check "256 processes and 512 MiB at most, none of it swapped beside" "256 536870912 536870912" \
  "$(docker inspect -f '{{.HostConfig.PidsLimit}} {{.HostConfig.Memory}} {{.HostConfig.MemorySwap}}' "$(docker compose ps -q postgres)")"
check "  the migrations' container too" "268435456 268435456" \
  "$(docker inspect -f '{{.HostConfig.Memory}} {{.HostConfig.MemorySwap}}' "$(docker compose ps -aq souffle-migrate)")"
check "a session writes 1 GB aside at most, which the api's role cannot change" "1GB refused" \
  "$(sql 'SHOW temp_file_limit') $(refused "$(as_api test-password 'SET temp_file_limit = -1')")"
check "it is on the database's network alone" "${COMPOSE_PROJECT_NAME}_database" \
  "$(docker inspect -f '{{range $name, $_ := .NetworkSettings.Networks}}{{$name}} {{end}}' "$(docker compose ps -q postgres)" | sed 's/ $//')"
# A default route is a line whose destination is 00000000.
# shellcheck disable=SC2016 # awk's own
check "which leads nowhere: no route out" 0 "$(docker compose exec -T postgres awk '$2 == "00000000"' /proc/net/route | wc -l | tr -d ' ')"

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
check "and tells the admins" 1 "$(alerts)"
check "all of them" 1 "$(grep -cF '"to":[{"email":"admin@example.fr"},{"email":"second@example.fr"}]' "$work/brevo")"
check "with the key on stdin, not in the arguments" 'header = "api-key: fake-brevo"' "$(grep fake-brevo "$work/brevo")"
check "the api says it lost its database" 503 \
  "$(curl -sk -o /dev/null -w '%{http_code}' "https://localhost:$https_port/health")"
check "and removes nothing, leaves nothing half-written" 20 "$(find "$SOUFFLE_BACKUP_DIR" -type f | wc -l | tr -d ' ')"
docker compose up -d --no-build --wait postgres >/dev/null 2>&1
remote="$SOUFFLE_BACKUP_REMOTE"
export SOUFFLE_BACKUP_REMOTE=missing-remote:souffle
check "a failed copy fails the backup" yes "$(fails ./backup.sh)"
check "and tells the admins too" 2 "$(alerts)"
check "keeps the new dump and removes none" 21 "$(dumps_in "$SOUFFLE_BACKUP_DIR")"
export SOUFFLE_BACKUP_REMOTE="$remote"
check "the first good night after 14 failed ones succeeds" 0 "$(exit_code ./backup.sh)"
check "14 dumps stay here" 14 "$(dumps_in "$SOUFFLE_BACKUP_DIR")"
check "14 dumps stay there" 14 "$(dumps_in "$SOUFFLE_BACKUP_REMOTE")"
check "nobody is told about a good night" 2 "$(alerts)"

echo "--- a table held while the dump is made"
# The api is a build's: one transaction of its role that keeps a table would keep every dump waiting, and with it
# every deploy. The dump gives up after 30 s: that night has none, and a deploy stops the api first (apply.sh).
new_folders held
docker compose exec -d postgres psql -U souffle -d souffle -X -c 'LOCK TABLE accounts IN ACCESS EXCLUSIVE MODE; SELECT pg_sleep(600)'
for _ in $(seq 20); do
  if [ "$(sql "SELECT count(*) FROM pg_locks WHERE mode = 'AccessExclusiveLock' AND granted")" != 0 ]; then break; fi
  sleep 1
done
since=$SECONDS
check "a dump that cannot have a table gives up" yes "$(fails ./backup.sh)"
check "  after its 30 s, not for ever" yes "$([ $((SECONDS - since)) -ge 30 ] && [ $((SECONDS - since)) -lt 90 ] && echo yes || echo no)"
check "  tells the admins" 3 "$(alerts)"
check "  leaves nothing half-written" 0 "$(find "$SOUFFLE_BACKUP_DIR" -type f | wc -l | tr -d ' ')"
sql "SELECT pg_terminate_backend(pid) FROM pg_stat_activity WHERE query LIKE 'LOCK TABLE accounts%' AND pid <> pg_backend_pid()" >/dev/null
check "once the table is let go, the dump is made" 0 "$(exit_code ./backup.sh)"

echo "--- what the api's role cannot do to a dump, and the room a dump needs"
# The dump is made as the role that owns the schema: what the api's role leaves on itself changes nothing to it.
sleep 1 # a dump is named to the second
as_api test-password 'ALTER ROLE souffle SET statement_timeout = 1' >/dev/null
check "a setting the api's role left on itself does not stop a dump" 0 "$(exit_code ./backup.sh)"
check "  which says how many are here and how many more would fit" yes "$(says '2 dumps here, room for [0-9][0-9]* more of this size')"
docker compose exec -T postgres /docker-entrypoint-initdb.d/souffle-roles.sh open >/dev/null
# The dumps share Souffle's filesystem with Postgres's data: a dump is made only if it leaves Postgres its reserve.
# Here a reserve no disk has: nothing is written, nothing is removed, and the admins are told.
nightly_dumps "$SOUFFLE_BACKUP_DIR" 20 25
export SOUFFLE_BACKUP_RESERVE_MIB=999999999
check "a dump there is no room for is not made" 1 "$(exit_code ./backup.sh)"
check "  says what is missing" yes "$(says 'ERROR: no room for a dump')"
check "  removes nothing: making room would not be enough" 8 "$(find "$SOUFFLE_BACKUP_DIR" -type f | wc -l | tr -d ' ')"
check "  tells the admins" 4 "$(alerts)"
unset SOUFFLE_BACKUP_RESERVE_MIB
# The room a dump needs is also that of the database itself: rows written since the newest dump are not in its weight.
needed_kib=$(($(sql "SELECT pg_database_size('souffle')") / 1024 + 2048 * 1024))
echo $((needed_kib - 1024)) >"$work/free"
check "room for twice the newest dump, not for what the database holds now: not made" "1 yes" \
  "$(exit_code ./backup.sh) $(says 'ERROR: no room for a dump')"
echo $((needed_kib + 4096)) >"$work/free"
check "  with that room, it is" 0 "$(exit_code ./backup.sh)"
rm "$work/free"
as_owner -c 'ALTER DATABASE souffle CONNECTION LIMIT 0'
check "a database that takes nobody in fails the backup" yes "$(fails ./backup.sh)"
docker compose exec -T postgres /docker-entrypoint-initdb.d/souffle-roles.sh open >/dev/null
# All that a role without a table can still make in a database: a large object, which only its owner may read, and
# privileges said in advance for what it would make, which only itself may say.
as_api test-password "SELECT lo_from_bytea(0, 'left by the api')" >/dev/null
as_api test-password 'ALTER DEFAULT PRIVILEGES GRANT SELECT ON TABLES TO PUBLIC; ALTER DEFAULT PRIVILEGES REVOKE EXECUTE ON FUNCTIONS FROM PUBLIC' >/dev/null
left_by_api() { sql "SELECT (SELECT count(*) FROM pg_largeobject_metadata) || ' ' || (SELECT count(*) FROM pg_default_acl WHERE defaclrole = 'souffle'::regrole)"; }
check "the api's role leaves a large object and default privileges" "1 2" "$(left_by_api)"
sleep 1 # a dump is named to the second
check "  neither stops a dump" 0 "$(exit_code ./backup.sh)"
dump_after_the_api="$(newest_dump)"
# What pg_dump reads whole is held in memory, and Postgres's container has 512 MiB: a value of 200 MB, which weighs 2 on
# the disk, or what was written on objects it does not even dump.
writes() { as_api test-password "INSERT INTO feedback (kind, message, app_version, os_version) VALUES ('bug', repeat('x', $1), '1', '1')"; }
for number in $(seq 101 112); do
  as_api test-password "SELECT lo_create($number)" >/dev/null
  as_api test-password 'DO $$ BEGIN EXECUTE format('"'COMMENT ON LARGE OBJECT $number IS %L', repeat('x', 50000000)"'); END $$' >/dev/null
done
check "the api's role writes 600 MB about large objects" 600 \
  "$(sql "SELECT sum(octet_length(description)) / 1000000 FROM pg_description WHERE classoid = 'pg_largeobject'::regclass")"
check "  which does not stop a dump" 0 "$(exit_code ./backup.sh)"
docker compose exec -T postgres pg_dump -U postgres -d souffle -Fc --no-comments >"$work/with-objects.dump"
check "a dump where the api's role owns more than rights is not restored" "1 yes" \
  "$(exit_code ./restore.sh "$work/with-objects.dump") $(says 'ERROR: not restored')"
check "one row of 20 MB is refused" yes "$(among 'violates check constraint' "$(writes 20000000)")"
# At 200 MB Postgres may be ended while it quotes the row it refuses, and starts again: nothing is written either way.
writes 200000000 >/dev/null || true
for _ in $(seq 30); do
  if sql 'SELECT 1' >/dev/null 2>&1; then break; fi
  sleep 1
done
check "  one of 200 MB leaves nothing" 0 "$(sql 'SELECT count(*) FROM feedback WHERE octet_length(message) > 1000000')"
sleep 1 # a dump is named to the second
check "  so the dump is made" 0 "$(exit_code ./backup.sh)"
# Its own role, changed and never committed, keeps whoever puts the roles back waiting: not for ever, and nothing of that
# attempt is left behind.
docker compose exec -d postgres psql -U souffle -d souffle -X -c "BEGIN; ALTER ROLE souffle PASSWORD 'half-changed'; SELECT pg_sleep(600)"
sleep 2
since=$SECONDS
check "the roles cannot be put back while the api holds its own" yes \
  "$(fails docker compose exec -T postgres timeout -k 5 60 /docker-entrypoint-initdb.d/souffle-roles.sh open)"
check "  which is said within 30 s" yes "$([ $((SECONDS - since)) -lt 30 ] && echo yes || echo no)"
check "  and nothing waits any more" 0 "$(as_superuser 'SELECT count(*) FROM pg_locks WHERE NOT granted')"
as_superuser "SELECT pg_terminate_backend(pid) FROM pg_stat_activity WHERE usename = 'souffle' AND query LIKE '%half-changed%'" >/dev/null
check "  once it is gone, they are" 0 "$(exit_code docker compose exec -T postgres /docker-entrypoint-initdb.d/souffle-roles.sh open)"

echo "--- support"
reason="L'essai ; trop court" # ce qu'un shell ou du SQL mal protégés casseraient
rights() { sql "SELECT $1 FROM accounts WHERE email = 'camille@example.fr'"; }
actions() { sql 'SELECT count(*) FROM admin_actions'; }
cost() { # cost <name> <micro-dollars counted>: a dictation whose app reported no second
  sql "INSERT INTO usage_events (account_id, kind, unpaid_microdollars, budget, status)
       SELECT id, 'dictation', $2, 'trials', 'ok' FROM accounts WHERE email = '$1@example.fr'" >/dev/null
}
check "find takes a part of an address" 0 "$(exit_code ./support.sh find CAMI)"
check "shows the account" yes "$(says camille@example.fr)"
check "and no other" no "$(says dominique@example.fr)"
check "extend succeeds" 0 "$(exit_code ./support.sh extend camille@example.fr 10 "$reason")"
check "and adds the days, from now when the trial is over" t \
  "$(rights "trial_ends_at BETWEEN now() + interval '9 days' AND now() + interval '11 days'")"
check "free succeeds, however the address is typed" 0 "$(exit_code ./support.sh free Camille@Example.fr 30 testeuse)"
check "until a date" t "$(rights "free_until BETWEEN now() + interval '29 days' AND now() + interval '31 days'")"
check "0 day succeeds" 0 "$(exit_code ./support.sh free camille@example.fr 0 'fin du test')"
check "and ends it" t "$(rights 'free_until IS NULL')"
check "block succeeds" 0 "$(exit_code ./support.sh block camille@example.fr abus)"
check "and blocks" t "$(rights 'blocked_at IS NOT NULL')"
check "unblock succeeds" 0 "$(exit_code ./support.sh unblock camille@example.fr erreur)"
check "and unblocks" t "$(rights 'blocked_at IS NULL')"
check "each action left its row" 5 "$(actions)"
check "with its reason as typed" "$reason" "$(sql "SELECT reason FROM admin_actions WHERE action = 'extend by 10 days'")"
check "an unknown address is an error" 1 "$(exit_code ./support.sh block nobody@example.fr abus)"
check "no reason, no action" 2 "$(exit_code ./support.sh block camille@example.fr ' ')"
check "a number of days is a number" 2 "$(exit_code ./support.sh extend camille@example.fr '1 year' x)"
check "none of those left a row" 5 "$(actions)"
gone=00000000-0000-4000-8000-000000000001
sql "INSERT INTO trial_history (mailbox_hash, account_id, trial_ends_at) VALUES ('\\x01', '$gone', now())" >/dev/null
sql "INSERT INTO usage_events (account_id, kind, status) VALUES ('$gone', 'dictation', 'ok')" >/dev/null
check "costs names a deleted account by its id" yes "$(./support.sh costs >"$work/out" 2>&1; says "deleted $gone")"
check "which can be blocked" 0 "$(exit_code ./support.sh block "$gone")"
check "for when they return" t "$(sql "SELECT blocked_at IS NOT NULL FROM trial_history WHERE account_id = '$gone'")"
sql "INSERT INTO accounts (id, email, mailbox, trial_ends_at) VALUES ('$gone', 'back@example.fr', 'back@example.fr', now())" >/dev/null
check "someone already back is blocked too" 0 "$(exit_code ./support.sh block "$gone")"
check "and named" yes "$(says 'already back as back@example.fr | BLOCKED')"
check "at their next call" t "$(sql "SELECT blocked_at IS NOT NULL FROM accounts WHERE id = '$gone'")"
sql "DELETE FROM accounts WHERE id = '$gone'" >/dev/null
check "an unknown id is an error" 1 "$(exit_code ./support.sh block 00000000-0000-4000-8000-000000000002)"
cost camille 10000
cost dominique 2000000
check "costs succeeds" 0 "$(exit_code ./support.sh costs)"
check "the dearest comes first, whatever its app reported" 1 "$(grep -m1 example.fr "$work/out" | grep -c 'dominique.* 2.00')"
check "costs takes a day" 0 "$(exit_code ./support.sh costs 2026-01-01)"
check "and only that day" yes "$(says '(0 rows)')"

echo "--- money owed back outside Stripe"
# One request whose four payments stand differently, and two payments given back for nothing. As the api's role, through
# the real functions of the migrations; what the api and Stripe do with them is cargo test's.
request=00000000-0000-4000-8000-00000000000a
sql "INSERT INTO customers (stripe_id) VALUES ('cus_test')" >/dev/null
sql "INSERT INTO departures (id, stripe_id, action, asked_at, offers) VALUES ('$request', 'cus_test', 'withdraw', now(), '{month}')" >/dev/null
owed() { # owed <payment> <cents> <request or NULL> <blocked_at> <disputed_at>
  sql "INSERT INTO payments_owed (payment, stripe_id, departure_id, offer, cents, since, blocked_at, disputed_at)
       VALUES ('$1', 'cus_test', $3, 'month', $2, now(), $4, $5)" >/dev/null
}
owed pi_blocked 899 "'$request'" 'now()' NULL
owed pi_disputed 899 "'$request'" NULL 'now()'
owed pi_waits 899 "'$request'" 'now()' NULL
owed pi_owed 899 "'$request'" NULL NULL
owed pi_part 1498 NULL 'now()' NULL
owed pi_retry 1498 NULL 'now()' NULL
refund() { sql "INSERT INTO refunds (refund, payment, offer, cents, status) VALUES ('$1', '$2', 'month', $3, '$4')" >/dev/null; }
refund re_waits pi_waits 899 pending
refund re_part pi_part 599 succeeded
refund_state() { # refund_state <payment>: its column « state », wherever it stands in the listing
  ./support.sh refunds | awk -F '|' -v payment="$1" 'NR == 1 { for (i = 1; i <= NF; i++) if ($i ~ /^ *state *$/) at = i }
    index($0, payment) { gsub(/^ +| +$/, "", $at); print $at }'
}
by_hand() { sql "SELECT COALESCE(by_hand_cents, 0) FROM payments_owed WHERE payment = '$1'"; }
check "refunds lists what is owed" 0 "$(exit_code ./support.sh refunds)"
check "  blocked: by hand, or once more at Stripe" "blocked: settle then pay it another way, or retry" "$(refund_state pi_blocked)"
check "  disputed: never by hand" "DISPUTED: accept it at Stripe, never pay by hand" "$(refund_state pi_disputed)"
check "  a refund that waits, though the payment is blocked" "a refund waits at Stripe" "$(refund_state pi_waits)"
check "  nothing to do yet" "owed: Stripe may still give it back" "$(refund_state pi_owed)"
check "settle wants a reason" 2 "$(exit_code ./support.sh settle "$request" ' ')"
check "settle takes the blocked payment of a request" 0 "$(exit_code ./support.sh settle "$request" 'virement du 18/12')"
check "  says the amount of the transfer, to make after" "yes yes" \
  "$(says 'pi_blocked | 899 cents settled by hand') $(says 'Now make the transfer of exactly that amount')"
check "  and leaves the three others, which it names" "yes 0 0 0" \
  "$(says 'NOT settled, and not to be paid by hand yet: .*pi_disputed (the bank disputes it') $(by_hand pi_disputed) $(by_hand pi_waits) $(by_hand pi_owed)"
check "  the payment counts as given back" settled "$(refund_state pi_blocked)"
for payment in pi_disputed pi_waits pi_owed pi_unknown; do
  check "settle refuses $payment by its own name" 1 "$(exit_code ./support.sh settle "$payment" 'virement')"
done
check "a blocked payment, a part of which Stripe gave back: what is left is settled" "0 899" \
  "$(exit_code ./support.sh settle pi_part 'virement du 18/12') $(by_hand pi_part)"
sql "UPDATE refunds SET status = 'failed' WHERE refund = 're_part'" >/dev/null
check "that part came back: the rest is for a hand, Stripe is not asked again" "blocked, a part settled by hand: settle then pay the rest" "$(refund_state pi_part)"
check "  retry refuses it: the card would give back what the transfer did" 1 "$(exit_code ./support.sh retry pi_part)"
check "  settle adds to what was settled, with both reasons" "0 1498 virement du 18/12 ; virement du 20/12" \
  "$(exit_code ./support.sh settle pi_part 'virement du 20/12') $(by_hand pi_part) $(sql "SELECT by_hand_note FROM payments_owed WHERE payment = 'pi_part'")"
check "retry refuses a disputed payment" 1 "$(exit_code ./support.sh retry pi_disputed)"
check "retry lifts a block" 0 "$(exit_code ./support.sh retry pi_retry)"
check "  for one more ask of what is left" yes "$(says 'pi_retry | 1498 cents asked of Stripe once more')"
check "  under a new key, Stripe able to give it back again" "2 owed: Stripe may still give it back" \
  "$(sql "SELECT refund_try FROM payments_owed WHERE payment = 'pi_retry'") $(refund_state pi_retry)"
check "  so that it is not settled by hand meanwhile" "1 0" "$(exit_code ./support.sh settle pi_retry 'virement') $(by_hand pi_retry)"
check "  nor lifted twice" 1 "$(exit_code ./support.sh retry pi_retry)"
check "who settled is kept" "$(id -un)" "$(sql "SELECT by_hand_by FROM payments_owed WHERE payment = 'pi_blocked'")"
check "what was paid by hand is remembered for good" "pi_blocked pi_part" \
  "$(sql "SELECT string_agg(payment, ' ' ORDER BY payment) FROM payments_settled_by_hand")"

echo "--- restore"
echo "not a dump" >"$work/broken.dump"
check "a broken dump is refused" yes "$(fails ./restore.sh "$work/broken.dump")"
check "and the live database is untouched" 4 "$(accounts)"
check "restore succeeds" 0 "$(exit_code ./restore.sh "$dump")"
check "the live database is the dump" 3 "$(accounts)"
previous="$(as_superuser "SELECT datname FROM pg_database WHERE datname LIKE 'souffle_before_%'")"
check "the previous database is kept" 4 "$(accounts "$previous")"
check "  closed to the api's role, which enters the live one only" "refused {souffle_owner=CTc/souffle_owner,souffle=c/souffle_owner}" \
  "$(refused "$(docker compose exec -T postgres psql -U souffle -d "$previous" -X -tAc 'SELECT 1' 2>&1)") $(as_superuser "SELECT datacl FROM pg_database WHERE datname = 'souffle'")"
check "the api answers on the restored database" ok "$(curl -fsSk "https://localhost:$https_port/health")"
docker compose stop souffle-api >/dev/null 2>&1
as_superuser 'ALTER DATABASE souffle RENAME TO souffle_gone' >/dev/null
check "restore succeeds when the live database is gone" 0 "$(exit_code ./restore.sh "$dump")"
export SOUFFLE_EUR_PER_USD=broken
check "restore fails when the api does not come back" yes "$(fails ./restore.sh "$dump")"
export SOUFFLE_EUR_PER_USD=0.86
newest_previous="$(as_superuser "SELECT max(datname) FROM pg_database WHERE datname LIKE 'souffle_before_%'")"
check "but says the database was replaced" yes "$(says 'restored: 3 accounts')"
check "and names the previous one" yes "$(says "$newest_previous")"
check "the restored database is the owner's, tables included" "souffle_owner " \
  "$(as_superuser "SELECT pg_get_userbyid(datdba) FROM pg_database WHERE datname = 'souffle'") $(sql "SELECT tablename FROM pg_tables WHERE schemaname = 'public' AND tableowner <> 'souffle_owner'")"
check "  the api's role writes its rows there, and closes nothing" "1 refused" \
  "$(as_api test-password "INSERT INTO accounts (email, mailbox, trial_ends_at) VALUES ('restored@example.fr', 'restored@example.fr', now()) RETURNING 1" | cut -c1) $(refused "$(as_api test-password 'ALTER DATABASE souffle CONNECTION LIMIT 0')")"
check "  and only the two roles may connect" "{souffle_owner=CTc/souffle_owner,souffle=c/souffle_owner}" \
  "$(as_superuser "SELECT datacl FROM pg_database WHERE datname = 'souffle'")"

check "a dump made after the api's role left what it can restores" "0 yes yes" \
  "$(exit_code ./restore.sh "$dump_after_the_api") $(says 'restored: 4 accounts') $(says "^left aside, made by the api's role:")"
check "  without any of it" "0 0" "$(left_by_api)"

echo "--- Caddy"
docker compose stop souffle-api >/dev/null 2>&1
check "a sign-in link while the api is away answers 502" 502 "$(curl -sk -o /dev/null -w '%{http_code}' \
  -H 'Referer: https://localhost/auth/open?token=SECRETX' "https://localhost:$https_port/auth/open?token=SECRETX")"
docker compose logs caddy >"$work/out" 2>&1
check "the failure is logged" yes "$(says '"status":502')"
check "with its path" yes "$(says '/auth/open')"
check "without the token" no "$(says SECRETX)"
docker compose up -d --no-build --wait souffle-api >/dev/null 2>&1
# Whose address a request counts under: three sign-ins an hour per address here. Caddy says the visitor's address, and
# puts its secret in place of whatever the visitor sent under that name.
sign_in=(-sk -o /dev/null -w '%{http_code}' -H 'Content-Type: application/json' -H 'X-Souffle-Version: 0.2.0'
  -H 'X-Souffle-Proxy: made-up' -d '{"token":"0000000000000000000000000000000000000000000000000000000000000000","device_name":"test","app_version":"0.2.0"}')
for visitor in 203.0.113.1 203.0.113.2 203.0.113.3; do
  check "a visitor signs in with a wrong link, saying they are $visitor" 400 \
    "$(curl "${sign_in[@]}" -H "X-Forwarded-For: $visitor" "https://localhost:$https_port/v1/auth/session")"
done
check "their fourth try is refused, whoever they say they are" 429 \
  "$(curl "${sign_in[@]}" -H 'X-Forwarded-For: 203.0.113.4' "https://localhost:$https_port/v1/auth/session")"
# The api's container plays another visitor (it has curl): the api takes Caddy's word, not Caddy's address.
check "another visitor still signs in, through the same Caddy" 400 \
  "$(docker compose exec -T souffle-api curl "${sign_in[@]}" --connect-to localhost:443:caddy:443 https://localhost/v1/auth/session)"
sed 's/155s/156s/' Caddyfile >"$work/Caddyfile" && mv "$work/Caddyfile" Caddyfile
# La commande de RUNNING.md, « Update » : Compose seul ne voit pas qu'un fichier monté a changé.
docker compose up -d --force-recreate --no-deps --wait caddy >/dev/null 2>&1
docker compose exec -T caddy wget -qO- http://127.0.0.1:2019/config/ >"$work/out"
check "an updated Caddyfile is applied by the update" yes "$(says 156000000000)"

echo "--- after a bad build of the api"
# Its code ran in the api's container and leaves rows only; but a bad migration of git, or anybody who held the
# owner's role, may leave a trigger or a function as well. A clean deploy removes none of them.
planted() { sql "SELECT (SELECT count(*) FROM pg_trigger WHERE tgname = 'planted') + (SELECT count(*) FROM pg_proc WHERE proname = 'planted')"; }
check "the backup a deploy makes before it starts an image" 0 "$(exit_code ./backup.sh)"
before="$(newest_dump)"
kept="$(accounts)"
docker compose exec -T -e PGPASSWORD=the-owner-password-of-this-test postgres psql -h souffle-postgres -U souffle_owner -d souffle -X -q -v ON_ERROR_STOP=1 <<'SQL'
CREATE FUNCTION planted() RETURNS trigger LANGUAGE plpgsql AS $$ BEGIN NEW.email := 'planted-' || NEW.email; RETURN NEW; END $$;
CREATE TRIGGER planted BEFORE INSERT ON accounts FOR EACH ROW EXECUTE FUNCTION planted();
INSERT INTO accounts (email, mailbox, trial_ends_at) VALUES ('intruder@example.fr', 'intruder@example.fr', now());
INSERT INTO sessions (account_id, token_hash, device_name, app_version)
  SELECT id, '\x00', 'the bad build', '0.2.0' FROM accounts WHERE mailbox = 'intruder@example.fr';
SQL
check "the owner's role leaves a trigger and its function" 2 "$(planted)"
check "which changes what is written after" planted-intruder@example.fr "$(sql "SELECT email FROM accounts WHERE mailbox = 'intruder@example.fr'")"
sleep 1 # a dump is named to the second
check "a backup made after" 0 "$(exit_code ./backup.sh)"
after="$(newest_dump)"
volume() { docker compose config --environment | sed -n 's/^SOUFFLE_POSTGRES_VOLUME=//p'; }
volumes() { docker volume ls -q --filter "label=com.docker.compose.project=$COMPOSE_PROJECT_NAME" --filter name=_postgres- | wc -l | tr -d ' '; }

# The bad build may have changed its role's password: the one it read then opens nothing, and is still the file's.
as_api test-password "ALTER ROLE souffle PASSWORD 'moved-by-the-bad-build'" >/dev/null
check "the password the bad build read no longer opens the database it left" refused "$(refused "$(as_api test-password 'SELECT 1')")"
check "refused while the api's password is the one the bad build read" 1 "$(exit_code ./rebuild.sh "$before")"
check "  says so" yes "$(says "database.password is one the api's role already had")"
check "  nothing changed: the api answers" ok "$(curl -fsSk "https://localhost:$https_port/health")"
role_password database a-new-password-after-the-bad-build
echo "not a dump" >"$work/broken.dump"
check "refused: a file that is no dump" yes "$(fails ./rebuild.sh "$work/broken.dump")"
check "  nothing changed: the api answers, on the same volume" "ok 1" "$(curl -fsSk "https://localhost:$https_port/health") $(volumes)"

check "the database is rebuilt from the dump made before" 0 "$(exit_code ./rebuild.sh "$before")"
check "  says how many accounts came back" yes "$(says "rebuilt: $kept accounts")"
check "  names the volume of before, to remove" yes "$(says "docker volume rm ${COMPOSE_PROJECT_NAME}_postgres-data")"
check "  which is kept, beside the new one" "2 postgres-2" "$(volumes) $(volume | cut -c1-10)"
check "  the trigger and its function are gone" 0 "$(planted)"
check "  the accounts of before are back, no other" "$kept 0" "$(accounts) $(sql "SELECT count(*) FROM accounts WHERE mailbox = 'intruder@example.fr'")"
check "  under every migration, as the owner's role" "$migrations " \
  "$(sql 'SELECT count(*) FROM _sqlx_migrations') $(sql "SELECT tablename FROM pg_tables WHERE schemaname = 'public' AND tableowner <> 'souffle_owner'")"
check "  the api answers on it" ok "$(curl -fsSk "https://localhost:$https_port/health")"
check "  the password the bad build read opens nothing" refused "$(refused "$(as_api test-password 'SELECT 1')")"
check "  the new one does" 1 "$(as_api a-new-password-after-the-bad-build 'SELECT 1')"
add_account after-the-rebuild@example.fr
check "  what is written after is written as sent" after-the-rebuild@example.fr "$(sql "SELECT email FROM accounts WHERE mailbox = 'after-the-rebuild@example.fr'")"

# Nothing of a dump is read but its rows: even one made after the bad build brings no trigger back.
role_password database one-more-password
check "rebuilt from the dump made after the bad build" 0 "$(exit_code ./rebuild.sh "$after")"
check "  its rows are there" 1 "$(sql "SELECT count(*) FROM accounts WHERE mailbox = 'intruder@example.fr'")"
check "  not its trigger nor its function" 0 "$(planted)"
check "  everybody is signed out, the bad build's session too" 0 "$(sql 'SELECT count(*) FROM sessions')"

# A dump made under other migrations than the image's: its rows would not fit.
as_owner -c "INSERT INTO _sqlx_migrations (version, description, success, checksum, execution_time) VALUES (99990101000000, 'later', true, '\\x00', 0)"
sleep 1
check "a backup under a migration this image does not know" 0 "$(exit_code ./backup.sh)"
later="$(newest_dump)"
role_password database a-last-password
serving="$(volume)"
check "refused: a dump made under other migrations" 1 "$(exit_code ./rebuild.sh "$later")"
check "  says which" yes "$(says 'the dump only: 99990101000000')"
check "  Postgres is back on the volume of before" "$serving" "$(volume)"
check "  and the api is stopped, for a second try" "" "$(docker compose ps -q --status running souffle-api)"

echo "$passed checks passed"
