#!/usr/bin/env bash
# Sends the committed server/ from this Mac to a VPS too small to compile it, then starts it there. See COOLIFY.md.
# Usage: ship.sh <ssh host>, whose user runs sudo without a password.
set -euo pipefail

host="${1:?usage: ship.sh <ssh host>}"
remote=/opt/souffle/deploy migrations=/opt/souffle/migrations
root="$(git -C "$(dirname "$0")" rev-parse --show-toplevel)"
if [ -n "$(git -C "$root" status --porcelain -- server)" ]; then
  echo "ERROR: server/ holds changes that are not committed" >&2
  exit 1
fi
tag="$(git -C "$root" log -1 --format=%h -- server)"
image="souffle-api:$tag"

docker build --platform linux/amd64 -f "$root/server/deploy/Dockerfile" -t "$image" "$root/server"
echo "sending $image to $host"
docker save "$image" | gzip | ssh "$host" 'gunzip | sudo -n docker load'
# Only committed files travel: no local secret, and the .env of the VPS stays as it is.
git -C "$root" archive "HEAD:server/deploy" |
  ssh "$host" "sudo -n sh -c 'mkdir -p $remote && tar -xf - --no-same-owner -C $remote'"
# The migrations souffle-migrate applies, beside deploy/ as in the repository: those of this commit and no other.
git -C "$root" archive "HEAD:server/migrations" |
  ssh "$host" "sudo -n sh -c 'mkdir -p $migrations && find $migrations -mindepth 1 -delete && tar -xf - --no-same-owner -C $migrations'"

ssh "$host" sudo -n bash -s -- "$remote" "$tag" <<'REMOTE'
set -euo pipefail
cd "$1"
./data-volume.sh # Postgres's data on Souffle's own filesystem, before Postgres first starts
if [ ! -f .env ]; then
  echo "first install: souffle-api:$2 and the files are on the VPS, go on with COOLIFY.md"
  exit 0
fi
# Une migration ne se défait pas : la base est copiée avant, quitte à la démarrer.
docker compose up -d --wait postgres </dev/null
./backup.sh </dev/null
previous="$(sed -n 's/^SOUFFLE_API_TAG=//p' .env)"
echo "running until now: souffle-api:${previous:-none}" # dit avant : si la suite échoue, c'est elle qu'on remet
sed -i "s/^SOUFFLE_API_TAG=.*/SOUFFLE_API_TAG=$2/" .env
docker compose up -d --no-build --wait </dev/null
docker compose exec -T souffle-api curl -fsS http://127.0.0.1:8080/health </dev/null >/dev/null # avec la base
echo "running souffle-api:$2, before it: ${previous:-none}"
REMOTE
