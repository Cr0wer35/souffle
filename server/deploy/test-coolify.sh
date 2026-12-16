#!/usr/bin/env bash
# Proves compose.coolify.yaml behind a real Traefik, on a throwaway copy of the VPS configuration removed at the end:
# which address reaches the api, which one the pages of the back office, and whose word the api takes for a visitor's
# address. Needs Docker, curl, python3 and the built pages (`bun run build` in apps/admin). Calls nothing outside.
# Usage: server/deploy/test-coolify.sh
set -euo pipefail
cd "$(dirname "$0")"

work="$(mktemp -d)"
port="${SOUFFLE_TEST_HTTPS_PORT:-18444}"
export COMPOSE_PROJECT_NAME=souffle-coolify-test SOUFFLE_API_TAG=coolify-test SOUFFLE_PROXY_NETWORK=souffle-coolify-test-proxy
export COMPOSE_FILE="compose.yaml:compose.vps.yaml:compose.payments.yaml:compose.coolify.yaml:$work/console.yaml"
export SOUFFLE_DOMAIN=api.souffle.test SOUFFLE_PUBLIC_URL=https://api.souffle.test SOUFFLE_ADMIN_DOMAIN=admin.souffle.test
export SOUFFLE_MAIL_FROM=souffle@example.fr SOUFFLE_ADMIN_EMAILS=claire@example.fr SOUFFLE_SECRETS_DIR="$work/secrets"
# What Traefik says to the api on each request; and few sign-ins per address, to see whose address a request counts under.
export SOUFFLE_PROXY_SECRET=a-proxy-secret-for-this-test-only-0123456789 SOUFFLE_SIGN_INS_PER_IP_PER_HOUR=3
SOUFFLE_ADMIN_DIR="$(cd ../../apps/admin && pwd)/dist"
export SOUFFLE_ADMIN_DIR
[ -f "$SOUFFLE_ADMIN_DIR/connexion.html" ] || { echo "build apps/admin first: bun run build" >&2; exit 1; }

clean_up() {
  docker compose down -v >/dev/null 2>&1 || true
  docker rm -f souffle-coolify-test-traefik >/dev/null 2>&1 || true
  docker network rm "$SOUFFLE_PROXY_NETWORK" >/dev/null 2>&1 || true
  docker image rm souffle-api:coolify-test >/dev/null 2>&1 || true
  rm -rf "$work"
}
trap clean_up EXIT

mkdir "$work/secrets"
printf the-superuser-password-of-this-test >"$work/secrets/postgres.password"
printf test-password >"$work/secrets/database.password"
printf 'postgres://souffle:test-password@souffle-postgres:5432/souffle' >"$work/secrets/database.url"
printf the-owner-password-of-this-test >"$work/secrets/owner.password"
for name in brevo elevenlabs anthropic; do printf "fake-%s" "$name" >"$work/secrets/$name.key"; done
printf 'a-trial-history-key-for-this-test-only' >"$work/secrets/trial-history.key"
printf 'sk_test_fake' >"$work/secrets/stripe.key"
printf 'whsec_fake' >"$work/secrets/stripe-webhook.secret"
# Les e-mails restent ici : le code de connexion se lit dans les journaux de l'api.
printf 'services:\n  souffle-api:\n    environment:\n      SOUFFLE_MAILER: console\n' >"$work/console.yaml"

check() { # check <what> <expected> <actual>
  if [ "$2" != "$3" ]; then
    echo "FAILED: $1: expected '$2', got '$3'" >&2
    docker logs --tail 20 souffle-coolify-test-traefik >&2 2>/dev/null || true
    exit 1
  fi
  echo "ok: $1"
}

# Before anything starts: a router that leads to the api without Traefik's word would bring every visitor under
# Traefik's own address. Read from what compose gives Docker, not from the file.
docker compose config --format json >"$work/config.json"
check "every router that leads to the api says Traefik's secret" "souffle-admin-api souffle-http souffle-https" "$(
  python3 -I - "$work/config.json" <<'PYTHON'
import json, re, sys
labels = json.load(open(sys.argv[1]))["services"]["souffle-api"]["labels"]
routers = sorted(m.group(1) for key, value in labels.items()
                 if (m := re.fullmatch(r"traefik\.http\.routers\.([^.]+)\.service", key)) and value == "souffle")
said = [name for name in routers
        if "souffle-proxy" in labels.get(f"traefik.http.routers.{name}.middlewares", "").split(",")]
print(" ".join(said if said == routers else ["without it:"] + sorted(set(routers) - set(said))))
PYTHON
)"

