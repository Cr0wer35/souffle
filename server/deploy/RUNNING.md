# Running Souffle's API

After the [first install](README.md), which also says where everything is and what `<domain>` means. As root (`sudo -i`),
from `/opt/souffle/server/deploy`.

## Update

```sh
cd /opt/souffle/server/deploy
./backup.sh &&
  git checkout HEAD -- Caddyfile &&
  git pull --ff-only &&
  sed -i "s/^SOUFFLE_API_TAG=.*/SOUFFLE_API_TAG=$(git rev-parse --short HEAD)/" .env &&
  docker compose up -d --build --wait &&
  docker compose up -d --force-recreate --no-deps --wait caddy &&
  curl -i https://api.<domain>/health
```

It stops at the first command that fails: without the pull, the rest would deploy the old code again. The `checkout`
drops a `Caddyfile` put back by hand during a rollback, which would block the pull.

The second `up` applies the `Caddyfile`: Compose does not see that a mounted file changed, and Caddy would keep the old
one. `docker compose exec caddy cat /etc/caddy/Caddyfile` shows the one in use.

Each update builds an image tagged with its commit, so the previous one stays available for a rollback; the api is away
for a few seconds. It first answers and counts the text calls already sent, which are billed either way: up to three
minutes if meeting notes are being written. Once a month, `docker compose pull postgres caddy && docker compose up -d
--wait` takes their security fixes, and `docker image rm souffle-api:<old hash>` then `docker builder prune` free the
disk.

## Rollback: fix forward

Migrations are never reverted: a bad migration is corrected by a new one. The previous image starts on the newer
schema (unknown migrations are ignored), so rolling back the code is:

```sh
docker image ls souffle-api            # the tags still on the VPS
sed -i "s/^SOUFFLE_API_TAG=.*/SOUFFLE_API_TAG=<previous hash>/" .env
docker compose up -d --no-build --wait api
```

`--no-build` matters: without it a missing tag would be rebuilt from the current code. If the `Caddyfile` is what
broke: `git checkout <previous hash> -- Caddyfile`, then the second `up` of « Update ». Then fix on a branch and deploy
the fix. A dump restore is never a rollback: it loses everything since the night before.

## Support

`support.sh` acts on one account, as root on the VPS. No HTTP route can do any of this. Every change asks for a reason and
leaves a row in `admin_actions`, with who did it.

```sh
./support.sh find camille                                   # accounts whose address holds this, and what was done
./support.sh extend <address> 7 "problème de micro"         # 7 more days of trial
./support.sh free <address> 60 "testeuse"                   # wide limits for 60 days; 0 ends them now
./support.sh block <address> "partage de compte"            # account_blocked at the next call
./support.sh unblock <address> "erreur de notre part"
./support.sh block <id>                                     # a deleted account, by the id that costs shows
./support.sh costs 2026-12-14                               # the 20 most expensive accounts of a day
```

Blocking somebody who pays does not stop their subscription: cancel it in Stripe's dashboard, and give the money back there.

A reason is read by whoever looks the account up, and by the person if they ask for their data: no judgement, no secret.

`costs` shows `dollars`, which believes the seconds the app reported, and `counted`, which does not (« What it can cost » in
README.md). An honest dictation counts about ten times its dollars, being shorter than the two minutes every one counts
for; `counted` near the day's worst case with `dollars` at zero is an app that lies.

## What a deleted account leaves

`DELETE /v1/me` (« Supprimer mon compte » in the app) removes the address, the sessions, the pending links and the support
actions at once, after cancelling its subscription at Stripe. Four things stay, and the privacy notice says so ([draft](../../docs/privacy-notice.md)):

