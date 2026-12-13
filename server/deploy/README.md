# Running Souffle's API on the VPS

Three containers run from `server/deploy/` with Docker Compose: `postgres`, `api` (applies its migrations at start)
and `caddy` (TLS, the only public entry). `compose.yaml` alone is the local run; on the VPS `.env` adds
`compose.vps.yaml` to it, so every command below is a plain `docker compose …` from that folder.

| What | Where on the VPS |
|---|---|
| The clone | `/opt/souffle`; commands run in `/opt/souffle/server/deploy`, as root |
| Secrets, one file each | `/etc/souffle/secrets/`, each mounted only in the container that reads it |
| Settings, no secret | `server/deploy/.env`, untracked |
| Dumps | `/var/backups/souffle/` |
| Backup log | `journalctl -t souffle-backup` |

# First install

In this order: the DNS and Brevo take time to spread, the rest is about an hour. Each step says how to check it and
how to go back. Steps 1 to 3 happen in consoles, 4 to 10 on the VPS.

## 1. DNS of the API

In the zone of `mathis-fumel.fr`:

| Name | Type | Value |
|---|---|---|
| `api.souffle` | A | the VPS's IPv4 |

No AAAA to start: Docker hands IPv6 visitors to Caddy under one internal address, so they would all share one per-IP
sign-in limit (20 links an hour), and a wrong AAAA makes the certificate fail. IPv6-only networks reach an IPv4 server
through their operator. To add it later: `enable_ipv6: true` on the compose network, then the AAAA (not tested).

- **Check**: `dig +short A api.souffle.mathis-fumel.fr` gives the VPS's address, and the AAAA query gives nothing.
- **Back**: delete the record.

## 2. Brevo: sending domain, then its key

In Brevo, add `souffle.mathis-fumel.fr` as a sender domain: it shows the records to create. **Brevo's console is right
where it differs from this table.** In the same DNS zone:

| Name | Type | Value | Why |
|---|---|---|---|
| `souffle` | TXT | the `brevo-code:…` Brevo gives | proves the domain to Brevo |
| DKIM name(s) given by Brevo, under `souffle` | TXT or CNAME | the value Brevo gives | DKIM: the e-mails are signed |
| `souffle` | TXT | `v=spf1 include:<Brevo's SPF domain> ~all` | SPF: Brevo may send for this name; the root domain's record does not cover it. One `v=spf1` record per name |
| `_dmarc.souffle` | TXT | `v=DMARC1; p=none; rua=mailto:<address>` | DMARC: reports first, `p=quarantine` once they are clean. The address is on `mathis-fumel.fr`, or the one Brevo asks for: another domain must authorise the reports |

Then create a sender on that domain (`bonjour@souffle.mathis-fumel.fr` for instance) and an API key. If Brevo
restricts its API to known IP addresses, allow the VPS's.

- **Check**: `dig +short TXT souffle.mathis-fumel.fr`, `dig +short TXT _dmarc.souffle.mathis-fumel.fr`; Brevo shows the
  domain as authenticated.
- **Back**: delete the key in Brevo, then the records.

## 3. ElevenLabs and Anthropic: a key each, and its cap

Create one key per provider, used by this server only, and set the limits **before** the key is on the VPS: see « Spend
limits at the providers » below, and fill its table.

- **Check**: the limit shows in each console.
- **Back**: delete the key; dictations then answer `upstream_unavailable`, and own keys still work in the app.

## 4. The VPS itself

```sh
. /etc/os-release; echo "$PRETTY_NAME"; free -h; df -h /; ss -ltnp | grep -E ':(80|443) '
```

Debian or Ubuntu, nothing listening on 80 and 443 (the last command prints nothing). The image is compiled here: below
4 GB of RAM, add swap first (`fallocate -l 4G /swapfile && chmod 600 /swapfile && mkswap /swapfile && swapon /swapfile`),
and keep 10 GB of disk free.

```sh
apt-get update && apt-get install -y ca-certificates curl git openssl cron
curl -fsSL https://get.docker.com | sh
systemctl enable --now docker cron
```

Ports: 80 and 443 in TCP, 443 in UDP (HTTP/3) and SSH, in OVH's network firewall if it is on. Docker opens its published
ports past `ufw`; only Caddy publishes any.

- **Check**: `docker compose version` answers 2.24 or later (`compose.vps.yaml` needs `!reset`).
- **Back**: `apt-get purge docker-ce docker-ce-cli containerd.io docker-compose-plugin`.

## 5. The code

The repo is private: the VPS gets its own read-only key.

```sh
ssh-keygen -t ed25519 -N '' -f /root/.ssh/souffle_deploy -C souffle-vps
cat /root/.ssh/souffle_deploy.pub      # GitHub › repo › Settings › Deploy keys, without write access
git clone -c core.sshCommand='ssh -i /root/.ssh/souffle_deploy' git@github.com:Cr0wer35/souffle.git /opt/souffle
cd /opt/souffle/server/deploy
```

