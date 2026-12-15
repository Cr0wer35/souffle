#!/bin/bash
# Puts one deploy in place, as root, called by sudo from souffle-deploy-gate and from nothing else. Installed root-owned as
# /usr/local/sbin/souffle-deploy-apply by install.sh; CI never changes it. It checks its arguments again (sudo lets any
# through), reads one tar on stdin into a fresh folder, then does what the remote half of the Mac's ship scripts does.
# Nothing it prints may hold a secret or someone's data: the GitHub log that shows it is public. See README.md.
#   version             what runs now, one line per target
#   api <tag>           tar: image.tar (souffle-api:<tag>) and deploy/ (the files of server/deploy; never .env nor secrets)
#   admin <tag>         tar: the built pages of apps/admin
#   site <tag> <domain> tar: image.tar (souffle-web:<tag>) and compose.yaml
# image.tar and the pages come from jobs that run code from npm and crates.io: they are read as hostile. The rest of a
# tar (compose files, scripts) is taken from git by the deploy job.
set -euo pipefail
export LC_ALL=C PATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin
umask 022

readonly config=/etc/souffle-deploy.conf
readonly state=/var/lib/souffle-deploy
readonly api_dir=/opt/souffle/deploy admin_dir=/opt/souffle/admin web_dir=/opt/souffle/web
readonly admin_fresh="$admin_dir.new" # where the pages are extracted, before they take the place of those served
readonly image_tool=/usr/local/sbin/souffle-deploy-image
# A deploy holds a few hundred files with short names: more, or longer, is not one.
readonly max_entries=4096 max_name=200
readonly tag_re='^[0-9a-f]{7,12}(-[0-9]{12})?$'

refuse() {
  echo "refused: $1" >&2
  exit 64
}
value() { # value <file> <name>: the last NAME= of a file, empty without it or without the file
  { sed -n "s/^$2=//p" "$1" 2>/dev/null || true; } | tail -n 1
}
shown() { # what runs, printed only if it looks like a tag
  if [ -z "$1" ]; then echo none; elif [[ "$1" =~ ^[A-Za-z0-9._-]{1,40}$ ]]; then echo "$1"; else echo unreadable; fi
}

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
    "$(shown "$(cat "$state/admin.tag" 2>/dev/null || true)")" "$(shown "$(value "$web_dir/.env" SOUFFLE_WEB_TAG)")"
  exit 0
fi

# One deploy at a time, whoever started it.
exec 9>/run/souffle-deploy.lock
flock -w 900 9 || refuse "another deploy is still running"
install -d -o root -g root -m 755 "$state"
work="$(mktemp -d /var/tmp/souffle-deploy.XXXXXXXX)"
trap 'rm -rf "$work" "$admin_fresh"' EXIT
payload="$work/payload.tar"

# --- What arrives -------------------------------------------------------------------------------------------------

receive() { # stdin to $payload, refused past the cap; a plain tar only, so that the cap is what lands on disk
  local limit=$((max_mib * 1024 * 1024)) size
  head -c "$((limit + 1))" >"$payload"
  size="$(stat -c %s "$payload")"
  [ "$size" -gt 0 ] || refuse "nothing on stdin"
  [ "$size" -le "$limit" ] || refuse "more than $max_mib MiB"
  # Its first block is a tar header whose checksum holds: what GNU tar itself asks before it reads a tar rather than
  # something compressed. The word « ustar » at its place proved nothing: a gzip can carry it in its file name.
  python3 -I -c 'import sys, tarfile; tarfile.TarInfo.frombuf(sys.stdin.buffer.read(512), "utf-8", "surrogateescape")' \
    <"$payload" 2>/dev/null || refuse "not an uncompressed tar"
}

# The payload is always read from stdin, never by its name: given a file, GNU tar opens a compressed one by itself and
# writes far more than the cap; given stdin, it stops (« Archive is compressed »).
read_payload() { tar -f - "$@" <"$payload"; } # read_payload <tar options and entries>

allowed_api() {
  case "$1" in
  image.tar | deploy/) return 0 ;;
  deploy/.env* | deploy/secrets | deploy/secrets/*) return 1 ;; # those of the VPS stay as they are
  deploy/*/*) return 1 ;;                                    # server/deploy has no folder
  deploy/?*) [ "$2" = - ] ;;
  *) return 1 ;;
  esac
}
allowed_site() { [ "$2" = - ] && { [ "$1" = image.tar ] || [ "$1" = compose.yaml ]; }; }
allowed_admin() { return 0; }

