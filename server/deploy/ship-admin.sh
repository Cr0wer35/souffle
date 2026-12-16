#!/usr/bin/env bash
# Builds the back office on this Mac and puts it online, when GitHub cannot: its pages go through the VPS's own
# souffle-deploy-apply (deploy/vps, installed once by install.sh), which checks them and swaps them in. The folder the
# `souffle-admin` container serves then holds these pages and no other.
# Usage: ship-admin.sh <ssh host>, whose user runs sudo without a password. See COOLIFY.md.
set -euo pipefail

host="${1:?usage: ship-admin.sh <ssh host>}"
root="$(git -C "$(dirname "$0")" rev-parse --show-toplevel)"
if [ -n "$(git -C "$root" status --porcelain -- apps/admin packages/design)" ]; then
  echo "ERROR: apps/admin or packages/design holds changes that are not committed" >&2
  exit 1
fi
tag="$(git -C "$root" log -1 --format=%h -- apps/admin packages/design)-$(date -u +%Y%m%d%H%M)"

cd "$root/apps/admin"
rm -rf dist
bun install --frozen-lockfile --silent
bun run test
echo "sending the back office $tag to $host"
COPYFILE_DISABLE=1 tar --no-xattrs -cf - -C dist . |
  ssh -o ConnectTimeout=20 -o ServerAliveInterval=30 "$host" sudo -n /usr/local/sbin/souffle-deploy-apply admin "$tag"
