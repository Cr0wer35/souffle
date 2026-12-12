# Running Souffle's API on the VPS

Everything runs from `server/deploy/` with Docker Compose: `postgres`, `api` and, with `--profile vps`, `caddy`
(TLS and the only public entry). The api applies its migrations at start. Commands below run in
`/opt/souffle/server/deploy` (the clone's path is up to you; keep it in the cron line).

## What Mathis provides, and where it goes

| What | Where |
|---|---|
| Domain pointing at the VPS (A/AAAA records), ports 80 and 443 open | DNS, firewall |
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
SOUFFLE_DOMAIN=api.<domain>
SOUFFLE_PUBLIC_URL=https://api.<domain>
SOUFFLE_TRUST_FORWARDED_FOR=true            # only because Caddy is in front
POSTGRES_PASSWORD=<long random value>        # openssl rand -hex 32
SOUFFLE_MAILER=brevo
SOUFFLE_MAIL_FROM=<sender verified at Brevo>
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

## First deploy

1. Install Docker Engine and its compose plugin; clone the repo to `/opt/souffle`.
2. Write the key files and `.env` as above.
3. Start: `docker compose --profile vps up -d --build`.
4. Check: `curl -i https://api.<domain>/health` answers `200 ok` with a valid certificate (Caddy gets it on the
   first request; `docker compose logs caddy` if not).
5. Install the nightly backup (below) and run it once by hand.
6. Set the spend limits at the providers (below).

## Update

```sh
git pull
sed -i "s/^SOUFFLE_API_TAG=.*/SOUFFLE_API_TAG=$(git rev-parse --short HEAD)/" .env
docker compose --profile vps up -d --build
docker compose logs --tail 50 api      # "listening", no migration error
curl -i https://api.<domain>/health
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
calls past it per day (about 4.60 $ each day in the extreme case of maximal requests).

- **Anthropic**: a monthly spend limit on the workspace whose key the server uses (Console, workspace limits; the
  exact menu is to verify in the console). Suggested: 7.50 $ × the trials expected in the month, plus a margin. The
  margin is what the 2 calls past the budget allow: about 70 $ per trial (15 × 4.60 $) for an account that sends
  maximal requests on purpose every day, nothing for normal use.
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
api=https://api.<domain>; v='x-souffle-version: 0.2.0'
curl -s -X POST $api/v1/auth/link -H "$v" -H 'content-type: application/json' -d '{"email":"<admin address>"}'
# the e-mail gives a 6-digit code
curl -s -X POST $api/v1/auth/session -H "$v" -H 'content-type: application/json' \
  -d '{"email":"<admin address>","code":"<code>","device_name":"terminal","app_version":"0.2.0"}'
# → {"session":"…"}; then:
curl -s "$api/v1/admin/stats?from=2026-12-01&to=2026-12-31" -H "$v" -H 'authorization: Bearer <session>'
```

`x-souffle-version` must be at least `SOUFFLE_MIN_APP_VERSION`. Sign the terminal out after:
`curl -X DELETE $api/v1/session -H "$v" -H 'authorization: Bearer <session>'`.

## Logs

`docker compose logs -f api`: one line per request (method, route, status, duration, account id), never an
address, a token or a text. Caddy keeps no access log on purpose (sign-in links carry their token).
