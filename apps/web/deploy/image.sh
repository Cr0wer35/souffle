#!/usr/bin/env bash
# Checks and builds the site, then its image. Usage: image.sh <image:tag> <Souffle-x.y.z.dmg | none>
# `none`: the download page says that the app is coming.
set -euo pipefail

image="${1:?usage: image.sh <image:tag> <Souffle-x.y.z.dmg | none>}"
installer="${2:?usage: image.sh <image:tag> <Souffle-x.y.z.dmg | none>}"
deploy="$(cd "$(dirname "$0")" && pwd)"

unset SOUFFLE_INSTALLER_VERSION
if [ "$installer" != none ]; then
  [ -f "$installer" ] || { echo "ERROR: no file $installer" >&2; exit 1; }
  name="$(basename "$installer" .dmg)"
  [[ "$name" =~ ^Souffle-([0-9]+\.[0-9]+\.[0-9]+)$ ]] || { echo "ERROR: expected Souffle-<version>.dmg, got $installer" >&2; exit 1; }
  export SOUFFLE_INSTALLER_VERSION="${BASH_REMATCH[1]}"
fi

context="$(mktemp -d)"
trap 'rm -rf "$context"' EXIT
(cd "$deploy/.." && bun --bun run test) # bun, never node, here and on GitHub
cp -R "$deploy/../dist" "$context/site"
hidden="$(find "$context/site" -name '.?*')"
[ -z "$hidden" ] || { echo "ERROR: hidden files would be published: $hidden" >&2; exit 1; }
if [ "$installer" != none ]; then
  mkdir "$context/site/installation"
  cp "$installer" "$context/site/installation/"
fi
cp "$deploy/Caddyfile" "$context/"
chmod -R a+rX "$context"
docker build --pull --platform linux/amd64 -f "$deploy/Dockerfile" -t "$image" "$context"