docker network create "$SOUFFLE_PROXY_NETWORK" >/dev/null
# Son certificat est le sien : le fournisseur réglé ici n'existe pas, personne n'est appelé.
docker run -d --name souffle-coolify-test-traefik --network "$SOUFFLE_PROXY_NETWORK" -p "127.0.0.1:$port:443" \
  -v /var/run/docker.sock:/var/run/docker.sock:ro traefik:v3.6 --providers.docker=true \
  --providers.docker.exposedbydefault=false --entrypoints.http.address=:80 --entrypoints.https.address=:443 \
  --certificatesresolvers.letsencrypt.acme.httpchallenge.entrypoint=http \
  --certificatesresolvers.letsencrypt.acme.caserver=https://127.0.0.1:1/ \
  "--providers.docker.constraints=Label(\`com.docker.compose.project\`,\`$COMPOSE_PROJECT_NAME\`)" >/dev/null
docker compose up -d --build --wait

ask() { # ask <host> <path> [curl options]: the status, the body in $work/body, the headers in $work/headers
  local host="$1" path="$2"
  shift 2
  curl -sk --resolve "$host:$port:127.0.0.1" -D "$work/headers" -o "$work/body" -w '%{http_code}' "$@" "https://$host:$port$path"
}
holds() { grep -qi -- "$1" "$work/$2" && echo yes || echo no; }
code_for() { ask admin.souffle.test /v1/admin/link -H 'Content-Type: application/json' -H "Origin: $1" -d '{"email":"claire@example.fr"}'; }

# Traefik ne sert un conteneur qu'une fois déclaré sain, un peu après nous.
for _ in $(seq 30); do
  [ "$(ask api.souffle.test /health) $(ask admin.souffle.test /connexion)" = "200 200" ] && break || sleep 1