| What stays | Why | Until |
|---|---|---|
| `trial_history`: a fingerprint of the address (HMAC-SHA-256 with `trial-history.key`, which is not in the database), the end of the trial, the date of a block if there was one, and the account's random id | Otherwise deleting an account and signing in again would give a new trial, or lift a block | No end yet: to be decided with the privacy notice |
| The random id on the calls of the last seven days | Otherwise the week of the free part would start again | The nightly purge, eight days at most |
| `customers`: Stripe's id for who went to the payment page, the account's random id, and the date of a lifetime payment | What was bought for life is found again; the invoices are kept at Stripe, as the law asks | No end yet: to be decided with the privacy notice |
| The address in the dumps made before | A dump is never edited | The dumps' own end: `SOUFFLE_BACKUP_KEEP_DAYS`, 14 days |

The calls themselves stay without any id, for the totals. After a restore, the accounts deleted since the dump are back:
delete them again.

## Backups

`backup.sh` writes `pg_dump -Fc` (files `chmod 600`), reads it back in full, copies it to `SOUFFLE_BACKUP_REMOTE`, then
removes the old dumps on both sides. A failed backup or a failed copy removes nothing, logs `ERROR: backup failed` and
e-mails the admins (`alert.sh`, through Brevo); a failed copy keeps the new local dump. What no e-mail can tell is a
backup that never started (VPS stopped, cron gone): look at `journalctl -t souffle-backup` from time to time.

A dump is removed when it is both older than `SOUFFLE_BACKUP_KEEP_DAYS` days and not among the 14 newest: two weeks
without backups, or a rebuilt and still empty server, do not cost the last real dumps at the first good night. Each
run counts, so an empty server left running pushes them out after 14 backups: restore before step 10. Only files named
`souffle-<date>.dump` at the top of the folder or of the remote are removed; to keep a dump for good, put it in a
subfolder or rename it.

`restore-check.sh <dump>` restores a dump into a throwaway Postgres container and compares the `accounts` and
`usage_events` counts with the live database, which it only reads. Run it right after a backup: a new row makes it fail.

`test.sh` proves these scripts, `support.sh` and the Caddy setup on a throwaway copy of this configuration, on any machine with
Docker.

## Restore

Disaster only (the database is lost or corrupt): everything since the dump is lost, and the accounts created since must
sign in again.

```sh
./restore.sh /var/backups/souffle/<file>.dump
```

The dump is first restored beside the live database, then swapped with it while the api is stopped: a dump that does
not restore changes nothing. The script prints `restored: N accounts` and the name of the previous database as soon as
they are swapped: from that line on the dump is live, even if the api then fails to start (it says so, and exits with an
error). The previous database stays. Check the service, then
drop it with the command it prints: it holds personal data.

To go back to the previous database instead:

```sh
docker compose stop api
docker compose exec postgres psql -U souffle -d postgres --single-transaction \
  -c 'ALTER DATABASE souffle RENAME TO souffle_restored' -c 'ALTER DATABASE <previous> RENAME TO souffle'
docker compose up -d --no-build --wait api
```

### If Postgres itself no longer starts

Once only, set its volume aside, as a copy:

```sh
aside="souffle_postgres-aside-$(date -u +%Y%m%d%H%M%S)"
docker compose down
docker run --rm -v souffle_postgres-data:/from:ro -v "$aside:/to" postgres:17 cp -a /from/. /to/ &&
  docker volume rm souffle_postgres-data && echo "set aside as $aside"
```

The volume is removed only if the copy succeeded; a full disk stops there. The name is dated: run again by mistake, it
never writes over the first copy. Then restore into a new volume, as many times as it takes (wrong file name, bad dump);
the server opens only after a restore that worked:

```sh
./restore.sh /var/backups/souffle/<file>.dump && docker compose up -d --wait
```

Once the service is checked, `docker volume ls -q -f name=souffle_postgres-aside` gives the copies to remove with
`docker volume rm`: they hold personal data.

### On a new VPS

The accounts come back **before** anyone can reach the server and **before** any backup runs: an empty database must
never be served, nor copied over the real dumps. You need the storage's access and the `crypt` passwords kept off the
VPS.

