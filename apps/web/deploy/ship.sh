#!/usr/bin/env bash
# Builds the site on this Mac and puts it online on the VPS. See README.md.
# Usage: ship.sh <ssh host> <Souffle-x.y.z.dmg | none>; the ssh user runs sudo without a password.
set -euo pipefail

usage="usage: ship.sh <ssh host> <Souffle-x.y.z.dmg | none>"
host="${1:?$usage}"
installer="${2:?$usage}"
remote=/opt/souffle/web
deploy="$(cd "$(dirname "$0")" && pwd)"
root="$(git -C "$deploy" rev-parse --show-toplevel)"
if [ -n "$(git -C "$root" status --porcelain -- apps/web packages/design)" ]; then
  echo "ERROR: apps/web or packages/design holds changes that are not committed" >&2
  exit 1
fi
domain="$(sed -n 's|^ *site: "https://\(.*\)",$|\1|p' "$deploy/../astro.config.mjs")"
[ -n "$domain" ] || { echo "ERROR: no site address in astro.config.mjs" >&2; exit 1; }
# L'heure aussi : le même texte peut repartir avec un autre installeur, sans prendre la place de l'image d'avant.
tag="$(git -C "$root" log -1 --format=%h -- apps/web packages/design)-$(date +%Y%m%d%H%M)"

(cd "$deploy/.." && bun install --frozen-lockfile --silent)
"$deploy/image.sh" "souffle-web:$tag" "$installer"
echo "sending souffle-web:$tag to $host"
docker save "souffle-web:$tag" | gzip | ssh "$host" 'gunzip | sudo -n docker load'
ssh "$host" "sudo -n sh -c 'mkdir -p $remote && cat > $remote/compose.yaml.new'" <"$deploy/compose.yaml"

ssh "$host" sudo -n bash -s -- "$remote" "$tag" "$domain" <<'REMOTE'
set -euo pipefail
cd "$1"
previous=none
[ ! -f .env ] || previous="$(sed -n 's/^SOUFFLE_WEB_TAG=//p' .env)"
before=""
[ ! -f .env ] || before="$(cat .env)"
# Le compose d'avant aussi : c'est peut-être lui, et non l'image, qui fait échouer le démarrage.
[ ! -f compose.yaml ] || cp -p compose.yaml compose.yaml.before
mv compose.yaml.new compose.yaml
printf 'SOUFFLE_WEB_DOMAIN=%s\nSOUFFLE_WEB_TAG=%s\n' "$3" "$2" >.env
if ! docker compose up -d --no-build --wait </dev/null; then
  docker compose logs --tail 20 >&2 </dev/null || true
  if [ -n "$before" ]; then
    printf '%s\n' "$before" >.env
    mv compose.yaml.before compose.yaml
    docker compose up -d --no-build --wait </dev/null
  fi
  echo "ERROR: souffle-web:$2 does not start; back to: $previous" >&2
  exit 1
fi
echo "https://$3 shows souffle-web:$2, before it: $previous"
REMOTE
