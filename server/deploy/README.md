# Running Souffle's API on the VPS

Everything runs from `server/deploy/` with Docker Compose: `postgres`, `api` and, with `--profile vps`, `caddy`
(TLS and the only public entry). The api applies its migrations at start. Commands below run in
`/opt/souffle/server/deploy` (the clone's path is up to you; keep it in the cron line).

## What Mathis provides, and where it goes

| What | Where |
|---|---|
| DNS records (below), ports 80 and 443 open | DNS zone of `mathis-fumel.fr`, firewall |
| ElevenLabs, Anthropic and Brevo keys | One file each in `/etc/souffle/secrets/` (`elevenlabs.key`, `anthropic.key`, `brevo.key`), readable only by the container's user (uid 10001), never in the repo |
| Everything else | `server/deploy/.env`, untracked (`chmod 600`), next to `compose.yaml` |

The key files are mounted read-only in the api container at `/run/secrets/souffle/`. The api runs as uid 10001, not
root: a file owned by root in `600` is unreadable there and the api refuses to start (checked 2026-12-12).

```sh
install -d -m 700 -o 10001 -g 10001 /etc/souffle/secrets
# write the three files, then:
chown 10001:10001 /etc/souffle/secrets/*.key && chmod 400 /etc/souffle/secrets/*.key
```

`.env`:

```sh
SOUFFLE_API_TAG=<git short hash, set at each update>
SOUFFLE_DOMAIN=api.souffle.mathis-fumel.fr
SOUFFLE_PUBLIC_URL=https://api.souffle.mathis-fumel.fr
SOUFFLE_TRUST_FORWARDED_FOR=true            # only because Caddy is in front
POSTGRES_PASSWORD=<long random value>        # openssl rand -hex 32
SOUFFLE_MAILER=brevo
SOUFFLE_MAIL_FROM=<address>@souffle.mathis-fumel.fr   # sender domain authenticated at Brevo
SOUFFLE_SECRETS_DIR=/etc/souffle/secrets
BREVO_API_KEY_FILE=/run/secrets/souffle/brevo.key
ELEVENLABS_API_KEY_FILE=/run/secrets/souffle/elevenlabs.key
ANTHROPIC_API_KEY_FILE=/run/secrets/souffle/anthropic.key
SOUFFLE_ADMIN_EMAILS=<Mathis's address>
SOUFFLE_EUR_PER_USD=<current rate>
# Daily allowances (defaults: 60, 180, 500000, 300, 3), to validate before the first deploy:
# SOUFFLE_DAILY_DICTATION_MINUTES=60
# SOUFFLE_DAILY_MEETING_MINUTES=180
# SOUFFLE_DAILY_TEXT_MICRODOLLARS=500000
```

`POSTGRES_PASSWORD` is used only when the database volume is first created; changing it later needs
`ALTER USER` in the database as well.

## DNS records

The API answers on `api.souffle.mathis-fumel.fr`; the e-mails leave from `souffle.mathis-fumel.fr` (Mathis,
2026-12-12). In the zone of `mathis-fumel.fr`:

| Name | Type | Value | Why |
|---|---|---|---|
| `api.souffle` | A | the VPS's IPv4 | Caddy and its certificate |
| `api.souffle` | AAAA | the VPS's IPv6, only if it has one | a wrong AAAA makes the certificate fail |
| `souffle` | TXT | `v=spf1 include:<Brevo's SPF domain> ~all` | SPF: Brevo may send for this name |
| DKIM name given by Brevo (under `souffle`) | TXT or CNAME | the key Brevo gives | DKIM: the e-mails are signed |
| `_dmarc.souffle` | TXT | `v=DMARC1; p=none; rua=mailto:<Mathis's address>` | DMARC: reports first, then `p=quarantine` once the reports are clean |
| `souffle` | TXT | the `brevo-code:…` Brevo gives | proves the domain to Brevo |

The exact SPF include, DKIM name and verification code are the ones Brevo shows when `souffle.mathis-fumel.fr` is
added as a sender domain (to copy from the Brevo console, not from here). SPF is not inherited: the root domain's
record does not cover `souffle`. Brevo shows the domain as authenticated before the first deploy.

## First deploy

1. Install Docker Engine and its compose plugin; clone the repo to `/opt/souffle`.
2. Write the key files and `.env` as above.
3. Start: `docker compose --profile vps up -d --build`.
4. Check: `curl -i https://api.souffle.mathis-fumel.fr/health` answers `200 ok` with a valid certificate (Caddy gets it on the
   first request; `docker compose logs caddy` if not).
5. Install the nightly backup (below) and run it once by hand.
6. Set the spend limits at the providers (below).

## Update

```sh
git pull
sed -i "s/^SOUFFLE_API_TAG=.*/SOUFFLE_API_TAG=$(git rev-parse --short HEAD)/" .env
docker compose --profile vps up -d --build
docker compose logs --tail 50 api      # "listening", no migration error
curl -i https://api.souffle.mathis-fumel.fr/health
```

Each update builds an image tagged with its commit, so the previous one stays available for a rollback. Changing
only `.env` (allowances, admin list, rate) needs `docker compose --profile vps up -d api`, no build.

## Rollback: fix forward

Migrations are never reverted: a bad migration is corrected by a new one. The previous image starts on the newer
schema (unknown migrations are ignored), so rolling back the code is:

```sh
sed -i "s/^SOUFFLE_API_TAG=.*/SOUFFLE_API_TAG=<previous hash>/" .env
docker compose --profile vps up -d api
```

`docker image ls souffle-api` lists the tags still on the VPS. Then fix on a branch and deploy the fix. A dump
restore is never a rollback: it loses everything since the night before.

## Backups

`backup.sh` writes `pg_dump -Fc` to `SOUFFLE_BACKUP_DIR` (default `/var/backups/souffle`, files `chmod 600`),
checks the dump is readable, then removes dumps older than `SOUFFLE_BACKUP_KEEP_DAYS` (14). A failed night removes
nothing. Cron (root):

```
15 3 * * * /opt/souffle/server/deploy/backup.sh >> /var/log/souffle-backup.log 2>&1
```

The copy off the VPS is still to choose (Mathis): until then a lost VPS loses the database.

## Restore

Check a dump first, without touching the live database: `./restore-check.sh /var/backups/souffle/<file>.dump`
restores it into a throwaway Postgres container and compares the `accounts` and `usage_events` counts with the
live database (run it right after a backup, otherwise new rows make it fail). Tested locally on 2026-12-12.

Disaster only (the database is lost or corrupt), it replaces the live data with the dump:

```sh
docker compose stop api
docker compose exec -T postgres pg_restore -U souffle -d souffle --clean --if-exists --no-owner < <file>.dump
docker compose --profile vps up -d api
```

Everything since the dump is lost: accounts created that day must sign in again.

## Spend limits at the providers

The quotas bound one account; the provider limits bound the bill if something goes wrong. Worst case of one trial
at the default allowances: about 30 $ (15 days × (0.22 $ of dictation + 2 × 0.66 $ of meetings + 0.50 $ of text)),
of which 23.10 $ at ElevenLabs and 7.50 $ at Anthropic. On top of the text budget, an account can push at most 2
calls past it per day; with the 512 KB body limit, about 1.70 $ a day (4.85 $ at most for text crafted to cost one
token per byte).

- **Anthropic**: a monthly spend limit on the workspace whose key the server uses (Console, workspace limits; the
  exact menu is to verify in the console). Suggested: 7.50 $ × the trials expected in the month, plus a margin. The
  margin is what the 2 calls past the budget allow: about 25 $ per trial (15 × 1.70 $), at most 73 $, for an
  account that sends maximal requests on purpose every day; nothing for normal use.
- **ElevenLabs**: a usage alert on the account (the setting's place is to verify in the console). Suggested:
  23.10 $ × the trials expected in the month.

Write the values chosen here, with the date:

| Provider | Limit or alert | Set on |
|---|---|---|
| Anthropic | | |
| ElevenLabs | | |

## Numbers for us

`GET /v1/admin/stats?from=YYYY-MM-DD&to=YYYY-MM-DD` (Europe/Paris days, both included, at most 366) answers an
account listed in `SOUFFLE_ADMIN_EMAILS`. A session from the command line:

```sh
api=https://api.souffle.mathis-fumel.fr; v='x-souffle-version: 0.2.0'
curl -s -X POST $api/v1/auth/link -H "$v" -H 'content-type: application/json' -d '{"email":"<admin address>"}'
# the e-mail gives a 6-digit code
curl -s -X POST $api/v1/auth/session -H "$v" -H 'content-type: application/json' \
  -d '{"email":"<admin address>","code":"<code>","device_name":"terminal","app_version":"0.2.0"}'
# → {"session":"…"}; then:
curl -s "$api/v1/admin/stats?from=2026-12-01&to=2026-12-31" -H "$v" -H 'authorization: Bearer <session>'
```

`x-souffle-version` must be at least `SOUFFLE_MIN_APP_VERSION`. Sign the terminal out after:
`curl -X DELETE $api/v1/session -H "$v" -H 'authorization: Bearer <session>'`.

## Changing domain later

The app calls one base URL, `SouffleAPIRequest.releaseBaseURL` in the app: keep it the only place the address is
written. To move to a dedicated domain:

1. DNS of the new domain as above (API name, then SPF, DKIM, DMARC for the sending name, authenticated at Brevo).
2. Serve both names: `SOUFFLE_DOMAIN=api.<new>, api.souffle.mathis-fumel.fr` in `.env` (Caddy takes a list and gets
   a certificate for each, checked with `caddy adapt` on 2026-12-12), then `docker compose --profile vps up -d caddy`.
3. Point the server at the new name: `SOUFFLE_PUBLIC_URL` (links in the e-mails) and `SOUFFLE_MAIL_FROM`, then
   `docker compose --profile vps up -d api`.
4. Release an app whose `releaseBaseURL` is the new name.
5. Keep the old name in `SOUFFLE_DOMAIN` as long as app versions call it: raise `SOUFFLE_MIN_APP_VERSION` to the
   first version on the new name, wait until the old versions have updated, then remove the old name and its
   records.

## Logs

`docker compose logs -f api`: one line per request (method, route, status, duration, account id), never an
address, a token or a text. Caddy keeps no access log on purpose (sign-in links carry their token).
