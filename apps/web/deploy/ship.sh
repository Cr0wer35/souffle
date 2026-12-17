#!/usr/bin/env bash
# Builds the site on this Mac and puts it online on the VPS, as a deploy from GitHub does: the pages go through the
# VPS's own souffle-deploy-apply (deploy/vps, installed once by install.sh), which checks them, swaps them in and takes
# them back if Caddy does not start. The installer goes first, into its own folder, which no deploy of the pages
# touches, with the script that installs it (install.sh). See README.md.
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

check_installer() { # check_installer <dmg> <version>: install.sh would accept it, so nobody is given one it refuses
  local ours image signed=no found
  ours="$(sed -n "s/^ours='\(.*\)'$/\1/p" "$deploy/install.sh")"
  [ -n "$ours" ] || { echo "ERROR: install.sh no longer says what signs the app" >&2; exit 1; }
  image="$(mktemp -d)"
  hdiutil attach -quiet -nobrowse -readonly -noautoopen -mountpoint "$image" "$1"
  if codesign --verify --deep --strict -R="$ours" "$image/Souffle.app"; then signed=yes; fi
  found="$(/usr/libexec/PlistBuddy -c 'Print CFBundleShortVersionString' "$image/Souffle.app/Contents/Info.plist" || true)"
  hdiutil detach -quiet "$image"
  rmdir "$image"
  [ "$signed" = yes ] || { echo "ERROR: the app in $1 is not signed with the « Souffle Dev » certificate: build it on the Mac that has it" >&2; exit 1; }
  [ "$found" = "$2" ] || { echo "ERROR: $1 holds Souffle $found, not $2" >&2; exit 1; }
}

put() { # put <name> <file>: in the installers' folder, under another name until it is whole: never half served
  local part="$installers/.$1.part" sum
  sum="$(shasum -a 256 <"$2" | cut -d ' ' -f 1)" # a connection that drops looks like the end of the file
  # shellcheck disable=SC2029 # expanded here, on purpose: a constant, a sum and a name checked above
  ssh "$host" "sudo -n sh -c 'install -d -m 755 $installers && cat >$part && echo \"$sum  $part\" | sha256sum -c --status && chmod 644 $part && mv $part $installers/$1'" <"$2" ||
    { echo "ERROR: $1 did not arrive whole on $host, which keeps the one it had" >&2; exit 1; }
}

domain="$(sed -n 's|^ *site: "https://\(.*\)",$|\1|p' "$deploy/../astro.config.mjs")"
[ -n "$domain" ] || { echo "ERROR: no site address in astro.config.mjs" >&2; exit 1; }

version=none
if [ "$installer" != none ]; then
  [ -f "$installer" ] || { echo "ERROR: no file $installer" >&2; exit 1; }
  name="$(basename "$installer")"
  [[ "$name" =~ ^Souffle-([0-9]+\.[0-9]+\.[0-9]+)\.dmg$ ]] || { echo "ERROR: expected Souffle-<version>.dmg, got $installer" >&2; exit 1; }
  version="${BASH_REMATCH[1]}"
  check_installer "$installer" "$version"
fi
# L'heure aussi, comme un déploiement lancé à la main sur GitHub : le même texte peut repartir avec un autre installeur.
tag="$(git -C "$root" log -1 --format=%h -- apps/web packages/design)-$(date -u +%Y%m%d%H%M)"

work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
(cd "$deploy/.." && bun install --frozen-lockfile --silent)
"$deploy/pages.sh" "$work/pages.tar" "$version"
if [ "$installer" != none ]; then
  echo "sending $name to $host"
  put "$name" "$installer"
  # From git, as the pages (checked above), and after the installer: it is never given before what it installs.
  put install.sh "$deploy/install.sh"
fi
cp "$deploy/compose.yaml" "$deploy/Caddyfile" "$work/"
COPYFILE_DISABLE=1 tar --no-xattrs -cf "$work/site.tar" -C "$work" pages.tar compose.yaml Caddyfile
echo "sending the site $tag to $host"
ssh "$host" sudo -n /usr/local/sbin/souffle-deploy-apply site "$tag" "$domain" <"$work/site.tar"
