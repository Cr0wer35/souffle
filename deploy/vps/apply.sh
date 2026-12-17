#!/bin/bash
# Puts one deploy in place, as root, called by sudo from souffle-deploy-gate and from nothing else. Installed root-owned as
# /usr/local/sbin/souffle-deploy-apply by install.sh; CI never changes it. It checks its arguments again (sudo lets any
# through), reads one tar on stdin into a fresh folder, then puts it in place. The Mac's ship scripts are its other way in
# (which call this very script: apps/api/deploy/ship.sh, ship-admin.sh, apps/web/deploy/ship.sh).
# Nothing it prints may hold a secret or someone's data: the GitHub log that shows it is public. See README.md.
#   version             what runs now, one line per target
#   api <tag>           tar: image.tar (souffle-api:<tag>), deploy/ (the files of apps/api/deploy; never .env nor secrets)
#                       and migrations/ (the SQL files of apps/api/migrations)
#   admin <tag>         tar: the built pages of apps/admin
#   site <tag> <domain> tar: pages.tar (the built pages of apps/web), compose.yaml and Caddyfile (those of apps/web/deploy)
# image.tar and the pages come from jobs that run code from npm and crates.io: they are read as hostile. The rest of a
# tar (compose files, Caddyfiles, scripts, the migrations) is taken from git by the deploy job. Only the api runs an image from a build:
# the back office and the site are files, served by the VPS's own caddy:2.
set -euo pipefail
export LC_ALL=C PATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin
umask 022

# shellcheck source-path=SCRIPTDIR source=facts.sh
. /usr/local/lib/souffle/facts.sh # config, state, api_dir, web_dir, value(), shown()
readonly admin_dir=/opt/souffle/admin
# The SQL files of apps/api/migrations, beside deploy/ as in the repository: what souffle-migrate applies.
readonly migrations_dir=/opt/souffle/migrations
# The site: its compose.yaml, Caddyfile and .env; its pages; and the installers it gives, which no deploy writes.
readonly site_dir=/opt/souffle/site installer_dir=/opt/souffle/installer
readonly image_tool=/usr/local/sbin/souffle-deploy-image
# A deploy holds a few hundred files with short names: more, or longer, is not one.
readonly max_entries=4096 max_name=200
readonly tag_re='^[0-9a-f]{7,12}(-[0-9]{12})?$'
# A build decides when its own container is healthy, stops or lets go of a table: every command that waits for one is
# cut after a time, and a command cut is a command that failed. In seconds. The api may take three minutes to stop
# (compose.yaml: the text calls already sent), then has five for its migrations and to be healthy; a dump has ten
# (backup.sh gives pg_dump five). At the very worst (Postgres restarted twice, a dump, a start, then the start of the one
# before) the api's deploy ends within 51 minutes: the deploy job of deploy.yml waits longer than that.
readonly start_seconds=300 stop_seconds=210 backup_seconds=600 answer_seconds=30
readonly kept_bytes=1048576 # of what one command says, in the logs of $state

refuse() {
  echo "refused: $1" >&2
  exit 64
}
pages_tag() { cat "$state/$1.tag" 2>/dev/null || true; } # pages_tag <admin | site>: the tag of the pages in place, or nothing

domain="$(value "$config" SOUFFLE_WEB_DOMAIN)"
max_mib="$(value "$config" SOUFFLE_DEPLOY_MAX_MIB)"
[[ "$max_mib" =~ ^[1-9][0-9]{0,4}$ ]] || max_mib=1024

case "${1:-}:$#" in
version:1) ;;
api:2 | admin:2) [[ "$2" =~ $tag_re ]] || refuse "bad tag" ;;
site:3)
  [[ "$2" =~ $tag_re ]] || refuse "bad tag"
  [ -n "$domain" ] && [ "$3" = "$domain" ] || refuse "not the site's domain"
  ;;
*) refuse "unknown command" ;;
esac

