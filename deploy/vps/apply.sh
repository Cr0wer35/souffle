#!/bin/bash
# Puts one deploy in place, as root, called by sudo from souffle-deploy-gate and from nothing else. Installed root-owned as
# /usr/local/sbin/souffle-deploy-apply by install.sh; CI never changes it. It checks its arguments again (sudo lets any
# through), reads one tar on stdin into a fresh folder, then does what the remote half of the Mac's ship scripts does.
# Nothing it prints may hold a secret or someone's data: the GitHub log that shows it is public. See README.md.
#   version             what runs now, one line per target
#   api <tag>           tar: image.tar (souffle-api:<tag>) and deploy/ (the files of server/deploy; never .env nor secrets)
#   admin <tag>         tar: the built pages of apps/admin
#   site <tag> <domain> tar: image.tar (souffle-web:<tag>) and compose.yaml
set -euo pipefail
export LC_ALL=C PATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin
umask 022

readonly config=/etc/souffle-deploy.conf
readonly state=/var/lib/souffle-deploy
readonly api_dir=/opt/souffle/deploy admin_dir=/opt/souffle/admin web_dir=/opt/souffle/web
readonly tag_re='^[0-9a-f]{7,12}(-[0-9]{12})?$'

refuse() {
  echo "refused: $1" >&2
  exit 64
}
value() { # value <file> <name>: the last NAME= of a file, empty without it
  sed -n "s/^$2=//p" "$1" 2>/dev/null | tail -n 1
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
trap 'rm -rf "$work"' EXIT
payload="$work/payload.tar"

# --- What arrives -------------------------------------------------------------------------------------------------

receive() { # stdin to $payload, refused past the cap; a plain tar only, so that the cap is what lands on disk
  local limit=$((max_mib * 1024 * 1024)) size
  head -c "$((limit + 1))" >"$payload"
  size="$(stat -c %s "$payload")"
  [ "$size" -gt 0 ] || refuse "nothing on stdin"
  [ "$size" -le "$limit" ] || refuse "more than $max_mib MiB"
  [ "$(head -c 262 "$payload" | tail -c 5)" = ustar ] || refuse "not an uncompressed tar"
}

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
  local target="$1" mode type name
  shift
  # -P: the names as they are written, a leading « / » included, for the checks below to refuse them.
  tar -tPf "$payload" >"$work/names" 2>/dev/null || refuse "not a tar"
  tar -tvPf "$payload" 2>/dev/null | cut -c1-10 >"$work/modes"
  [ "$(wc -l <"$work/names")" = "$(wc -l <"$work/modes")" ] || refuse "unreadable entries"
  while read -r mode name; do
    type="${mode:0:1}"
    [ "$type" = - ] || [ "$type" = d ] || refuse "$name: only files and folders, no link nor device"
    [[ ! "$mode" =~ [sStT] ]] || refuse "$name: no setuid, setgid nor sticky bit"
    # Short names only: no space, no backslash, nothing absolute, never « .. ».
    [[ "$name" =~ ^[A-Za-z0-9._@+-][A-Za-z0-9._@+/-]*$ ]] || refuse "unexpected name: $name"
    [[ ! "$name" =~ (^|/)\.\.(/|$) ]] || refuse "$name goes up"
    "allowed_$target" "$name" "$type" || refuse "$name has no place in a $target deploy"
  done < <(paste -d ' ' "$work/modes" "$work/names")
  for name in "$@"; do
    grep -qxF -e "$name" -e "./$name" "$work/names" || refuse "no $name"
  done
}

# Reads the names an image.tar gives itself (manifest.json, index.json, repositories) before docker load does, every
# member name normalised as Docker reads it: one name, the expected one, or it is refused. load_image then puts back any
# other tag that docker load would still have moved.
readonly names_check='
import json, posixpath, sys, tarfile
name, tag = sys.argv[1], sys.argv[2]
want = name + ":" + tag
found, seen = {}, set()
with tarfile.open(fileobj=sys.stdin.buffer, mode="r|") as image:
    for member in image:
        if member.name.startswith("/") or ".." in member.name.split("/"):
            sys.exit(member.name + ": absolute or goes up")
        short = posixpath.normpath(member.name)
        if short in seen:
            sys.exit(member.name + ": there twice")
        seen.add(short)
        if short in ("manifest.json", "index.json", "repositories"):
            if not member.isreg():
                sys.exit(member.name + " is not a file")
            found[short] = json.load(image.extractfile(member))