done
check "the api answers on its own address" 200 "$(ask api.souffle.test /health)"
# Sans les deux secrets, la réponse serait `upstream_unavailable`.
check "an event that Stripe did not sign is refused" 400 "$(ask api.souffle.test /stripe/webhook -d '{}')"
check "because of its signature" yes "$(holds invalid_request body)"
check "the back office opens on its own" 200 "$(ask admin.souffle.test /)"
check "no other site can show it in a frame" yes "$(holds "frame-ancestors 'none'" headers)"
check "a page goes without its extension" 200 "$(ask admin.souffle.test /retours)"
check "a page is read again at every visit" yes "$(holds '^cache-control: no-cache' headers)"
named="$(grep -o '/_astro/[^"]*' "$work/body" | head -1)"
check "a file named by its content answers" 200 "$(ask admin.souffle.test "$named")"
# Its name holds a hash nothing checks: kept for a year, a bad build's file would run under the next build's pages.
check "and is asked again at every visit, never kept for a year" "yes no" "$(holds '^cache-control: no-cache' headers) $(holds immutable headers)"
etag="$(grep -i '^etag:' "$work/headers" | cut -d ' ' -f 2- | tr -d '\r')"
check "  unchanged, it is not sent again" 304 "$(ask admin.souffle.test "$named" -H "If-None-Match: $etag")"
# Neither the api nor the back office has a service worker, and the api's image is a build's: a browser that fetches
# one says so, and Traefik answers 403 itself. Nothing of it reaches the api.
check "a sign-in link opens on the api's address" 200 "$(ask api.souffle.test '/auth/open?token=abababababababababababababababababababababababababababababababab')"
for asked in "api.souffle.test /auth/open?token=abababababababababababababababababababababababababababababababab" "api.souffle.test /health" "admin.souffle.test /v1/admin/feedback" "admin.souffle.test /"; do
  check "a service worker is refused on ${asked/ /}" 403 "$(ask "${asked%% *}" "${asked#* }" -H 'Service-Worker: script')"
done
check "  before the api: none of the api's words" no "$(holds 'signed_out\|upgrade_required\|Souffle' body)"
check "the api answers the back office beside its pages" 401 "$(ask admin.souffle.test /v1/admin/feedback)"
check "with its own words" yes "$(holds signed_out body)"
check "nothing else of the api is there" 404 "$(ask admin.souffle.test /v1/me)"
check "not even its refusal" no "$(holds upgrade_required body)"
check "a code is asked from the back office" 202 "$(code_for https://admin.souffle.test)"
check "never from another site" 403 "$(code_for https://api.souffle.test)"

# The proxy's network is other projects' too: a neighbour that looks for its own « api », « admin » or « postgres »
# must not find ours, which answer there to names of ours only; the database and the migrations are not on it at all.
neighbour_finds() { docker run --rm --network "$SOUFFLE_PROXY_NETWORK" caddy:2 nslookup "$1" >/dev/null 2>&1 && echo yes || echo no; }
for name in api admin postgres souffle-postgres souffle-migrate; do
  check "a neighbour of the proxy's network finds nothing of ours under « $name »" no "$(neighbour_finds "$name")"
done
check "it finds the api and the back office under names of ours" "yes yes" "$(neighbour_finds souffle-api) $(neighbour_finds souffle-admin)"

# Whose address a request counts under: three sign-ins an hour per address here. Every container of the proxy's network
# can call the api without Traefik and write X-Forwarded-For; the back office's Caddy plays that neighbour.
attempt='{"token":"0000000000000000000000000000000000000000000000000000000000000000","device_name":"test","app_version":"0.2.0"}'
neighbour() { # neighbour <said to come from> [wget options]: the status of a sign-in sent straight to the api
  local visitor="$1"
  shift
  docker compose exec -T souffle-admin wget -q -S -O /dev/null --header 'Content-Type: application/json' \
    --header 'X-Souffle-Version: 0.2.0' --header "X-Forwarded-For: $visitor" "$@" --post-data "$attempt" \
    http://souffle-api:8080/v1/auth/session 2>&1 | sed -n 's|.*HTTP/1.1 \([0-9]*\).*|\1|p' | head -n 1
}
sign_in=(/v1/auth/session -H 'Content-Type: application/json' -H 'X-Souffle-Version: 0.2.0' -d "$attempt")
for visitor in 203.0.113.1 203.0.113.2 203.0.113.3; do
  check "a neighbour signs in with a wrong link, saying it is $visitor" 400 "$(neighbour "$visitor")"
done
check "its fourth try is refused, whoever it says it is" 429 "$(neighbour 203.0.113.4)"
check "and with a secret of its own" 429 "$(neighbour 203.0.113.5 --header 'X-Souffle-Proxy: a-secret-the-neighbour-made-up-0123456789')"
# Through Traefik, a visitor is the address Traefik saw: what they write themselves changes nothing.
for visitor in 203.0.113.6 203.0.113.7 203.0.113.8; do
  check "a visitor signs in with a wrong link, saying they are $visitor" 400 \
    "$(ask api.souffle.test "${sign_in[@]}" -H "X-Forwarded-For: $visitor" -H 'X-Souffle-Proxy: made-up')"
done
check "their fourth try is refused" 429 "$(ask api.souffle.test "${sign_in[@]}" -H 'X-Forwarded-For: 203.0.113.9')"
check "on the back office's address too, where Traefik says the same" 429 "$(ask admin.souffle.test /v1/admin/session \
  -H 'Content-Type: application/json' -H 'Origin: https://admin.souffle.test' \
  -d '{"request_id":"00000000-0000-4000-8000-000000000000","code":"000000"}')"
# Another visitor through the same Traefik has their own count: the api takes Traefik's word, not Traefik's address.
# The api's container plays them (it has curl), and sends a secret of its own that Traefik replaces.
check "another visitor still signs in, through the same Traefik" 400 "$(docker compose exec -T souffle-api curl -sk -o /dev/null \
  -w '%{http_code}' --connect-to api.souffle.test:443:souffle-coolify-test-traefik:443 -H 'Content-Type: application/json' \
  -H 'X-Souffle-Version: 0.2.0' -H 'X-Souffle-Proxy: made-up' -d "$attempt" https://api.souffle.test/v1/auth/session)"
# Traefik forgets the routers of a container that stops or is unhealthy, and the api's can make the back office's Caddy
# restart (they share a network): what refuses a service worker must come and go with the api's own routers.
docker compose stop souffle-admin >/dev/null 2>&1
for _ in $(seq 30); do
  [ "$(ask admin.souffle.test /)" != 404 ] || break
  sleep 1
done
check "the back office stopped, the api still answers" "200 401" "$(ask api.souffle.test /health) $(ask admin.souffle.test /v1/admin/feedback)"
check "  and a service worker is refused still, on either address" "403 403" \
  "$(ask api.souffle.test /health -H 'Service-Worker: script') $(ask admin.souffle.test /v1/admin/feedback -H 'Service-Worker: script')"
if [ -n "${SOUFFLE_TEST_WAIT:-}" ]; then
  echo "up until Enter is pressed: https://admin.souffle.test:$port"
  read -r
fi
