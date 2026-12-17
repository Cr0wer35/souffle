#!/usr/bin/env bash
# Proves the check from outside, .github/workflows/watch.yml: its script is taken from the file as it is and run here
# against a real HTTPS server of this machine. The two commands in front of curl and the server only change where it
# connects, whose certificates it believes and how long it waits between two tries. Calls nothing outside; CI runs it.
# Usage: deploy/vps/test-watch.sh (python3, curl and openssl on this machine).
set -euo pipefail
cd "$(dirname "$0")"

workflow=../../.github/workflows/watch.yml
work="$(mktemp -d)"
server=""
clean_up() {
  [ -z "$server" ] || kill "$server" 2>/dev/null || true
  rm -rf "$work"
}
trap clean_up EXIT

check() { # check <what> <expected> <actual>
  if [ "$2" != "$3" ]; then
    echo "FAILED: $1: expected '$2', got '$3'" >&2
    sed 's/^/  | /' "$work/out" >&2 2>/dev/null || true
    exit 1
  fi
  echo "ok: $1"
}
holds() { grep -q -- "$1" "$work/out" && echo yes || echo no; }

# --- What the file may do ------------------------------------------------------------------------------------------

# Under `on:`, the schedule and a run by hand (who may write to the repository): no pull request, no push, no fork.
check "it starts on the schedule or by hand, nothing else" "schedule workflow_dispatch" \
  "$(awk '/^on:/ { on = 1; next } /^[^ #]/ { on = 0 } on && /^  [a-z_]+:/ { sub(":", "", $1); print $1 }' "$workflow" | sort | tr '\n' ' ' | sed 's/ $//')"
check "it holds no right, and no job takes one back" "permissions: {}" "$(grep -E '^ *permissions:' "$workflow")"
check "it uses no action and no secret" 0 "$(grep -cE '^ *(- )?uses:|secrets\.|github\.token|GH_TOKEN' "$workflow" || true)"
check "it waits for the repository's variable, in this repository only" 1 \
  "$(grep -cF "if: github.repository == 'Cr0wer35/souffle' && vars.SOUFFLE_LIVE_DOMAIN != ''" "$workflow")"
check "every ten minutes, never at a round one" '4-54/10 * * * *' "$(sed -n 's/^ *- cron: "\(.*\)"$/\1/p' "$workflow")"

# --- What its script sees ------------------------------------------------------------------------------------------

awk '/^        run: \|$/ { run = 1; next } run { sub("^          ", ""); print }' "$workflow" >"$work/watch.sh"
check "its script was found" yes "$([ "$(wc -l <"$work/watch.sh")" -gt 10 ] && echo yes || echo no)"

cat >"$work/server.py" <<'EOF'
"""server.py <certificate> <health: ok, or a body> <home: a body> <refusals>: 503 that many times, then the answers."""
import http.server, ssl, sys
pem, health, home, refusals = sys.argv[1], sys.argv[2], sys.argv[3], [int(sys.argv[4])]

class Answer(http.server.BaseHTTPRequestHandler):
    def do_GET(self):
        refused = refusals[0] > 0
        refusals[0] -= refused
        host = self.headers["Host"]
        body = {"api.souffle.test/health": health, "souffle.test/": home}.get(host + self.path)
        self.send_response(503 if refused else 200 if body else 404)
        # Sans sa longueur, la réponse finit avec la connexion : le curl de Linux (OpenSSL) y voit une coupure, celui du Mac non.
        said = (body or "").encode()
        self.send_header("Content-Length", str(len(said)))
        self.end_headers()
        self.wfile.write(said)
    def log_message(self, *_):
        pass

server = http.server.HTTPServer(("127.0.0.1", 0), Answer)
context = ssl.SSLContext(ssl.PROTOCOL_TLS_SERVER)
context.load_cert_chain(pem)
server.socket = context.wrap_socket(server.socket, server_side=True)
print(server.server_port, flush=True)
server.serve_forever()
EOF
certificate() { # certificate <days>: $work/<days>.pem, for both addresses
  openssl req -x509 -newkey rsa:2048 -nodes -days "$1" -subj /CN=souffle.test \
    -addext subjectAltName=DNS:souffle.test,DNS:api.souffle.test -keyout "$work/key" -out "$work/cert" 2>/dev/null
  sed -n p "$work/key" "$work/cert" >"$work/$1.pem"
}
certificate 10
certificate 60

mkdir "$work/bin"
cat >"$work/bin/curl" <<EOF
#!/usr/bin/env bash
# Every address is the server of this test, whose certificate is believed; one second between two tries.
arguments=()
for argument; do
  [ "\${last:-}" != --retry-delay ] || argument=1
  arguments+=("\$argument") last="\$argument"
done
exec "$(command -v curl)" --connect-to "::127.0.0.1:\$(sed -n 1p "$work/port")" --cacert "\$(sed -n 1p "$work/ca")" "\${arguments[@]}"
EOF
chmod +x "$work/bin/curl"

# watches <days of the certificate> <health> <home> <refusals> [domain]: the status of the script; its words in $work/out
watches() {
  local status=0
  : >"$work/port"
  python3 -I "$work/server.py" "$work/$1.pem" "$2" "$3" "$4" >"$work/port" 2>/dev/null &
  server=$!
  [ -s "$work/ca" ] || echo "$work/$1.pem" >"$work/ca"
  while [ ! -s "$work/port" ]; do sleep 0.1; done
  DOMAIN="${5-souffle.test}" RUNNER_TEMP="$work" PATH="$work/bin:$PATH" bash --noprofile --norc -eo pipefail "$work/watch.sh" >"$work/out" 2>&1 || status=$?
  kill "$server" && wait "$server" 2>/dev/null || true
  server=""
  rm -f "$work/ca"
  echo "$status" >"$work/status"
}
status() { sed -n 1p "$work/status"; }
home='<title>Souffle, la dictée</title>'

watches 60 ok "$home" 0
check "all is well" 0 "$(status)"
check "  it says what answered" "yes yes" "$(holds 'https://api.souffle.test/health answers') $(holds 'https://souffle.test/ answers')"
watches 60 ok "$home" 2
check "two refusals, then an answer: a deploy, nobody is told" 0 "$(status)"
watches 10 ok "$home" 0
check "certificates with 10 days left" 1 "$(status)"
check "  named, both" "yes yes" "$(holds '::error::api.souffle.test: its certificate ends in less than 14 days') $(holds '::error::souffle.test: its certificate ends in less than 14 days')"
watches 60 '' "$home" 0
check "an api without its health" 1 "$(status)"
check "  named, and the site is asked all the same" "yes yes" "$(holds '::error::https://api.souffle.test/health does not answer') $(holds 'https://souffle.test/ answers')"
watches 60 '<html>parked, ok ?</html>' "$home" 0
check "another page in place of the api" 1 "$(status)"
watches 60 ok '::error::owned' 0
check "another page in place of the site" 1 "$(status)"
check "  none of its words is printed" "yes no" "$(holds '::error::https://souffle.test/ answers something else') $(holds owned)"
echo "$work/10.pem" >"$work/ca"
watches 60 ok "$home" 0
check "a certificate nobody signed" 1 "$(status)"
for domain in '' 'souffle' 'souffle.test/evil' $'souffle.test\n::error::owned'; do
  watches 60 ok "$home" 0 "$domain"
  check "refused: a variable that is not a domain ($(tr '\n' ' ' <<<"$domain"))" "1 no" "$(status) $(holds owned)"
done
echo "all good"