if [ "$1" = version ]; then
  printf 'api %s\nadmin %s\nsite %s\n' "$(shown "$(value "$api_dir/.env" SOUFFLE_API_TAG)")" \
    "$(shown "$(pages_tag admin)")" "$(shown "$(pages_tag site)")"
  exit 0
fi

# One deploy at a time, whoever started it.
exec 9>/run/souffle-deploy.lock
flock -w 900 9 || refuse "another deploy is still running"
install -d -o root -g root -m 755 "$state"
# What the deploy before said of this target goes before anything is received: its room is this deploy's. For root alone.
case "$1" in
api) logs=(api.log backup.log) ;;
site) logs=(site.log) ;;
*) logs=() ;;
esac
for log in "${logs[@]}"; do install -m 600 /dev/null "$state/$log"; done
work="$(mktemp -d /var/tmp/souffle-deploy.XXXXXXXX)"
# <folder>.new is where pages are extracted before they take the place of those served: gone with a deploy that stops.
# How it ended, for souffle-status: « <when> <target> <tag> <status> ».
readonly target="$1" tag_sent="$2"
ended=0
# The api is stopped and nothing has taken its place yet. Whatever ends this script meanwhile (its next word when nobody
# reads it any more: a run cancelled, a network cut; a command that fails where none should), the one before comes back.
api_away=no api_before=""
bring_back_api() {
  exec >/dev/null 2>&1 # nobody may be there to read
  set +e               # whatever does not go back, the api is started
  stop_api || true
  roll_back_api "$api_before"
}
trap 'ended=$?; [ "$api_away" = no ] || { ended=1; bring_back_api; }
  rm -rf "$work" "$admin_dir.new" "$site_dir.new"
  echo "$(date -u +%Y-%m-%dT%H:%MZ) $target $tag_sent $ended" >"$state/last"' EXIT
payload="$work/payload.tar"

# --- What arrives -------------------------------------------------------------------------------------------------

# Its first block is a tar header whose checksum holds: what GNU tar itself asks before it reads a tar rather than
# something compressed. The word « ustar » at its place proved nothing: a gzip can carry it in its file name.
plain_tar() { # plain_tar <file>
  python3 -I -c 'import sys, tarfile; tarfile.TarInfo.frombuf(sys.stdin.buffer.read(512), "utf-8", "surrogateescape")' \
    <"$1" 2>/dev/null
}

receive() { # stdin to $payload, refused past the cap; a plain tar only, so that the cap is what lands on disk
  local limit=$((max_mib * 1024 * 1024)) size
  head -c "$((limit + 1))" >"$payload"
  size="$(stat -c %s "$payload")"
  [ "$size" -gt 0 ] || refuse "nothing on stdin"
  [ "$size" -le "$limit" ] || refuse "more than $max_mib MiB"
  plain_tar "$payload" || refuse "not an uncompressed tar"
}

# A tar is always read from stdin, never by its name: given a file, GNU tar opens a compressed one by itself and
# writes far more than the cap; given stdin, it stops (« Archive is compressed »).
read_tar() { # read_tar <tar> <tar options and entries>
  local tar="$1"
  shift
  tar -f - "$@" <"$tar"
}