tags = [t for entry in found.get("manifest.json", []) for t in (entry.get("RepoTags") or [])]
if tags != [want]:
    sys.exit("the image is named %s, not %s" % (tags, want))
for entry in found.get("index.json", {}).get("manifests", []):
    notes = entry.get("annotations") or {}
    if notes.get("io.containerd.image.name", want) not in (want, "docker.io/library/" + want):
        sys.exit("the image index names another image")
    if notes.get("org.opencontainers.image.ref.name", tag) != tag:
        sys.exit("the image index names another tag")
legacy = found.get("repositories")
if legacy is not None and (list(legacy) != [name] or list(legacy[name]) != [tag]):
    sys.exit("the image names other repositories")
'

tags() { # every tagged image, « name:tag id », sorted
  docker image ls --no-trunc --format '{{.Repository}}:{{.Tag}} {{.ID}}' | grep -v '<none>' | LC_ALL=C sort -u
}

load_image() { # load_image <name> <tag>: docker load of image.tar, which must hold that image and move no other tag
  local image="$1:$2" before changed ref old
  tar -xOf "$payload" image.tar | python3 -I -c "$names_check" "$1" "$2" || refuse "image.tar does not hold $image alone"
  before="$(tags)"
  tar -xOf "$payload" image.tar | docker load || refuse "docker load failed"
  changed="$(comm -13 <(printf '%s\n' "$before") <(tags) | awk -v image="$image" '$1 != image')"
  if [ -n "$changed" ]; then
    while read -r ref _; do
      old="$(awk -v ref="$ref" '$1 == ref { print $2 }' <<<"$before")"
      if [ -n "$old" ]; then docker tag "$old" "$ref"; else docker image rm "$ref" >/dev/null; fi
      echo "put back: $ref" >&2
    done <<<"$changed"
    echo "ERROR: docker load moved other tags than $image; they are put back" >&2
    exit 1
  fi
  docker image inspect "$image" >/dev/null 2>&1 || refuse "$image is not there after docker load"
}

# --- The three targets --------------------------------------------------------------------------------------------

# The api: as server/deploy/ship.sh. The database is dumped before any migration; when the dump or the health check
# fails, the files and the image that ran before come back (migrations only add, and the image before starts on a newer
# schema: RUNNING.md). The dump's own output stays on the VPS: it names the storage, and this output is public.
deploy_api() {
  local tag="$1" image="souffle-api:$1" previous
  check_entries api image.tar deploy/compose.yaml
  load_image souffle-api "$tag"
  tar -xf "$payload" -C "$work" --no-same-owner --no-same-permissions deploy
  install -d -o root -g root -m 755 "$api_dir"
  tar -cf "$work/before.tar" -C "$api_dir" --exclude='./.env*' --exclude=./secrets .
  cp -R "$work/deploy/." "$api_dir/"
  cd "$api_dir"
  if [ ! -f .env ]; then
    echo "first install: $image and the files are on the VPS, go on with server/deploy/COOLIFY.md"
    return 0
  fi
  previous="$(value .env SOUFFLE_API_TAG)"
  echo "running until now: souffle-api:${previous:-none}" # dit avant : si la suite échoue, c'est elle qu'on remet
  if ! docker compose up -d --wait postgres </dev/null >&2 || ! (umask 077 && ./backup.sh </dev/null >"$state/backup.log" 2>&1); then
    roll_back_api "$previous"
    echo "ERROR: no backup, so $image was not started; back to: souffle-api:${previous:-none} ($state/backup.log on the VPS)" >&2
    exit 1
  fi
  echo "backup done ($state/backup.log on the VPS)"
  sed -i "s/^SOUFFLE_API_TAG=.*/SOUFFLE_API_TAG=$tag/" .env
  if docker compose up -d --no-build --wait </dev/null &&
    docker compose exec -T api curl -fsS http://127.0.0.1:8080/health </dev/null >/dev/null; then
    echo "running $image, before it: souffle-api:${previous:-none}"
    return 0
  fi
  roll_back_api "$previous"
  echo "ERROR: $image failed its health check; back to: souffle-api:${previous:-none}" >&2
  exit 1
}

