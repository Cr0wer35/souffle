#!/usr/bin/env bash
# Proves the site as the VPS serves it, then removes it all: the pages pages.sh builds, as files, read by caddy:2 with
# the Caddyfile and the compose.yaml of this folder behind a real Traefik; the installer in a folder of its own. How the
# VPS receives them is proved by deploy/vps/test.sh. Needs Docker, curl and bun; calls nothing outside.
# Usage: deploy/test.sh, or SOUFFLE_TEST_WAIT=1 deploy/test.sh to look at it in a browser.
set -euo pipefail
cd "$(dirname "$0")"

work="$(mktemp -d)"
port="${SOUFFLE_TEST_HTTPS_PORT:-18445}"
export COMPOSE_PROJECT_NAME=souffle-web-test SOUFFLE_PROXY_NETWORK=souffle-web-test-proxy SOUFFLE_WEB_DOMAIN=souffle.test
export SOUFFLE_SITE_DIR="$work/site" SOUFFLE_INSTALLER_DIR="$work/installer"

clean_up() {
  docker compose down >/dev/null 2>&1 || true
  docker rm -f souffle-web-test-traefik >/dev/null 2>&1 || true
  docker network rm "$SOUFFLE_PROXY_NETWORK" >/dev/null 2>&1 || true
  rm -rf "$work"
}
trap clean_up EXIT

lay_pages() { # the pages of the tar in the folder Caddy holds, in place of those there, as a deploy does on the VPS
  find "$work/site" -mindepth 1 -delete
  tar -xf "$work/pages.tar" -C "$work/site"
  # As a bad build would leave one: what people run on their Mac never comes from the pages.
  echo 'echo from a build' >"$work/site/install.sh"
}
mkdir "$work/site" "$work/installer"
printf 'an installer, for this test' >"$work/installer/Souffle-0.1.0.dmg"
cp install.sh "$work/installer/"
./pages.sh "$work/pages.tar" 0.1.0
lay_pages
chmod -R a+rX "$work" # Caddy has no capability here: it reads what anybody may read
docker network create "$SOUFFLE_PROXY_NETWORK" >/dev/null
# Son certificat est le sien : le fournisseur réglé ici n'existe pas, personne n'est appelé.
docker run -d --name souffle-web-test-traefik --network "$SOUFFLE_PROXY_NETWORK" -p "127.0.0.1:$port:443" \
  -v /var/run/docker.sock:/var/run/docker.sock:ro traefik:v3.6 --providers.docker=true \
  --providers.docker.exposedbydefault=false --entrypoints.http.address=:80 --entrypoints.https.address=:443 \
  --certificatesresolvers.letsencrypt.acme.httpchallenge.entrypoint=http \
  --certificatesresolvers.letsencrypt.acme.caserver=https://127.0.0.1:1/ \
  "--providers.docker.constraints=Label(\`com.docker.compose.project\`,\`$COMPOSE_PROJECT_NAME\`)" >/dev/null
docker compose up -d --no-build --wait

ask() { # ask <path> [curl options]: the status, the body in $work/body, the headers in $work/headers
  local path="$1"
  shift
  curl -sk --resolve "$SOUFFLE_WEB_DOMAIN:$port:127.0.0.1" -D "$work/headers" -o "$work/body" -w '%{http_code}' "$@" "https://$SOUFFLE_WEB_DOMAIN:$port$path"
}
check() { # check <what> <expected> <actual>
  [ "$2" = "$3" ] || { echo "FAILED: $1: expected '$2', got '$3'" >&2; exit 1; }
  echo "ok: $1"
}
holds() { grep -qi -- "$1" "$work/$2" && echo yes || echo no; }

# Traefik ne sert un conteneur qu'une fois déclaré sain, un peu après nous.
for _ in $(seq 30); do [ "$(ask /)" = 200 ] && break || sleep 1; done
check "the home page answers" 200 "$(ask / --compressed)"
check "compressed" yes "$(holds '^content-encoding:' headers)"
# The site is open (Mathis, 2026-12-16): nothing says to a search engine that a page is not to be read.
check "not hidden from search engines" no "$(holds '^x-robots-tag' headers)"
check "with its content policy" yes "$(holds "script-src 'self';" headers)"
check "  which lets our own films and captions play, no others" yes "$(holds "media-src 'self';" headers)"
check "its one form posts to the API alone" yes "$(holds "form-action 'self' https://api.trysouffle.com;" headers)"
check "read again at every visit" yes "$(holds '^cache-control: no-cache' headers)"
check "no script is written in a page" no "$(holds '<script type="module">' body)"
style="$(grep -o '/_astro/[^"]*\.css' "$work/body" | head -1)"
check "a style answers" 200 "$(ask "$style")"
# Its name holds a hash nothing checks: kept for a year, a bad build's file would run under the next build's pages.
check "asked again at every visit, never kept for a year" "yes no" "$(holds '^cache-control: no-cache' headers) $(holds 'immutable' headers)"
etag="$(grep -i '^etag:' "$work/headers" | cut -d ' ' -f 2- | tr -d '\r')"
check "  unchanged, it is not sent again" 304 "$(ask "$style" -H "If-None-Match: $etag")"
# The home page shows a film of ours: the policy lets a page play files of this address and no other, and a player
# asks for a film by parts. A small file of this test's own stands for it.
mkdir -p "$work/site/film"
head -c 4096 /dev/urandom >"$work/site/film/of-this-test.mp4"
chmod -R a+rX "$work/site/film"
check "a part of a film is given when a part is asked" 206 "$(ask /film/of-this-test.mp4 -H 'Range: bytes=1024-2047')"
check "  that part and no more, as a film" "1024 yes yes" \
  "$(wc -c <"$work/body" | tr -d ' ') $(holds '^content-range: bytes 1024-2047/4096' headers) $(holds '^content-type: video/mp4' headers)"
