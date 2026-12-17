#!/usr/bin/env bash
# Builds the site on this Mac and puts it online on the VPS, as a deploy from GitHub does: the pages go through the
# VPS's own souffle-deploy-apply (deploy/vps, installed once by install.sh), which checks them, swaps them in and takes
# them back if Caddy does not start. The installer goes first, into its own folder, which no deploy of the pages
# touches. See README.md.
# Usage: ship.sh <ssh host> <Souffle-x.y.z.dmg | none>; the ssh user runs sudo without a password.
set -euo pipefail

usage="usage: ship.sh <ssh host> <Souffle-x.y.z.dmg | none>"
host="${1:?$usage}"
installer="${2:?$usage}"
installers=/opt/souffle/installer
deploy="$(cd "$(dirname "$0")" && pwd)"
root="$(git -C "$deploy" rev-parse --show-toplevel)"
if [ -n "$(git -C "$root" status --porcelain -- apps/web packages/design)" ]; then
  echo "ERROR: apps/web or packages/design holds changes that are not committed" >&2
  exit 1
fi
domain="$(sed -n 's|^ *site: "https://\(.*\)",$|\1|p' "$deploy/../astro.config.mjs")"
[ -n "$domain" ] || { echo "ERROR: no site address in astro.config.mjs" >&2; exit 1; }
version=none
if [ "$installer" != none ]; then
  [ -f "$installer" ] || { echo "ERROR: no file $installer" >&2; exit 1; }
  name="$(basename "$installer")"
  [[ "$name" =~ ^Souffle-([0-9]+\.[0-9]+\.[0-9]+)\.dmg$ ]] || { echo "ERROR: expected Souffle-<version>.dmg, got $installer" >&2; exit 1; }
  version="${BASH_REMATCH[1]}"
fi
# L'heure aussi, comme un déploiement lancé à la main sur GitHub : le même texte peut repartir avec un autre installeur.
tag="$(git -C "$root" log -1 --format=%h -- apps/web packages/design)-$(date -u +%Y%m%d%H%M)"

work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
(cd "$deploy/.." && bun install --frozen-lockfile --silent)
"$deploy/pages.sh" "$work/pages.tar" "$version"
if [ "$installer" != none ]; then
  echo "sending $name to $host"
  # Under another name until it is whole: Caddy never serves half an installer.
  # shellcheck disable=SC2029 # expanded here, on purpose: a constant and a name checked above
  ssh "$host" "sudo -n sh -c 'install -d -m 755 $installers && cat >$installers/.$name.part && chmod 644 $installers/.$name.part && mv $installers/.$name.part $installers/$name'" <"$installer"
fi
cp "$deploy/compose.yaml" "$deploy/Caddyfile" "$work/"
COPYFILE_DISABLE=1 tar --no-xattrs -cf "$work/site.tar" -C "$work" pages.tar compose.yaml Caddyfile
echo "sending the site $tag to $host"
ssh "$host" sudo -n /usr/local/sbin/souffle-deploy-apply site "$tag" "$domain" <"$work/site.tar"