1. Steps 4 to 7 of the [first install](README.md), with new secrets, except one: `trial-history.key` comes back from the
   password manager, or every deleted account may start a new trial. In step 7, leave `SOUFFLE_BACKUP_REMOTE` out. If Brevo restricts
   its API to known addresses, allow the new one. Neither step 8 nor the DNS yet.
2. rclone, with the same storage and the same `crypt` passwords, to read only for now:

   ```sh
   apt-get install -y rclone
   rclone config                          # same remotes as step 10
   rclone lsl souffle-backups:            # the sizes tell a real dump from an empty one (about 10 KB)
   ```

3. The newest real dump, then the database from it. The api needs its image first:

   ```sh
   install -d -m 700 /var/backups/souffle
   rclone copy souffle-backups:<file>.dump /var/backups/souffle/
   docker compose build api
   ./restore.sh /var/backups/souffle/<file>.dump
   ```

   **Check**: `restored: N accounts`, with the N you expect.
4. Open the server: `docker compose up -d --wait`, then the A record of step 1 to the new address, then the checks of
   step 8. Caddy asks for its certificate again until the DNS has spread.
5. Backups again: the whole of step 10, rclone being configured already. **Check**: `copied off the VPS: …`, and the
   old dumps still listed by `rclone lsl souffle-backups:`.
6. At Brevo, ElevenLabs and Anthropic, delete the keys of the lost server.

## Numbers for us

`GET /v1/admin/stats?from=YYYY-MM-DD&to=YYYY-MM-DD` (Europe/Paris days, both included, at most 366) answers an
account listed in `SOUFFLE_ADMIN_EMAILS`. A session from the command line:

```sh
api='https://api.<domain>'; v='x-souffle-version: 0.2.0'
curl -s -X POST "$api/v1/auth/link" -H "$v" -H 'content-type: application/json' -d '{"email":"<admin address>"}'
# → {"request_id":"…"}, and the e-mail gives a 6-digit code
curl -s -X POST $api/v1/auth/session -H "$v" -H 'content-type: application/json' \
  -d '{"request_id":"<request_id>","code":"<code>","device_name":"terminal","app_version":"0.2.0"}'
# → {"session":"…"}; then:
curl -s "$api/v1/admin/stats?from=2026-12-01&to=2026-12-31" -H "$v" -H 'authorization: Bearer <session>'
```

`x-souffle-version` must be at least `SOUFFLE_MIN_APP_VERSION`. Sign the terminal out after:
`curl -X DELETE $api/v1/session -H "$v" -H 'authorization: Bearer <session>'`.

## Changing domain later

The app calls one base URL, `SouffleAPIRequest.releaseBaseURL` in the app: keep it the only place the address is
written. From `<domain>` to `<new>`:

1. DNS of `<new>` as in steps 1 and 2 of the install (API name, then SPF, DKIM, DMARC, authenticated at Brevo).
2. Serve both names: `SOUFFLE_DOMAIN=api.<new>, api.<domain>` in `.env` (Caddy takes a list and gets a certificate for
   each, checked with `caddy adapt` on 2026-12-12), then `docker compose up -d --wait caddy`.
3. Point the server at the new name: `SOUFFLE_PUBLIC_URL` (links in the e-mails) and `SOUFFLE_MAIL_FROM`, then
   `docker compose up -d --wait api`.
4. Release an app whose `releaseBaseURL` is the new name.
5. Keep the old name in `SOUFFLE_DOMAIN` as long as app versions call it: raise `SOUFFLE_MIN_APP_VERSION` to the
   first version on the new name, wait until the old versions have updated, then remove the old name and its
   records.

## Logs

`docker compose logs -f api`: one line per request (method, route, status, duration, account id), never an
address, a token or a text. Caddy keeps no access log on purpose (sign-in links carry their token). It still logs the
requests it could not pass to the api, with their path but neither query nor headers, and everything about certificates.