check_entries() { # check_entries <target> <required entry>...: regular files and folders only, each where it may be
  local target="$1" line mode type name
  shift
  # -P: the names as they are written, a leading « / » included, for the checks below to refuse them.
  read_payload -tP >"$work/names" 2>/dev/null || refuse "not a tar"
  read_payload --numeric-owner -tvP >"$work/listing" 2>/dev/null || refuse "not a tar"
  [ "$(wc -l <"$work/names")" = "$(wc -l <"$work/listing")" ] || refuse "unreadable entries"
  [ "$(wc -l <"$work/names")" -le "$max_entries" ] || refuse "more than $max_entries entries"
  # No entry says more bytes than the tar holds: a sparse file does, and is written at the size it says.
  awk -v held="$(stat -c %s "$payload")" '{ said += $3 } END { exit !(said <= held) }' "$work/listing" ||
    refuse "its entries say more bytes than it holds"
  # Each entry once, so that « the image.tar of this tar » names one file.
  [ -z "$(sed 's|^\./||; s|/$||' "$work/names" | sort | uniq -d)" ] || refuse "an entry is there twice"
  # One line per entry, its ten characters of type and mode, a space, then its name as the tar writes it: taken whole,
  # since a name may begin or end with a space.
  while IFS= read -r line; do
    mode="${line:0:10}" name="${line:11}"
    type="${mode:0:1}"
    [ "${#name}" -le "$max_name" ] || refuse "a name is longer than $max_name characters"
    [ "$type" = - ] || [ "$type" = d ] || refuse "$name: only files and folders, no link nor device"
    [[ ! "$mode" =~ [sStT] ]] || refuse "$name: no setuid, setgid nor sticky bit"
    # Short names only: no space, no backslash, nothing absolute, never « .. ».
    [[ "$name" =~ ^[A-Za-z0-9._@+-][A-Za-z0-9._@+/-]*$ ]] || refuse "unexpected name: $name"
    [[ ! "$name" =~ (^|/)\.\.(/|$) ]] || refuse "$name goes up"
    "allowed_$target" "$name" "$type" || refuse "$name has no place in a $target deploy"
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
kept() { # kept <log> <command>...: what the command says goes to $state/<log>; its status
  local log="$state/$1" status=0
  shift
  (umask 077 && "$@" </dev/null >>"$log" 2>&1) || status=$?
  [ "$status" = 0 ] || echo "\`${*:1:3}\` ended with status $status; what it said: $log on the VPS" >&2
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
  read_payload -xO image.tar >"$work/image.tar"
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

# --- The three targets --------------------------------------------------------------------------------------------

# The api: as server/deploy/ship.sh. The database is dumped before any migration; when the dump or the health check
# fails, the files and the image that ran before come back (migrations only add, and the image before starts on a newer
# schema: RUNNING.md). The dump's own output stays on the VPS: it names the storage, and this output is public.
deploy_api() {
  local tag="$1" image="souffle-api:$1" previous
  check_entries api image.tar deploy/compose.yaml
  previous="$(value "$api_dir/.env" SOUFFLE_API_TAG)"
  load_image souffle-api "$tag" "$previous"
  read_payload -x -C "$work" --no-same-owner --no-same-permissions deploy
  install -d -o root -g root -m 755 "$api_dir"
  tar -cf "$work/before.tar" -C "$api_dir" --exclude='./.env*' --exclude=./secrets .
  cp -R "$work/deploy/." "$api_dir/"
  cd "$api_dir"
  if [ ! -f .env ]; then
    echo "first install: $image and the files are on the VPS, go on with server/deploy/COOLIFY.md"
    return 0
  fi
  echo "running until now: souffle-api:${previous:-none}" # dit avant : si la suite échoue, c'est elle qu'on remet
  install -m 600 /dev/null "$state/api.log"
  if ! kept api.log docker compose up -d --wait postgres || ! (umask 077 && ./backup.sh </dev/null >"$state/backup.log" 2>&1); then
    roll_back_api "$previous"
    echo "ERROR: no backup, so $image was not started; back to: souffle-api:${previous:-none} ($state/backup.log on the VPS)" >&2
    exit 1
  fi
  echo "backup done ($state/backup.log on the VPS)"
  sed -i "s/^SOUFFLE_API_TAG=.*/SOUFFLE_API_TAG=$tag/" .env
  # curl is the image's own, beside the secrets the container holds: what it prints is kept on the VPS as well.
  if kept api.log docker compose up -d --no-build --wait &&
    kept api.log docker compose exec -T api curl -fsS http://127.0.0.1:8080/health; then
    echo "running $image, before it: souffle-api:${previous:-none}"
    return 0
  fi
  roll_back_api "$previous"
  echo "ERROR: $image failed its health check; back to: souffle-api:${previous:-none}" >&2
  exit 1
}

roll_back_api() { # roll_back_api <previous tag>: the files, the tag, and what ran, back
  # L'état seulement, et sur le VPS lui aussi : il cite la commande de l'image. Les journaux de l'api y restent de
  # toute façon (`docker compose logs api`), jamais dans un log public.
  kept api.log docker compose ps -a || true
  # Le dossier tel qu'il était : ce que le nouveau a ajouté part aussi ; .env et secrets/ ne bougent pas.
  find "$api_dir" -mindepth 1 -maxdepth 1 ! -name '.env*' ! -name secrets -exec rm -rf {} +
  tar -xf "$work/before.tar" -C "$api_dir" --no-same-owner
  [ -z "$1" ] || sed -i "s/^SOUFFLE_API_TAG=.*/SOUFFLE_API_TAG=$1/" .env
  kept api.log docker compose up -d --no-build --wait || echo "ERROR: souffle-api:${1:-none} does not start either" >&2
}

# The back office: the folder Caddy serves holds exactly the pages sent, so that nothing a build once left there outlives
# the next deploy; the pages of before wait in admin.before. The folder itself is never renamed nor replaced: Caddy's
# container holds it (a bind mount follows the folder, not its name) and would go on serving the one before.
deploy_admin() {
  local tag="$1" previous fresh="$admin_fresh" before="$admin_dir.before"
  check_entries admin connexion.html
  install -d -o root -g root -m 755 "$admin_dir"
  rm -rf "$fresh"
  install -d -o root -g root -m 755 "$fresh"
  # Stopped half-way (a file where a later entry wants a folder), nothing is put in place, and $fresh goes at exit.
  read_payload -x -C "$fresh" --no-same-owner --no-same-permissions 2>/dev/null || refuse "the pages could not be extracted"
  # Built output, read by Caddy only: plain files and folders, whatever modes the tar said.
  find "$fresh" -type d -exec chmod 0755 {} +
  find "$fresh" -type f -exec chmod 0644 {} +
  rm -rf "$before"
  install -d -o root -g root -m 755 "$before"
  # Renames on one disk: the folder is empty for an instant, and a page already open may ask for a file that left.
  find "$admin_dir" -mindepth 1 -maxdepth 1 -exec mv -t "$before" {} +
  find "$fresh" -mindepth 1 -maxdepth 1 -exec mv -t "$admin_dir" {} +
  rmdir "$fresh"
  previous="$(cat "$state/admin.tag" 2>/dev/null || true)"
  printf '%s\n' "$previous" >"$state/admin.before.tag"
  printf '%s\n' "$tag" >"$state/admin.tag"
  echo "back office $tag is in place, before it: $(shown "$previous") (kept in $before on the VPS)"
}

# The site: as apps/web/deploy/ship.sh, taken back to what ran before when it does not start.
deploy_site() {
  local tag="$1" runs previous before=""
  check_entries site image.tar compose.yaml
  runs="$(value "$web_dir/.env" SOUFFLE_WEB_TAG)"
  previous="$(shown "$runs")"
  load_image souffle-web "$tag" "$runs"
  install -d -o root -g root -m 755 "$web_dir"
  cd "$web_dir"
  read_payload -xO compose.yaml >compose.yaml.new
  [ ! -f .env ] || before="$(cat .env)"
  # Le compose d'avant aussi : c'est peut-être lui, et non l'image, qui fait échouer le démarrage.
  [ ! -f compose.yaml ] || cp -p compose.yaml compose.yaml.before
  mv compose.yaml.new compose.yaml
  printf 'SOUFFLE_WEB_DOMAIN=%s\nSOUFFLE_WEB_TAG=%s\n' "$domain" "$tag" >.env
  install -m 600 /dev/null "$state/site.log"
  if ! kept site.log docker compose up -d --no-build --wait; then
    # Ses journaux restent sur le VPS : les erreurs de Caddy portent l'adresse et les en-têtes des visiteurs.
    kept site.log docker compose logs --tail 50 || true
    echo "the site's last logs: $state/site.log on the VPS" >&2
    if [ -n "$before" ]; then
      printf '%s\n' "$before" >.env
      mv compose.yaml.before compose.yaml
      kept site.log docker compose up -d --no-build --wait || echo "ERROR: souffle-web:$previous does not start either" >&2
    fi
    echo "ERROR: souffle-web:$tag does not start; back to: $previous" >&2
    exit 1
  fi
  echo "https://$domain shows souffle-web:$tag, before it: $previous"
}

receive
"deploy_$1" "$2"