allowed_api() {
  case "$1" in
  image.tar | deploy/) return 0 ;;
  deploy/.env* | deploy/secrets | deploy/secrets/*) return 1 ;; # those of the VPS stay as they are
  deploy/*/*) return 1 ;;                                    # apps/api/deploy has no folder
  deploy/?*) [ "$2" = - ] ;;
  migrations/) return 0 ;;
  migrations/*) [ "$2" = - ] && [[ "$1" =~ ^migrations/[0-9]+_[a-z0-9_]+\.sql$ ]] ;;
  *) return 1 ;;
  esac
}
allowed_site() { [ "$2" = - ] && { [ "$1" = pages.tar ] || [ "$1" = compose.yaml ] || [ "$1" = Caddyfile ]; }; }
allowed_pages() { return 0; }

# check_entries <tar> <kind: api | site | pages> <required entry>...: regular files and folders only, each where it may be
check_entries() {
  local tar="$1" kind="$2" line mode type name
  shift 2
  # -P: the names as they are written, a leading « / » included, for the checks below to refuse them.
  read_tar "$tar" -tP >"$work/names" 2>/dev/null || refuse "not a tar"
  read_tar "$tar" --numeric-owner -tvP >"$work/listing" 2>/dev/null || refuse "not a tar"
  [ "$(wc -l <"$work/names")" = "$(wc -l <"$work/listing")" ] || refuse "unreadable entries"
  [ "$(wc -l <"$work/names")" -le "$max_entries" ] || refuse "more than $max_entries entries"
  # No entry says more bytes than the tar holds: a sparse file does, and is written at the size it says.
  awk -v held="$(stat -c %s "$tar")" '{ said += $3 } END { exit !(said <= held) }' "$work/listing" ||
    refuse "its entries say more bytes than it holds"
  # Each entry once, so that « the image.tar of this tar » names one file.
  [ -z "$(sed 's|^\./||; s|/$||' "$work/names" | sort | uniq -d)" ] || refuse "an entry is there twice"
  # One line per entry, its ten characters of type and mode, a space, then its name as the tar writes it: taken whole,
  # since a name may begin or end with a space.
  while IFS= read -r line; do
    mode="${line:0:10}" name="${line:11}"
    type="${mode:0:1}"
    # Short names only: no space, no backslash, nothing absolute. Checked first, and a name that fails is not printed:
    # the log is public, and GitHub's runner obeys « ##[command] » wherever it stands in a line.
    [ "${#name}" -le "$max_name" ] || refuse "a name is longer than $max_name characters"
    [[ "$name" =~ ^[A-Za-z0-9._@+-][A-Za-z0-9._@+/-]*$ ]] ||
      refuse "a name is absolute, or holds something else than letters, digits and . _ @ + - /"
    [[ ! "$name" =~ (^|/)\.\.(/|$) ]] || refuse "$name goes up"
    # One name for one file: « a//b » and « a/./b » are « a/b » written otherwise, past the check of entries there twice.
    [[ ! "$name" =~ //|/\./|/\.$ ]] || refuse "$name: no « // » nor « /./ » in a name"
    [ "$type" = - ] || [ "$type" = d ] || refuse "$name: only files and folders, no link nor device"
    [[ ! "$mode" =~ [sStT] ]] || refuse "$name: no setuid, setgid nor sticky bit"
    "allowed_$kind" "$name" "$type" || refuse "$name has no place in a $kind deploy"
  done < <(cut -c1-10 "$work/listing" | paste -d ' ' - "$work/names")
  for name in "$@"; do
    grep -qxF -e "$name" -e "./$name" "$work/names" || refuse "no $name"
  done
}

tags() { # every tagged image, « name:tag id », sorted
  docker image ls --no-trunc --format '{{.Repository}}:{{.Tag}} {{.ID}}' | { grep -v '<none>' || true; } | sort -u
}

named_by() { awk -v ref="$1" '$1 == ref { print $2 }' <<<"$2"; } # named_by <name:tag> <tags>: the image that tag names there

put_back() { # put_back <name:tag> <the tags before>: that tag where it was before this load, or gone. Never fatal.
  local old
  old="$(named_by "$1" "$2")"
  if [ -n "$old" ]; then docker tag "$old" "$1"; else docker image rm "$1" >/dev/null; fi
}

# What Docker and compose say may quote an image's config or what its container prints, and both are the build's: a
# secret the container can read, a line GitHub would take for a command (« ::error:: »). It stays on the VPS, in a file
# root alone reads; the public log gets which command it was and its status.
# Its first mebibyte only: a build's container decides how much it prints, and the VPS's disk is other projects' too.
# A command that says more is ended there (it writes to nobody), which is a command that failed: status 141, whatever
# the command itself then says of its end.
kept() { # kept <log> <seconds> <command>...: what the command says goes to $state/<log>; its status, 124 when cut
  local log="$state/$1" limit="$2" status=0
  shift 2
  (umask 077 && timeout -k 10 "$limit" "$@" </dev/null 2>&1 | {
    head -c "$kept_bytes" >>"$log"
    [ "$(head -c 1 | wc -c)" -eq 0 ] || exit 141
  }) || status=$?
  case "$status" in
  0) ;;
  124 | 137) echo "\`${*:1:3}\` was cut after $limit s; what it said: $log on the VPS" >&2 ;;
  141) echo "\`${*:1:3}\` said more than $kept_bytes bytes and was ended there; their start: $log on the VPS" >&2 ;;
  *) echo "\`${*:1:3}\` ended with status $status; what it said: $log on the VPS" >&2 ;;
  esac
  return "$status"
}

# docker load never reads what a build job sent. souffle-deploy-image (image.py) reads image.tar on its own terms,
# refuses an image that is not <name>:<tag> alone, that says more than our Dockerfiles do (a label Traefik or Coolify
# would obey, a volume) or whose layers weigh more than the cap once opened, and writes the archive docker load is
# given: nothing of image.tar's own names is in it, and no layer as the build packed it. Then Docker is asked what it
# loaded, and the same rule applied to its answer. See README.md, « What an image may say ».
load_image() { # load_image <name> <tag> <the tag that runs, or nothing>
  local image="$1:$2" before named ref ran
  local -a status=(0 0)
  read_tar "$payload" -xO image.tar >"$work/image.tar"
  before="$(tags)"
  python3 -I "$image_tool" archive "$1" "$2" "$work/image.tar" "$max_mib" | docker load -q >"$work/loaded" 2>"$work/load.err" ||
    status=("${PIPESTATUS[@]}")
  rm -f "$work/image.tar"
  [ "${status[0]}" != 3 ] || refuse "image.tar is not $image as our Dockerfile builds it; nothing was loaded"
  # Docker's own words may quote the image's config: one line of plain characters, on a public log.
  [ "${status[0]}" = 0 ] && [ "${status[1]}" = 0 ] ||
    refuse "docker load failed: $(tr -cd '[:alnum:] .,:/_"-' <"$work/load.err" | head -c 300)"

  # Behind the archive of ours, docker load itself: it says each name it gave. Another name than the expected one
  # cannot be, so every name this load gave goes back and the deploy stops. Only those: on this VPS Coolify builds and
  # pulls at the same time, and a tag that changed meanwhile without being named here is another project's.
  named="$(sed -n 's/^Loaded image: //p' "$work/loaded" | sort -u)"
  if [ -n "$(grep -vxF -e "$image" <<<"$named" || true)" ]; then
    while read -r ref; do
      if [[ "$ref" =~ ^[A-Za-z0-9._/:-]+$ ]] && put_back "$ref" "$before"; then
        echo "put back: $ref" >&2
      else
        echo "ERROR: a tag this load moved could not be put back: compare \`docker image ls\` on the VPS" >&2
      fi
    done <<<"$named"
    echo "ERROR: docker load named other images than $image; the deploy is refused" >&2
    exit 1
  fi

  docker image inspect --format '{{json .Config}}' "$image" >"$work/settings" 2>/dev/null ||
    refuse "$image is not there after docker load"
  if ! python3 -I "$image_tool" loaded <"$work/settings"; then
    put_back "$image" "$before" || echo "ERROR: $image could not be removed: \`docker image rm $image\` on the VPS" >&2
    refuse "$image, as Docker loaded it, says more than our Dockerfile; it is not started"
  fi

  # The image that runs is never replaced under its own tag. Taking a failed deploy back is starting that tag again:
  # it has to name what ran. The same image sent again changes nothing, and goes on.
  ran="$(named_by "$image" "$before")"
  if [ "$2" = "$3" ] && [ -n "$ran" ] && [ "$ran" != "$(named_by "$image" "$(tags)")" ]; then
    put_back "$image" "$before" || echo "ERROR: $image no longer names the image that runs: compare \`docker image ls\` on the VPS" >&2
    refuse "$image runs already, and this is another image: nothing replaces the image that runs under its own tag; send it under a new tag"
  fi
}

# --- Pages: the back office's, the site's -------------------------------------------------------------------------

# The folder Caddy serves ends with exactly the pages sent, so that nothing a build once left there outlives the next
# deploy; the pages of before wait in <folder>.before. The folder itself is never renamed nor replaced: Caddy's
# container holds it (a bind mount follows the folder, not its name) and would go on serving the one before.

extract_pages() { # extract_pages <tar> <folder> <a page it must hold>: checked, then in <folder>.new as plain files
  local tar="$1" fresh="$2.new"
  check_entries "$tar" pages "$3"
  rm -rf "$fresh"
  install -d -o root -g root -m 755 "$fresh"
  # Stopped half-way (a file where a later entry wants a folder), nothing is put in place, and $fresh goes at exit.
  # --touch: dated now, never as the tar says. Caddy tells a browser whether a file changed by its date and size alone.
  read_tar "$tar" -x -C "$fresh" --touch --no-same-owner --no-same-permissions 2>/dev/null || refuse "the pages could not be extracted"
  # Built output, read by Caddy only: plain files and folders, whatever modes the tar said.
  find "$fresh" -type d -exec chmod 0755 {} +
  find "$fresh" -type f -exec chmod 0644 {} +
}

swap_pages() { # swap_pages <folder>: the pages of <folder>.new in the folder, those it held in <folder>.before
  local folder="$1" fresh="$1.new" before="$1.before"
  install -d -o root -g root -m 755 "$folder"
  rm -rf "$before"
  install -d -o root -g root -m 755 "$before"
  # Renames on one disk: the folder is empty for an instant, and a page already open may ask for a file that left.
  find "$folder" -mindepth 1 -maxdepth 1 -exec mv -t "$before" {} +
  find "$fresh" -mindepth 1 -maxdepth 1 -exec mv -t "$folder" {} +
  rmdir "$fresh"
}

take_back_pages() { # take_back_pages <folder>: the pages just put in place go, those of <folder>.before come back
  local folder="$1" before="$1.before"
  find "$folder" -mindepth 1 -delete
  find "$before" -type f -exec touch {} + # changed again, for a browser that saw those in between
  find "$before" -mindepth 1 -maxdepth 1 -exec mv -t "$folder" {} +
}

note_tag() { # note_tag <admin | site> <tag>: the tag of the pages now in place, after that of those in <folder>.before
  printf '%s\n' "$(pages_tag "$1")" >"$state/$1.before.tag"
  printf '%s\n' "$2" >"$state/$1.tag"
}

# --- The three targets --------------------------------------------------------------------------------------------

# The api. The one that runs is stopped, then the database is dumped, before any migration: the service is away from the
# moment a deploy is accepted until the new api is healthy, the time of a dump included. When the dump or the health check
# fails, the files and the image that ran before come back (migrations only add, and the image before starts on a newer
# schema: RUNNING.md). The dump's own output stays on the VPS: it names the storage, and this output is public.
deploy_api() {
  local tag="$1" image="souffle-api:$1" previous
  check_entries "$payload" api image.tar deploy/compose.yaml migrations/
  previous="$(value "$api_dir/.env" SOUFFLE_API_TAG)"
  load_image souffle-api "$tag" "$previous"
  read_tar "$payload" -x -C "$work" --no-same-owner --no-same-permissions deploy migrations
  install -d -o root -g root -m 755 "$api_dir" "$migrations_dir"
  tar -cf "$work/before.tar" -C "$api_dir" --exclude='./.env*' --exclude=./secrets .
  tar -cf "$work/migrations.before.tar" -C "$migrations_dir" .
  cp -R "$work/deploy/." "$api_dir/"
  # The migrations of this commit and no other: a file of a deploy before would be applied too.
  find "$migrations_dir" -mindepth 1 -delete
  cp -R "$work/migrations/." "$migrations_dir/"
  cd "$api_dir"
  # Postgres's data is a folder of Souffle's own filesystem (install.sh), made here before Postgres first starts: a
  # volume of Docker's own would fill the disk other projects share. Checked at each deploy.
  if ! kept api.log "$answer_seconds" ./data-volume.sh; then
    put_files_back
    echo "ERROR: Postgres's data is not on Souffle's own filesystem; nothing was started ($state/api.log on the VPS)" >&2
    exit 1
  fi
  if [ ! -f .env ]; then
    echo "first install: $image and the files are on the VPS, go on with apps/api/deploy/COOLIFY.md"
    return 0
  fi
  echo "running until now: souffle-api:${previous:-none}" # dit avant : si la suite échoue, c'est elle qu'on remet
  api_away=yes api_before="$previous"
  if ! stop_api || ! kept backup.log "$backup_seconds" ./backup.sh; then
    roll_back_api "$previous"
    echo "ERROR: no backup, so $image was not started; back to: souffle-api:${previous:-none} ($state/backup.log on the VPS)" >&2
    exit 1
  fi
  echo "backup done ($state/backup.log on the VPS)"
  sed -i "s/^SOUFFLE_API_TAG=.*/SOUFFLE_API_TAG=$tag/" .env
  # Healthy is what compose.yaml asks, not what the image says. curl is the image's own, beside the secrets the
  # container holds: the answer is not kept, what it prints all the same is kept on the VPS as well, within kept's
  # bound, and it is cut if it does not end.
  if start_api && kept api.log "$answer_seconds" docker compose exec -T souffle-api curl -fsS -o /dev/null http://127.0.0.1:8080/health; then
    api_away=no
    echo "running $image, before it: souffle-api:${previous:-none}"
    # The same tag sent again changes nothing: the image before it is still the way back.
    [ "$tag" = "$previous" ] || forget_older_images "$tag" "$previous"
    return 0
  fi
  # L'état seulement, et sur le VPS lui aussi : il cite la commande de l'image. Les journaux de l'api y restent de
  # toute façon (`docker compose logs souffle-api`), jamais dans un log public.
  kept api.log "$answer_seconds" docker compose ps -a || true
  stop_api || true # it ran: what it left in the database goes too, and the one before is started whatever it left
  roll_back_api "$previous"
  echo "ERROR: $image failed its health check; back to: souffle-api:${previous:-none}" >&2
  exit 1
}

