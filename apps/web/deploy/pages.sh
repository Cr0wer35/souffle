#!/usr/bin/env bash
# Checks and builds the site, then writes its pages as one tar: what a deploy sends to the VPS, from GitHub
# (.github/workflows/deploy.yml) or from this Mac (ship.sh). Usage: pages.sh <tar to write> <installer version | none>
# With a version (0.1.0), the download page gives /installation/Souffle-0.1.0.dmg; with `none`, it says that the app is
# coming. The installer itself is never in the tar: ship.sh puts it on the VPS, in a folder of its own.
set -euo pipefail

usage="usage: pages.sh <tar to write> <installer version x.y.z | none>"
out="${1:?$usage}"
version="${2:?$usage}"
site="$(cd "$(dirname "$0")/.." && pwd)"

unset SOUFFLE_INSTALLER_VERSION
if [ "$version" != none ]; then
  [[ "$version" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] || { echo "ERROR: expected a version like 0.1.0 or none, got $version" >&2; exit 1; }
  export SOUFFLE_INSTALLER_VERSION="$version"
fi

rm -rf "$site/dist"                    # exactly what this build writes, nothing an earlier one left
(cd "$site" && bun --bun run test) # bun, never node, here and on GitHub
hidden="$(find "$site/dist" -name '.?*')"
[ -z "$hidden" ] || { echo "ERROR: hidden files would be published: $hidden" >&2; exit 1; }
# A plain tar of the pages alone: nothing a Mac's tar would add of its own (« ._ » files, extended attributes).
COPYFILE_DISABLE=1 tar --no-xattrs -cf "$out" -C "$site/dist" .
