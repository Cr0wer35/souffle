#!/usr/bin/env bash
# Puts the committed apps/api/ online from this Mac, when GitHub cannot: the image is built here (the VPS is too small to
# compile it) and goes through the VPS's own souffle-deploy-apply (deploy/vps, installed once by install.sh), as a deploy
# from GitHub does: the image checked, the dump, the api stopped with its sessions ended, the roles put back, each wait
# bounded, and the image before back if the new one fails. See COOLIFY.md.
# Usage: ship.sh <ssh host>, whose user runs sudo without a password.
set -euo pipefail

host="${1:?usage: ship.sh <ssh host>}"
root="$(git -C "$(dirname "$0")" rev-parse --show-toplevel)"
if [ -n "$(git -C "$root" status --porcelain -- apps/api)" ]; then
  echo "ERROR: apps/api/ holds changes that are not committed" >&2
  exit 1
fi
# The minute too, as a deploy started by hand on GitHub: the VPS never replaces the image that runs under its own tag.
tag="$(git -C "$root" log -1 --format=%h -- apps/api)-$(date -u +%Y%m%d%H%M)"
image="souffle-api:$tag"
work="$(mktemp -d)"
trap 'rm -rf "$work"; docker image rm "$image" >/dev/null 2>&1 || true' EXIT

docker build --platform linux/amd64 --provenance=false -f "$root/apps/api/deploy/Dockerfile" -t "$image" "$root/apps/api"
docker save -o "$work/image.tar" "$image"
# Only committed files travel: no local secret, and the .env of the VPS stays as it is.
for folder in deploy migrations; do
  mkdir "$work/$folder"
  git -C "$root" archive "HEAD:apps/api/$folder" | tar -xf - -C "$work/$folder"
done
COPYFILE_DISABLE=1 tar --no-xattrs -cf "$work/api.tar" -C "$work" image.tar deploy migrations
echo "sending $image to $host"
ssh -C -o ConnectTimeout=20 -o ServerAliveInterval=30 "$host" sudo -n /usr/local/sbin/souffle-deploy-apply api "$tag" <"$work/api.tar"