# Everything of compose, as .env says now: the migrations (souffle-migrate, as the role that owns the schema), then
# the api.
start_api() { kept api.log "$((start_seconds + 60))" docker compose up -d --no-build --wait --wait-timeout "$start_seconds"; }

# The api goes, which may take it stop_seconds (the text calls already sent), and with it all it held in Postgres. It is a
# build's: whatever a deploy asked of the database while it ran, it could keep from happening (a table held, its own
# role changed without end, every connection taken), so nothing is asked before. Then the database is taken back; when
# that fails, Postgres itself may be what no longer answers: restarted once, which no longer harms anybody.
stop_api() {
  kept api.log "$stop_seconds" docker compose stop souffle-api || true
  take_back_database && return
  echo "Postgres does not do what it is asked: restarted once, now that the api is stopped" >&2
  kept api.log 60 docker compose restart postgres || true
  take_back_database && return
  echo "ERROR: Postgres does not answer. The way out: apps/api/deploy/RUNNING.md, « If Postgres does not answer »" >&2
  return 1
}

# Postgres healthy, nobody left in it, its two roles and Souffle's database as they must be.
take_back_database() {
  kept api.log 150 docker compose up -d --wait --wait-timeout 120 postgres && end_sessions && open_database
}

# Every session of the two roles, whatever the database (restore.sh leaves others they may enter): a session goes on
# after its client is gone, as long as its statement runs (`SELECT pg_sleep(…)` behind a lock), so stopping the api's
# container is not enough. All are told to end at once, then given 15 s to be gone.
end_sessions() {
  local theirs="FROM pg_catalog.pg_stat_activity WHERE usename IN ('souffle', 'souffle_owner')"
  as_superuser "SELECT count(pg_catalog.pg_terminate_backend(pid)) $theirs;
    DO \$\$ BEGIN
      FOR tenth IN 1..150 LOOP
        PERFORM pg_catalog.pg_stat_clear_snapshot(); -- or the sessions seen first are seen for the whole statement
        EXIT WHEN NOT EXISTS (SELECT $theirs);
        PERFORM pg_catalog.pg_sleep(0.1);
      END LOOP;
      IF EXISTS (SELECT $theirs) THEN
        RAISE EXCEPTION 'a session of the api or of the migrations does not end';
      END IF;
    END \$\$"
}

