#!/usr/bin/env bash
# Proves compose.coolify.yaml behind a real Traefik, on a throwaway copy of the VPS configuration removed at the end:
# which address reaches the api, which one the pages of the back office. Needs Docker, curl and the built pages
# (`npm run build` in apps/admin). Calls nothing outside. Usage: server/deploy/test-coolify.sh
set -euo pipefail
cd "$(dirname "$0")"

work="$(mktemp -d)"
port="${SOUFFLE_TEST_HTTPS_PORT:-18444}"
export COMPOSE_PROJECT_NAME=souffle-coolify-test SOUFFLE_API_TAG=coolify-test SOUFFLE_PROXY_NETWORK=souffle-coolify-test-proxy
export COMPOSE_FILE="compose.yaml:compose.vps.yaml:compose.payments.yaml:compose.coolify.yaml:$work/console.yaml"
export SOUFFLE_DOMAIN=api.souffle.test SOUFFLE_PUBLIC_URL=https://api.souffle.test SOUFFLE_ADMIN_DOMAIN=admin.souffle.test
export SOUFFLE_MAIL_FROM=souffle@example.fr SOUFFLE_ADMIN_EMAILS=claire@example.fr SOUFFLE_SECRETS_DIR="$work/secrets"
SOUFFLE_ADMIN_DIR="$(cd ../../apps/admin && pwd)/dist"
export SOUFFLE_ADMIN_DIR
[ -f "$SOUFFLE_ADMIN_DIR/connexion.html" ] || { echo "build apps/admin first: npm run build" >&2; exit 1; }

clean_up() {
  docker compose down -v >/dev/null 2>&1 || true
  docker rm -f souffle-coolify-test-traefik >/dev/null 2>&1 || true
  docker network rm "$SOUFFLE_PROXY_NETWORK" >/dev/null 2>&1 || true
  docker image rm souffle-api:coolify-test >/dev/null 2>&1 || true
  rm -rf "$work"
}
trap clean_up EXIT

mkdir "$work/secrets"
printf test-password >"$work/secrets/postgres.password"
printf 'postgres://souffle:test-password@souffle-postgres:5432/souffle' >"$work/secrets/database.url"
for name in brevo elevenlabs anthropic; do printf "fake-%s" "$name" >"$work/secrets/$name.key"; done
printf 'a-trial-history-key-for-this-test-only' >"$work/secrets/trial-history.key"
printf 'sk_test_fake' >"$work/secrets/stripe.key"
printf 'whsec_fake' >"$work/secrets/stripe-webhook.secret"
# Les e-mails restent ici : le code de connexion se lit dans les journaux de l'api.
printf 'services:\n  api:\n    environment:\n      SOUFFLE_MAILER: console\n' >"$work/console.yaml"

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
check() { # check <what> <expected> <actual>
  if [ "$2" != "$3" ]; then
    echo "FAILED: $1: expected '$2', got '$3'" >&2
    docker logs --tail 20 souffle-coolify-test-traefik >&2
    exit 1
  fi
  echo "ok: $1"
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
check "and is kept for a year" yes "$(holds immutable headers)"
check "the api answers the back office beside its pages" 401 "$(ask admin.souffle.test /v1/admin/feedback)"
check "with its own words" yes "$(holds signed_out body)"
check "nothing else of the api is there" 404 "$(ask admin.souffle.test /v1/me)"
check "not even its refusal" no "$(holds upgrade_required body)"
check "a code is asked from the back office" 202 "$(code_for https://admin.souffle.test)"
check "never from another site" 403 "$(code_for https://api.souffle.test)"
if [ -n "${SOUFFLE_TEST_WAIT:-}" ]; then
  echo "up until Enter is pressed: https://admin.souffle.test:$port"
  read -r
fi
