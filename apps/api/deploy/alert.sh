#!/usr/bin/env bash
# Sends a few words to the admins (SOUFFLE_ADMIN_EMAILS) through Brevo, when the server itself cannot: a failed backup.
# Usage: alert.sh <subject> <text>, both ours and plain: no quote, no backslash, no line break.
set -euo pipefail

subject="${1:?usage: alert.sh <subject> <text>}"
text="${2:?usage: alert.sh <subject> <text>}"
cd "$(dirname "$0")" # compose y lit .env, donc COMPOSE_FILE

settings="$(docker compose config --environment)"
setting() { sed -n "s/^$1=//p" <<<"$settings"; }
from="$(setting SOUFFLE_MAIL_FROM)"
admins="$(setting SOUFFLE_ADMIN_EMAILS | tr -d '[:space:]')"
secrets="$(setting SOUFFLE_SECRETS_DIR)"
if [ -z "$from" ] || [ -z "$admins" ]; then
  echo "ERROR: nobody to alert: SOUFFLE_MAIL_FROM or SOUFFLE_ADMIN_EMAILS is not set" >&2
  exit 1
fi

to="$(tr ',' '\n' <<<"$admins" | sed -n 's/..*/{"email":"&"}/p' | paste -sd, -)"
body="{\"sender\":{\"name\":\"Souffle\",\"email\":\"$from\"},\"to\":[$to],\"subject\":\"$subject\",\"textContent\":\"$text\"}"
# La clé passe par l'entrée standard : en argument, « ps » la montrerait.
printf 'header = "api-key: %s"\n' "$(cat "${secrets:-/etc/souffle/secrets}/brevo.key")" |
  curl -fsS --max-time 20 -o /dev/null --config - -H 'content-type: application/json' -d "$body" \
    https://api.brevo.com/v3/smtp/email
echo "alert sent: $subject"