# Both roles as they must be (their attributes, the passwords of the secret files, no setting left on them), and the
# database open to them: what the api's role (its own password) or the owner's (its database) may change to keep a dump
# or a start from happening. apps/api/deploy/postgres-init.sh, from git. Once nobody is left to change them again: the
# dump, the migrations and whichever api starts next find them so.
open_database() {
  kept backup.log "$answer_seconds" docker compose exec -T postgres /docker-entrypoint-initdb.d/souffle-roles.sh open
}

# Postgres's superuser, from the database postgres and never from Souffle's, where what the owner wrote would run with
# its rights (apps/api/deploy/RUNNING.md, « Who does what in Postgres »).
as_superuser() { # as_superuser <SQL>
  kept backup.log "$answer_seconds" docker compose exec -T postgres psql -U postgres -d postgres -X -q -v ON_ERROR_STOP=1 -c "$1"
}

put_files_back() { # the api's folder and the migrations as they were before this deploy
  # Le dossier tel qu'il était : ce que le nouveau a ajouté part aussi ; .env et secrets/ ne bougent pas.
  find "$api_dir" -mindepth 1 -maxdepth 1 ! -name '.env*' ! -name secrets -exec rm -rf {} +
  tar -xf "$work/before.tar" -C "$api_dir" --no-same-owner
  find "$migrations_dir" -mindepth 1 -delete
  tar -xf "$work/migrations.before.tar" -C "$migrations_dir" --no-same-owner
}

