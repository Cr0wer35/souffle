#!/usr/bin/env bash
# Prepares a Stripe account for Souffle, in test mode: the product, its three prices and, with an address, the webhook.
# Run by the person who holds the key. Run again, it changes nothing that is already there.
#
#   STRIPE_API_KEY_FILE=<file> server/deploy/stripe-setup.sh                         the product and the prices
#   STRIPE_API_KEY_FILE=<file> server/deploy/stripe-setup.sh <https://api…> <file>   and the webhook, its secret in <file>
set -euo pipefail

: "${STRIPE_API_KEY_FILE:?the file that holds the test key}"
api="${STRIPE_BASE_URL:-https://api.stripe.com}"
key="$(tr -d '[:space:]' <"$STRIPE_API_KEY_FILE")"
[[ "$key" =~ ^(sk|rk)_test_ ]] || { echo "ERROR: only a test key (sk_test_, rk_test_)" >&2; exit 1; }

# The key goes through stdin: an argument would show in `ps`.
stripe() { # stripe <path> [curl options]
  local path="$1"
  shift
  printf 'header = "Authorization: Bearer %s"\n' "$key" |
    curl --config - --silent --show-error --fail-with-body --header "Stripe-Version: 2026-11-18.endive" "$@" "$api$path"
}

# Only when a price is missing: the prices may already sit under a product made by hand in the dashboard.
product() {
  if ! stripe /v1/products/souffle >/dev/null 2>&1; then
    stripe /v1/products --data id=souffle --data-urlencode "name=Souffle" >/dev/null
    echo "product: made"
  fi
}

price() { # price <lookup key> <cents> [interval]
  if [[ "$(stripe "/v1/prices?lookup_keys%5B0%5D=$1&active=true")" == *'"id": "price_'* ]]; then
    echo "$1: already there"
    return
  fi
  product
  stripe /v1/prices --data product=souffle --data currency=eur --data "unit_amount=$2" --data "lookup_key=$1" \
    ${3:+--data "recurring[interval]=$3"} >/dev/null
  echo "$1: made"
}
price souffle_month 899 month
price souffle_year 8499 year
price souffle_lifetime 19900

[ $# -eq 2 ] || exit 0
address="${1%/}/stripe/webhook"
if [[ "$(stripe "/v1/webhook_endpoints?limit=100")" == *"\"url\": \"$address\""* ]]; then
  echo "webhook: already there, its secret is only shown once: see the Stripe dashboard"
  exit 0
fi
made="$(stripe /v1/webhook_endpoints --data-urlencode "url=$address" \
  --data "enabled_events[]=checkout.session.completed" \
  --data "enabled_events[]=checkout.session.async_payment_succeeded" \
  --data "enabled_events[]=customer.subscription.created" \
  --data "enabled_events[]=customer.subscription.updated" \
  --data "enabled_events[]=customer.subscription.deleted" \
  --data "enabled_events[]=charge.refunded" \
  --data "enabled_events[]=charge.dispute.created" \
  --data "enabled_events[]=charge.dispute.closed")"
umask 077
sed -n 's/^ *"secret": "\(whsec_[^"]*\)".*/\1/p' <<<"$made" >"$2"
[ -s "$2" ] || { echo "ERROR: no secret in Stripe's answer" >&2; exit 1; }
echo "webhook: made, its secret is in $2"
