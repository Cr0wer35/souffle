#!/usr/bin/env bash
# Proves the image of the site behind a real Traefik, as on the VPS, then removes it all. Needs Docker and curl; calls
# nothing outside. Usage: deploy/test.sh, or SOUFFLE_TEST_WAIT=1 deploy/test.sh to look at it in a browser.
set -euo pipefail
cd "$(dirname "$0")"

work="$(mktemp -d)"
port="${SOUFFLE_TEST_HTTPS_PORT:-18445}"
export COMPOSE_PROJECT_NAME=souffle-web-test SOUFFLE_WEB_TAG=test SOUFFLE_PROXY_NETWORK=souffle-web-test-proxy SOUFFLE_WEB_DOMAIN=souffle.test

clean_up() {
  docker compose down >/dev/null 2>&1 || true
  docker rm -f souffle-web-test-traefik >/dev/null 2>&1 || true
  docker network rm "$SOUFFLE_PROXY_NETWORK" >/dev/null 2>&1 || true
  docker image rm souffle-web:test >/dev/null 2>&1 || true
  rm -rf "$work"
}
trap clean_up EXIT

printf 'an installer, for this test' >"$work/Souffle-0.1.0.dmg"
./image.sh souffle-web:test "$work/Souffle-0.1.0.dmg"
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
check "hidden from search engines" yes "$(holds '^x-robots-tag: noindex' headers)"
check "with its content policy" yes "$(holds "script-src 'self';" headers)"
check "its one form posts to the API alone" yes "$(holds "form-action 'self' https://api.trysouffle.com;" headers)"
check "read again at every visit" yes "$(holds '^cache-control: no-cache' headers)"
check "no script is written in a page" no "$(holds '<script type="module">' body)"
style="$(grep -o '/_astro/[^"]*\.css' "$work/body" | head -1)"
check "a style answers" 200 "$(ask "$style")"
check "kept for a year" yes "$(holds 'immutable' headers)"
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
check "hidden too, on the way" yes "$(holds '^x-robots-tag: noindex' headers)"
# Les navigateurs lisent « /\ » et « /<tabulation>/ » comme « // » : le lien partirait chez quelqu'un d'autre.
for elsewhere in '/%5Cevil.example/' '/%09/evil.example/' '/%0D/evil.example.html' '//evil.example/' '/%2F%2Fevil.example/'; do
  ask "$elsewhere" --path-as-is >/dev/null
  check "$elsewhere leads nowhere else" no "$(holds '^location: *\(https\?:\|/[^a-z0-9]\)' headers)"
done
check "the installer is there" 200 "$(ask /installation/Souffle-0.1.0.dmg)"
check "whole" "an installer, for this test" "$(cat "$work/body")"
check "a lost address answers 404" 404 "$(ask /nulle-part)"
check "with the lost page" yes "$(holds 'Envolée' body)"
check "hidden too" yes "$(holds '^x-robots-tag: noindex' headers)"
check "a lost style answers 404" 404 "$(ask /_astro/gone.css)"
check "and is not kept for a year" no "$(holds 'immutable' headers)"
check "a lost installer answers 404" 404 "$(ask /installation/Souffle-0.0.9.dmg)"
check "as a page" yes "$(holds '^content-type: text/html' headers)"
if [ -n "${SOUFFLE_TEST_WAIT:-}" ]; then
  echo "up until Enter is pressed: https://$SOUFFLE_WEB_DOMAIN:$port"
  read -r
fi
