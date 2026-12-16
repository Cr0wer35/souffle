#!/usr/bin/env bash
# Postgres's data volume, as a folder of Souffle's own filesystem when this machine has one: /var/lib/souffle, which
# deploy/vps/install.sh makes with a fixed size, so that Souffle's data can never fill the disk other projects share.
# Run before Postgres first starts on a volume: by a deploy (apply.sh), by ship.sh, and by rebuild.sh for the volume it
# starts. Where there is no such filesystem (a Mac) it does nothing, and compose makes a plain volume.
# Usage: data-volume.sh [volume: the one .env names (SOUFFLE_POSTGRES_VOLUME), postgres-data by default]
set -euo pipefail
cd "$(dirname "$0")" # compose y lit .env, donc COMPOSE_FILE

store=/var/lib/souffle
[ -d "$store" ] || exit 0
mountpoint -q "$store" || {
  echo "ERROR: $store is not mounted: Postgres's data would go to the disk other projects share (mount $store)" >&2
  exit 1
}

settings="$(docker compose config --environment)"
setting() { sed -n "s/^$1=//p" <<<"$settings"; }
project="$(setting COMPOSE_PROJECT_NAME)"
volume="${1:-$(setting SOUFFLE_POSTGRES_VOLUME)}"
volume="${volume:-postgres-data}"
name="${project}_$volume" folder="$store/postgres/$volume"

if docker volume inspect "$name" >/dev/null 2>&1; then
  [ "$(docker volume inspect -f '{{with .Options}}{{index . "device"}}{{end}}' "$name")" = "$folder" ] || {
    echo "ERROR: the volume $name is not the folder $folder: Postgres's data is outside Souffle's own filesystem" >&2
    exit 1
  }
  exit 0
fi
# Postgres runs as its own user (999 in postgres:17, compose.yaml) and asks for a folder that is its own alone.
install -d -o 999 -g 999 -m 700 "$folder"
# The labels compose gives the volumes it makes: this one is the project's, and compose takes it as such.
docker volume create --driver local --opt type=none --opt o=bind --opt "device=$folder" \
  --label "com.docker.compose.project=$project" --label com.docker.compose.volume=postgres-data "$name" >/dev/null
echo "Postgres's data: the volume $name, in $folder"