roll_back_api() { # roll_back_api <previous tag>: the files, the tag, and what ran, back
  # L'état seulement : les journaux de l'api restent sur le VPS (`docker compose logs api`), jamais dans un log public.
  docker compose ps -a </dev/null >&2 || true
  # Le dossier tel qu'il était : ce que le nouveau a ajouté part aussi ; .env et secrets/ ne bougent pas.
  find "$api_dir" -mindepth 1 -maxdepth 1 ! -name '.env*' ! -name secrets -exec rm -rf {} +
  tar -xf "$work/before.tar" -C "$api_dir" --no-same-owner
  [ -z "$1" ] || sed -i "s/^SOUFFLE_API_TAG=.*/SOUFFLE_API_TAG=$1/" .env
  docker compose up -d --no-build --wait </dev/null || echo "ERROR: souffle-api:${1:-none} does not start either" >&2
}

# The back office: its files beside those of before, which a page already open still asks for (as ship-admin.sh).
deploy_admin() {
  local tag="$1" previous
  check_entries admin connexion.html
  install -d -o root -g root -m 755 "$admin_dir"
  tar -xf "$payload" -C "$admin_dir" --no-same-owner --no-same-permissions --no-overwrite-dir
  # Built output, read by Caddy only: plain files and folders, whatever modes the tar said.
  find "$admin_dir" -type d -exec chmod 0755 {} +
  find "$admin_dir" -type f -exec chmod 0644 {} +
  previous="$(cat "$state/admin.tag" 2>/dev/null || true)"
  printf '%s\n' "$tag" >"$state/admin.tag"
  echo "back office $tag is in place, before it: $(shown "$previous")"
}

# The site: as apps/web/deploy/ship.sh, taken back to what ran before when it does not start.
deploy_site() {
  local tag="$1" previous=none before=""
  check_entries site image.tar compose.yaml
  load_image souffle-web "$tag"
  install -d -o root -g root -m 755 "$web_dir"
  cd "$web_dir"
  tar -xOf "$payload" compose.yaml >compose.yaml.new
  [ ! -f .env ] || previous="$(shown "$(value .env SOUFFLE_WEB_TAG)")"
  [ ! -f .env ] || before="$(cat .env)"
  # Le compose d'avant aussi : c'est peut-être lui, et non l'image, qui fait échouer le démarrage.
  [ ! -f compose.yaml ] || cp -p compose.yaml compose.yaml.before
  mv compose.yaml.new compose.yaml
  printf 'SOUFFLE_WEB_DOMAIN=%s\nSOUFFLE_WEB_TAG=%s\n' "$domain" "$tag" >.env
  if ! docker compose up -d --no-build --wait </dev/null; then
    # Ses journaux restent sur le VPS : les erreurs de Caddy portent l'adresse et les en-têtes des visiteurs.
    (umask 077 && docker compose logs --tail 50 </dev/null >"$state/site.log" 2>&1) || true
    echo "the site's last logs: $state/site.log on the VPS" >&2
    if [ -n "$before" ]; then
      printf '%s\n' "$before" >.env
      mv compose.yaml.before compose.yaml
      docker compose up -d --no-build --wait </dev/null || echo "ERROR: souffle-web:$previous does not start either" >&2
    fi
    echo "ERROR: souffle-web:$tag does not start; back to: $previous" >&2
    exit 1
  fi
  echo "https://$domain shows souffle-web:$tag, before it: $previous"
}

receive
"deploy_$1" "$2"
