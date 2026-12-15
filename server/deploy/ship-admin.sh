#!/usr/bin/env bash
# Builds the back office on this Mac and sends its files to the VPS, where the `souffle-admin` container serves them at once.
# Usage: ship-admin.sh <ssh host>, whose user runs sudo without a password. See COOLIFY.md.
set -euo pipefail

host="${1:?usage: ship-admin.sh <ssh host>}"
remote=/opt/souffle/admin
root="$(git -C "$(dirname "$0")" rev-parse --show-toplevel)"
if [ -n "$(git -C "$root" status --porcelain -- apps/admin packages/design)" ]; then
  echo "ERROR: apps/admin or packages/design holds changes that are not committed" >&2
  exit 1
fi

cd "$root/apps/admin"
rm -rf dist
bun install --frozen-lockfile --silent
bun run test
# Les fichiers d'avant restent : une page ouverte retrouve les siens, nommés par leur contenu.
COPYFILE_DISABLE=1 tar -cf - -C dist . |
  ssh "$host" "sudo -n sh -c 'mkdir -p $remote && tar -xf - --no-same-owner -C $remote && chmod -R a+rX $remote'"
echo "back office $(git -C "$root" log -1 --format=%h -- apps/admin packages/design) is on $host"