# A page of a bad build could ask for a service worker, which would outlive the pages in a visitor's browser. Browsers
# say this header when they fetch one: no script and no page is given.
script="$(cd "$work/site" && find _astro -name '*.js' | head -1)"
check "a script answers" 200 "$(ask "/$script")"
check "never as a service worker" 403 "$(ask "/$script" -H 'Service-Worker: script')"
check "nor a page" 403 "$(ask / -H 'Service-Worker: script')"
for page in /dictee /blog /blog/majuscules-accentuees-mac /telecharger /confidentialite /windows /windows/merci /windows/confirme /robots.txt /sitemap-index.xml /blog/rss.xml; do
  check "$page answers" 200 "$(ask "$page")"
done
ask /windows >/dev/null
check "the Windows form posts to the real API" yes "$(holds 'action="https://api.trysouffle.com/v1/windows"' body)"
check "a slash too many leads to the page" 301 "$(ask /dictee/)"
check "by its one address" yes "$(holds '^location: /dictee.$' headers)"
check "the home page has one address too" 301 "$(ask /index.html)"
check "which is /" yes "$(holds '^location: /.$' headers)"
check "the lost page is no page" 404 "$(ask /404)"
www="$(curl -sk --resolve "www.$SOUFFLE_WEB_DOMAIN:$port:127.0.0.1" -D "$work/headers" -o /dev/null -w '%{http_code}' "https://www.$SOUFFLE_WEB_DOMAIN:$port/dictee")"
check "www leads to the site" 301 "$www"
check "without www, same page" yes "$(holds "^location: https://$SOUFFLE_WEB_DOMAIN[:/].*dictee" headers)"
check "not hidden either, on the way" no "$(holds '^x-robots-tag' headers)"
# Les navigateurs lisent « /\ » et « /<tabulation>/ » comme « // » : le lien partirait chez quelqu'un d'autre.
for elsewhere in '/%5Cevil.example/' '/%09/evil.example/' '/%0D/evil.example.html' '//evil.example/' '/%2F%2Fevil.example/'; do
  ask "$elsewhere" --path-as-is >/dev/null
  check "$elsewhere leads nowhere else" no "$(holds '^location: *\(https\?:\|/[^a-z0-9]\)' headers)"
done
ask /telecharger >/dev/null
check "the download page names the installer, which the VPS checks it has" yes "$(holds '"/installation/Souffle-0.1.0.dmg"' body)"
check "and gives the command" yes "$(holds 'curl -fsSL https://trysouffle.com/install.sh | bash' body)"
check "the command's script answers" 200 "$(ask /install.sh)"
check "  it is the one of git, not the one among the pages" yes "$(cmp -s install.sh "$work/body" && echo yes || echo no)"
# « /install.sh » is also where a page named « install.sh.html » would be read.
mv "$work/site/install.sh" "$work/site/install.sh.html"
mkdir "$work/site/installation"
echo 'from a build' >"$work/site/installation/Souffle-0.1.0.dmg.html"
ask /installation/Souffle-0.1.0.dmg >/dev/null
check "  nor, for the installer, a page of its name" "an installer, for this test" "$(cat "$work/body")"
ask /install.sh >/dev/null
check "  nor a page of its name" yes "$(cmp -s install.sh "$work/body" && echo yes || echo no)"
check "  read as text by a browser" yes "$(holds '^content-type: text/plain; charset=utf-8' headers)"
check "which is not among the pages" no "$([ -e "$work/site/installation/Souffle-0.1.0.dmg" ] && echo yes || echo no)"
check "the installer is there" 200 "$(ask /installation/Souffle-0.1.0.dmg)"
check "whole" "an installer, for this test" "$(cat "$work/body")"
check "as a disk image" yes "$(holds '^content-type: application/x-apple-diskimage' headers)"
check "not hidden from search engines either" no "$(holds '^x-robots-tag' headers)"
lay_pages
check "after the pages are replaced, the home page answers" 200 "$(ask /)"
check "and the installer is still there" 200 "$(ask /installation/Souffle-0.1.0.dmg)"
check "whole" "an installer, for this test" "$(cat "$work/body")"
check "a lost address answers 404" 404 "$(ask /nulle-part)"
check "with the lost page" yes "$(holds 'Envolée' body)"
check "not hidden either" no "$(holds '^x-robots-tag' headers)"
check "a lost style answers 404" 404 "$(ask /_astro/gone.css)"
check "and is not kept for a year" no "$(holds 'immutable' headers)"
rm "$work/installer/install.sh"
check "without its script, 404 and never the one among the pages" 404 "$(ask /install.sh)"
mv "$work/site/install.sh" "$work/site/install.sh.html"
check "  nor a page of its name" 404 "$(ask /install.sh)"
check "a lost installer answers 404" 404 "$(ask /installation/Souffle-0.0.9.dmg)"
check "as a page" yes "$(holds '^content-type: text/html' headers)"
if [ -n "${SOUFFLE_TEST_WAIT:-}" ]; then
  echo "up until Enter is pressed: https://$SOUFFLE_WEB_DOMAIN:$port"
  read -r
fi