roll_back_api() { # roll_back_api <previous tag>: the files, the tag, and what ran, back; the api is stopped already
  put_files_back
  [ -z "$1" ] || sed -i "s/^SOUFFLE_API_TAG=.*/SOUFFLE_API_TAG=$1/" .env
  start_api || echo "ERROR: souffle-api:${1:-none} does not start either" >&2
  api_away=no
}

# The disk is shared: of the api's images, the one that runs and the one before stay (the way back), the older go.
# Ours only: souffle-api under a tag a deploy gives. One that cannot be removed stays, and nothing stops.
forget_older_images() { # forget_older_images <tag that runs> <tag before>
  local ref tag
  while read -r ref _; do
    tag="${ref#souffle-api:}"
    [ "$ref" = "souffle-api:$tag" ] && [[ "$tag" =~ $tag_re ]] || continue
    [ "$tag" != "$1" ] && [ "$tag" != "$2" ] || continue
    if docker image rm "$ref" >/dev/null 2>&1; then echo "removed an older image: $ref"; fi
  done <<<"$(tags)"
}

# The back office: its pages, served at once by the Caddy of apps/api/deploy/compose.coolify.yaml.
deploy_admin() {
  local tag="$1" previous
  extract_pages "$payload" "$admin_dir" connexion.html
  swap_pages "$admin_dir"
  previous="$(shown "$(pages_tag admin)")"
  note_tag admin "$tag"
  echo "back office $tag is in place, before it: $previous (kept in $admin_dir.before on the VPS)"
}