- **Check**: `git -C /opt/souffle log -1` shows the last commit of `main`.
- **Back**: delete the deploy key on GitHub and `/opt/souffle`.

## 6. The secrets

Run **once**, before the first start: the database keeps the password it was created with. The keys are typed, not
shown, and stay out of the shell history. The owners matter: the api runs as uid 10001 and Postgres as 999, and a file
they cannot read stops them.

```sh
install -d -m 700 /etc/souffle/secrets && cd /etc/souffle/secrets
secret() { install -m 400 -o "$2" -g "$2" /dev/stdin "$1"; } # secret <file> <uid>
password="$(openssl rand -hex 32)"
printf %s "$password" | secret postgres.password 999
printf 'postgres://souffle:%s@postgres:5432/souffle' "$password" | secret database.url 10001
unset password
for name in brevo elevenlabs anthropic; do
  read -rsp "$name key: " key; echo
  printf %s "$key" | secret "$name.key" 10001
done; unset key
cd /opt/souffle/server/deploy
```

- **Check**: `ls -ln /etc/souffle/secrets` lists five files in `-r--------`, `postgres.password` owned by 999, the others
  by 10001, none empty.
- **Back**: to change one provider's key later:

```sh
read -rsp 'new key: ' key; echo
printf %s "$key" | install -m 400 -o 10001 -g 10001 /dev/stdin /etc/souffle/secrets/<name>.key; unset key
docker compose up -d --force-recreate --wait api
```

## 7. The settings

```sh
cat > .env <<EOF
COMPOSE_FILE=compose.yaml:compose.vps.yaml
SOUFFLE_API_TAG=$(git rev-parse --short HEAD)
SOUFFLE_DOMAIN=api.souffle.mathis-fumel.fr
SOUFFLE_PUBLIC_URL=https://api.souffle.mathis-fumel.fr
SOUFFLE_MAIL_FROM=<the sender created in step 2>
SOUFFLE_ADMIN_EMAILS=<your address>
SOUFFLE_EUR_PER_USD=<today's rate>
EOF
chmod 600 .env
```

Optional, with their defaults: `SOUFFLE_DAILY_DICTATION_MINUTES=60`, `SOUFFLE_DAILY_MEETING_MINUTES=180`,
`SOUFFLE_DAILY_TEXT_MICRODOLLARS=500000`, `SOUFFLE_BACKUP_DIR=/var/backups/souffle`, `SOUFFLE_BACKUP_KEEP_DAYS=14`, and
`SOUFFLE_BACKUP_REMOTE` (step 10). After a change: `docker compose up -d --wait`.

- **Check**: `docker compose config --quiet` prints nothing; it names a missing setting otherwise.
- **Back**: run the block again, it replaces the file.

## 8. Start

```sh
docker compose up -d --build --wait
```

Compiling takes several minutes the first time. Caddy then asks for its certificate.

- **Check**:
  - `docker compose ps`: three services `healthy`; only caddy publishes ports, 80 and 443.
  - `curl -i https://api.souffle.mathis-fumel.fr/health`: `200` and `ok`, without a certificate warning.
  - From the Mac, `nc -vz -w 3 <VPS address> 5432` and the same on 8080 fail.
- **If not**: `docker compose logs --tail 50 api` (a setting or a file it cannot read is named there), or
  `docker compose logs caddy` (a certificate refused: DNS or port 80).
- **Back**: `docker compose down` stops everything and keeps the data. `docker compose down -v` also deletes the
  database: only before the first real account.

## 9. First sign-in, then your account without limits

Follow « Numbers for us » below up to the statistics: the e-mail arriving proves Brevo, the statistics prove the admin
list. In the received message, the headers show `spf=pass`, `dkim=pass` and `dmarc=pass`. Then:

```sh
docker compose exec postgres psql -U souffle -d souffle \
  -c "UPDATE accounts SET plan = 'friend' WHERE email = '<your address>'"
```

- **Check**: it answers `UPDATE 1`.
- **Back**: the same with `plan = 'trial'`.

## 10. The nightly backup, here and off the VPS

```sh
cat > /etc/cron.d/souffle-backup <<'EOF'
15 3 * * * root systemd-cat -t souffle-backup /opt/souffle/server/deploy/backup.sh
EOF
./backup.sh && ./restore-check.sh "$(ls -t /var/backups/souffle/*.dump | head -1)"
```

- **Check**: `backup written: …`, then `accounts: restored N, live N` with the same number twice. The next morning,
  `journalctl -t souffle-backup --since yesterday` shows the night's dump.
- **Back**: `rm /etc/cron.d/souffle-backup`.