# A page that gives an installer (/installation/Souffle-<version>.dmg) is not put in place before that file is on the
# VPS: a button never promises a file that is not there. The installers are in their own folder, which Caddy reads
# beside the pages and no deploy writes: apps/web/deploy/ship.sh sends one from the Mac.
promised_installers() { # promised_installers <folder>: the installers its pages give, one name per line
  { grep -rhoaE '/installation/Souffle-[0-9]+\.[0-9]+\.[0-9]+\.dmg' "$1" || true; } | sed 's|.*/||' | sort -u
}

# The site: its pages as the back office's, and beside them the compose.yaml and the Caddyfile of git, which start the
# VPS's own caddy:2. No image of a build: what a build may say stops at the pages. Taken back, pages and files, when
# Caddy does not start or does not answer.
deploy_site() {
  local tag="$1" previous installer file
  check_entries "$payload" site pages.tar compose.yaml Caddyfile
  read_tar "$payload" -xO pages.tar >"$work/pages.tar"
  plain_tar "$work/pages.tar" || refuse "pages.tar is not an uncompressed tar"
  extract_pages "$work/pages.tar" "$site_dir" index.html
  install -d -o root -g root -m 755 "$web_dir" "$installer_dir"
  while read -r installer; do
    [ -z "$installer" ] || [ -f "$installer_dir/$installer" ] ||
      refuse "the pages give $installer, which is not in $installer_dir: send it from the Mac first (apps/web/deploy/ship.sh)"
  done < <(promised_installers "$site_dir.new")
  previous="$(shown "$(pages_tag site)")"
  # The files of before too: it may be them, and not the pages, that keep Caddy from starting.
  tar -cf "$work/web.before.tar" -C "$web_dir" .
  swap_pages "$site_dir"
  for file in compose.yaml Caddyfile; do read_tar "$payload" -xO "$file" >"$web_dir/$file"; done
  printf 'SOUFFLE_WEB_DOMAIN=%s\n' "$domain" >"$web_dir/.env"
  cd "$web_dir"
  # Caddy reads its Caddyfile when it starts: a new container at each deploy, as when the site was an image. Healthy
  # is the home page answered (compose.yaml).
  if start_site; then
    note_tag site "$tag"
    echo "https://$domain shows the site $tag, before it: $previous (kept in $site_dir.before on the VPS)"
    return 0
  fi
  roll_back_site
  echo "ERROR: the site $tag does not start; back to: $previous" >&2
  exit 1
}

start_site() { # a new container: Caddy reads its Caddyfile when it starts
  kept site.log 150 docker compose up -d --no-build --force-recreate --wait --wait-timeout 120
}

roll_back_site() { # the pages and the files of before, and what they started
  # Ses journaux restent sur le VPS : les erreurs de Caddy portent l'adresse et les en-têtes des visiteurs.
  kept site.log "$answer_seconds" docker compose logs --tail 50 || true
  echo "the site's last logs: $state/site.log on the VPS" >&2
  # Ce qui vient d'être démarré s'arrête, avec le compose qui l'a démarré : sans site avant, rien ne le remplacerait.
  kept site.log 60 docker compose down || true
  take_back_pages "$site_dir"
  printf '\n' >"$state/site.before.tag" # site.before est vide : ses pages sont revenues
  find "$web_dir" -mindepth 1 -maxdepth 1 -exec rm -rf {} +
  tar -xf "$work/web.before.tar" -C "$web_dir" --no-same-owner
  [ ! -f compose.yaml ] || start_site ||
    echo "ERROR: the site of before does not start either" >&2
}

receive
"deploy_$1" "$2"