**Off the VPS, to be chosen by Mathis.** Until then every run logs `WARNING: NO COPY OFF THE VPS`: a lost VPS loses
every account. The target is any [rclone](https://rclone.org) remote (S3-compatible storage, SFTP…), on another
provider or at least another site. The dumps hold the accounts' e-mails: put an rclone `crypt` remote over the storage,
and keep its passwords somewhere else than on the VPS, or the copies cannot be read the day it is lost.

```sh
apt-get install -y rclone
rclone config                          # the storage, then a `crypt` remote over it, say `souffle-backups`
echo 'SOUFFLE_BACKUP_REMOTE=souffle-backups:' >> .env
./backup.sh && rclone ls souffle-backups:
```

- **Check**: `copied off the VPS: …`, and the dump is listed.
- **Back**: remove the line from `.env`.

Only then does the app's `SouffleAPIRequest.releaseBaseURL` move to this server.

# Running it

## Update

```sh
cd /opt/souffle/server/deploy
./backup.sh
git pull --ff-only
sed -i "s/^SOUFFLE_API_TAG=.*/SOUFFLE_API_TAG=$(git rev-parse --short HEAD)/" .env
docker compose up -d --build --wait
curl -i https://api.souffle.mathis-fumel.fr/health
```

Each update builds an image tagged with its commit, so the previous one stays available for a rollback; the api is away
for a few seconds. Once a month, `docker compose pull postgres caddy && docker compose up -d --wait` takes their
security fixes, and `docker image rm souffle-api:<old hash>` then `docker builder prune` free the disk.

## Rollback: fix forward

Migrations are never reverted: a bad migration is corrected by a new one. The previous image starts on the newer
schema (unknown migrations are ignored), so rolling back the code is:

```sh
docker image ls souffle-api            # the tags still on the VPS
sed -i "s/^SOUFFLE_API_TAG=.*/SOUFFLE_API_TAG=<previous hash>/" .env
docker compose up -d --no-build --wait api
```

`--no-build` matters: without it a missing tag would be rebuilt from the current code. Then fix on a branch and deploy
the fix. A dump restore is never a rollback: it loses everything since the night before.

## Backups

`backup.sh` writes `pg_dump -Fc` (files `chmod 600`), checks that the dump is readable, removes the dumps at least
`SOUFFLE_BACKUP_KEEP_DAYS` days old, then copies the new one to `SOUFFLE_BACKUP_REMOTE` and removes the old ones there
too. A failed night removes nothing and logs `ERROR: backup failed`; a failed copy does the same but keeps the local
dump. Nobody is alerted: look at `journalctl -t souffle-backup` from time to time.

`restore-check.sh <dump>` restores a dump into a throwaway Postgres container and compares the `accounts` and
`usage_events` counts with the live database, which it only reads. Run it right after a backup: a new row makes it fail.

`test.sh` proves the three scripts on a throwaway stack of its own, on any machine with Docker.

## Restore

Disaster only (the database is lost or corrupt): everything since the dump is lost, and the accounts created since must
sign in again.

```sh
./restore.sh /var/backups/souffle/<file>.dump
```

The dump is first restored beside the live database, then swapped with it while the api is stopped: a dump that does
not restore changes nothing. The previous database stays, under the name the script prints. Check the service, then
drop it with the command it prints: it holds personal data.

To go back to the previous database instead:

```sh
docker compose stop api
docker compose exec postgres psql -U souffle -d postgres --single-transaction \
  -c 'ALTER DATABASE souffle RENAME TO souffle_restored' -c 'ALTER DATABASE <previous> RENAME TO souffle'
docker compose up -d --no-build --wait api
```

If Postgres itself no longer starts, set its volume aside first (`docker compose down`, then copy and remove
`souffle_postgres-data`), start again with `docker compose up -d --wait`, and restore.

On a new VPS: steps 1 and 4 to 8 above, with new secrets, then
`rclone copy souffle-backups:<file>.dump /var/backups/souffle/` and `./restore.sh`.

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
   a certificate for each, checked with `caddy adapt` on 2026-12-12), then `docker compose up -d --wait caddy`.
3. Point the server at the new name: `SOUFFLE_PUBLIC_URL` (links in the e-mails) and `SOUFFLE_MAIL_FROM`, then
   `docker compose up -d --wait api`.
4. Release an app whose `releaseBaseURL` is the new name.
5. Keep the old name in `SOUFFLE_DOMAIN` as long as app versions call it: raise `SOUFFLE_MIN_APP_VERSION` to the
   first version on the new name, wait until the old versions have updated, then remove the old name and its
   records.

## Logs

`docker compose logs -f api`: one line per request (method, route, status, duration, account id), never an
address, a token or a text. Caddy keeps no access log on purpose (sign-in links carry their token).
