# Running Souffle's API on the VPS

On a VPS that already runs Coolify (the beta's), follow [COOLIFY.md](COOLIFY.md) instead: its proxy serves the site, and
`ship.sh` sends the image from the Mac.

Four containers run from `server/deploy/` with Docker Compose: `postgres`, `souffle-migrate` (`postgres:17`, once at
each start: `migrate.sh` applies the SQL files of `server/migrations` with psql, as the role that owns the schema,
then it ends; nothing of the api's image runs there), `souffle-api` (which starts only once they are applied, and
never migrates) and `caddy` (TLS, the only public entry). On the VPS the migrations sit beside this folder, in
`/opt/souffle/migrations`, as in the repository. `compose.yaml` alone is the local run; on the VPS `.env` adds
`compose.vps.yaml` to it, so every command below is a plain `docker compose …` from that folder.

**`<domain>` is the product's domain**, everywhere below: the API answers on `api.<domain>` and the e-mails come from
`<domain>`. This file installs the server and says what it can cost; [RUNNING.md](RUNNING.md) is for afterwards: update,
rollback, support, backups, restore.

| What | Where on the VPS |
|---|---|
| The clone | `/opt/souffle`; commands run in `/opt/souffle/server/deploy`, as root |
| Secrets, one file each | `/etc/souffle/secrets/`, each mounted only in the container that reads it |
| Settings, no secret | `server/deploy/.env`, untracked |
| Dumps | `/var/backups/souffle/`, on Souffle's own disk where `deploy/vps/install.sh` made one (`deploy/vps/README.md`, « Souffle's own disk ») |
| Backup log | `journalctl -t souffle-backup` |

# First install

In this order: the DNS and Brevo take time to spread, the rest is about an hour. Each step says how to check it and
how to go back. Steps 1 to 3 happen in consoles, 4 to 10 on the VPS. Before anything: `server/` must be on `main`, since
the VPS runs `main`.

## 1. DNS of the API

In the DNS zone of `<domain>` (the names below are relative to it):

| Name | Type | Value |
|---|---|---|
| `api` | A | the VPS's IPv4 |

No AAAA to start: Docker hands IPv6 visitors to Caddy under one internal address, so they would all share one per-IP
sign-in limit (20 links an hour), and a wrong AAAA makes the certificate fail. IPv6-only networks reach an IPv4 server
through their operator. To add it later: `enable_ipv6: true` on the compose network, then the AAAA (not tested).

- **Check**: `dig +short A api.<domain>` gives the VPS's address, and the AAAA query gives nothing.
- **Back**: delete the record.

## 2. Brevo: sending domain, then its key

In Brevo, add `<domain>` as a sender domain: it shows the records to create. **Brevo's console is right
where it differs from this table.** In the same DNS zone:

| Name | Type | Value | Why |
|---|---|---|---|
| `@` | TXT | the `brevo-code:…` Brevo gives | proves the domain to Brevo |
| DKIM name(s) given by Brevo | TXT or CNAME | the value Brevo gives | DKIM: the e-mails are signed |
| `@` | TXT | `v=spf1 include:<Brevo's SPF domain> ~all` | SPF: Brevo may send for this name. One `v=spf1` record per name: complete the one that exists |
| `_dmarc` | TXT | `v=DMARC1; p=none; rua=mailto:<address>` | DMARC: reports first, `p=quarantine` once they are clean. The address is on `<domain>`, or the one Brevo asks for: another domain must authorise the reports |

Then create a sender on that domain (`bonjour@<domain>` for instance) and an API key. If Brevo
restricts its API to known IP addresses, allow the VPS's. The free plan sends 300 e-mails a day; the server stops at 280 and tells the admins. On another plan,
raise `SOUFFLE_MAILS_PER_DAY` (step 7).

- **Check**: `dig +short TXT <domain>`, `dig +short TXT _dmarc.<domain>`; Brevo shows the domain as authenticated.
- **Back**: delete the key in Brevo, then the records.

## 3. ElevenLabs and Anthropic: a key each, and its cap

Create one key per provider, used by this server only, and set the limits **before** the key is on the VPS: see « What it can
cost » below, and fill its table.

- **Check**: the limit shows in each console.
- **Back**: delete the key; dictations then answer `upstream_unavailable`, and own keys still work in the app.

## 4. The VPS itself

Everything from here on runs as root, in one shell: `sudo -i` first.

```sh
. /etc/os-release; echo "$PRETTY_NAME"; free -h; df -h /; ss -ltnp | grep -E ':(80|443) '
```

Debian or Ubuntu, nothing listening on 80 and 443 (the last command prints nothing). The image is compiled here: below
4 GB of RAM, add swap first, kept after a reboot; and keep 10 GB of disk free.

```sh
fallocate -l 4G /swapfile && chmod 600 /swapfile && mkswap /swapfile && swapon /swapfile &&
  echo '/swapfile none swap sw 0 0' >> /etc/fstab
```

Then:

```sh
apt-get update && apt-get install -y ca-certificates curl git openssl cron
curl -fsSL https://get.docker.com | sh
systemctl enable --now docker cron
```

Security updates install themselves every night, and restart the VPS at 4:30 when one needs it (the containers come back
alone; the backup runs at 3:15):

```sh
apt-get install -y unattended-upgrades
cat > /etc/apt/apt.conf.d/52souffle <<'EOF'
APT::Periodic::Update-Package-Lists "1";
APT::Periodic::Unattended-Upgrade "1";
Unattended-Upgrade::Automatic-Reboot "true";
Unattended-Upgrade::Automatic-Reboot-Time "04:30";
EOF
```

They cover the system, neither Docker nor the images: see « Update » in RUNNING.md.

Ports: 80 and 443 in TCP, 443 in UDP (HTTP/3) and SSH, in OVH's network firewall if it is on. Docker opens its published
ports past `ufw`; only Caddy publishes any.

- **Check**: `docker compose version` answers 2.24 or later (`compose.vps.yaml` needs `!reset`);
  `unattended-upgrade --dry-run` ends without an error, and `apt-config dump | grep Automatic-Reboot` shows the two lines.
- **Back**: `rm /etc/apt/apt.conf.d/52souffle`; `apt-get purge docker-ce docker-ce-cli containerd.io docker-compose-plugin`.

## 5. The code

The repository is public: the VPS reads it without a key.

```sh
git clone https://github.com/Cr0wer35/souffle.git /opt/souffle
cd /opt/souffle/server/deploy
```

- **Check**: the `cd` works (otherwise `server/` is not on `main` yet), and `git -C /opt/souffle log -1` shows the last
  commit of `main`.
- **Back**: delete `/opt/souffle`.

## 6. The secrets

Run **once**, before the first start: the database keeps the passwords it was created with. The owners matter:
the api runs as uid 10001 and Postgres as 999, and a file they cannot read stops them.

Postgres has three roles, the last two made the first time it starts on an empty volume (`postgres-init.sh`). Its
superuser, `postgres`, whose password only Postgres's container is given: the scripts of this folder reach it from
inside that container, nothing else does. `souffle_owner`, which owns the database `souffle` and every table in it, and
which only the migrations use (the service `souffle-migrate`, once at each start, before the api: git's SQL files
through psql, never a build's code): `owner.password` is its password. And `souffle`, the role the api connects as: it reads and writes the rows
and owns nothing, so that code running in the api's container cannot run a program in Postgres's, change its settings,
change a table, take a right back or close the database. `database.password` is that role's password; `database.url`
holds the same one. Neither of the first two passwords is given to the api's container.

```sh
install -d -m 700 /etc/souffle/secrets
secret() { install -m 400 -o "$2" -g "$2" /dev/stdin "/etc/souffle/secrets/$1"; } # secret <file> <uid>
openssl rand -hex 32 | tr -d '\n' | secret postgres.password 999
password="$(openssl rand -hex 32)"
printf %s "$password" | secret database.password 999
printf 'postgres://souffle:%s@souffle-postgres:5432/souffle' "$password" | secret database.url 10001
unset password
openssl rand -hex 32 | tr -d '\n' | secret owner.password 999
openssl rand -hex 32 | tr -d '\n' | secret trial-history.key 10001
```

`souffle-postgres`, never `postgres`, in `database.url`: it is the name Postgres answers to on the network it shares with
the api alone.

**Copy `trial-history.key` to a password manager now** (`cat` it once): it turns the address of a deleted account into the
fingerprint that stops a second trial. Lost, nobody is locked out, but every deleted account may start a new trial.

Then the three keys, typed one by one, not shown, out of the shell history. Paste this block **alone** and wait for its
first question: anything pasted after it would be read as a key.

```sh
for name in brevo elevenlabs anthropic; do
  read -rsp "$name key: " key; echo
  printf %s "$key" | secret "$name.key" 10001
done; unset key
```

- **Check**: `ls -ln /etc/souffle/secrets` lists eight files in `-r--------`, `postgres.password`,
  `database.password` and `owner.password` owned by 999, the others by 10001, none empty;
  `grep -c @souffle-postgres: /etc/souffle/secrets/database.url` prints `1`. Each key is in its own file:
  `for f in /etc/souffle/secrets/{brevo,elevenlabs,anthropic}.key; do echo "$f: $(head -c 8 "$f")…"; done` shows the first characters each console
  shows for its key.
- **Back**: to change one provider's key later:

```sh
{ read -rsp 'new key: ' key; echo
  printf %s "$key" | install -m 400 -o 10001 -g 10001 /dev/stdin /etc/souffle/secrets/<name>.key; unset key
  docker compose up -d --force-recreate --wait souffle-api; }
```

## 7. The settings

```sh
cat > .env <<EOF
COMPOSE_FILE=compose.yaml:compose.vps.yaml
SOUFFLE_API_TAG=$(git rev-parse --short HEAD)
SOUFFLE_DOMAIN=api.<domain>
SOUFFLE_PUBLIC_URL=https://api.<domain>
SOUFFLE_PROXY_SECRET=$(openssl rand -hex 32)
SOUFFLE_MAIL_FROM=<the sender created in step 2>
SOUFFLE_ADMIN_EMAILS=<the addresses that read the statistics and get the alerts, separated by commas>
SOUFFLE_EUR_PER_USD=<today's rate>
EOF
chmod 600 .env
```

Optional: the allowances, the limits and the shared budgets of `server/AGENTS.md` (« Configuration »), with their defaults,
`SOUFFLE_BACKUP_DIR=/var/backups/souffle`, `SOUFFLE_BACKUP_KEEP_DAYS=14`, and `SOUFFLE_BACKUP_REMOTE` (step 10). After a
change: `docker compose up -d --wait`.

`SOUFFLE_PROXY_SECRET` is drawn here and written nowhere else: Caddy says it to the api on each request, and the api
takes the visitor's address from Caddy with it only. It opens no data; a new one is drawn the same way, then
`docker compose up -d --wait`.

- **Check**: `grep '<' .env; docker compose config --quiet` prints nothing. Otherwise the first shows a `<…>` left to
  fill, the second names a missing setting.
- **Back**: correct the line in `.env`. Running the block again replaces the whole file: after step 10 that would lose
  `SOUFFLE_BACKUP_REMOTE`, and with it the off-VPS copy.

## 8. Start

```sh
docker compose up -d --build --wait
```

Compiling takes several minutes the first time. Caddy then asks for its certificate.

- **Check**:
  - `docker compose ps`: three services `healthy`; only caddy publishes ports, 80 and 443.
  - `docker compose exec postgres psql -U postgres -d postgres -tAc "SELECT rolsuper FROM pg_roles WHERE rolname = 'souffle'"`
    prints `f`: the api's role is not the superuser.
  - `curl -i https://api.<domain>/health`: `200` and `ok`, without a certificate warning. It reads the database: `503`
    means the api is up and Postgres is not.
  - From the Mac, `nc -vz -w 3 <VPS address> 5432` and the same on 8080 fail.
- **If not**: `docker compose logs --tail 50 souffle-api` (a setting or a file it cannot read is named there), or
  `docker compose logs caddy` (a certificate refused: DNS or port 80).
- **If** the api says `role "souffle" does not exist` or `password authentication failed`: the volume was initialised
  without the role, or with other passwords than the files hold now (a first start that failed, files written again).
  Before the first real account only: `docker compose down -v`, then start again.
- **Back**: `docker compose down` stops everything and keeps the data. `docker compose down -v` also deletes the
  database: only before the first real account.

## 9. First sign-in, then your account with wide limits

Follow « Numbers for us » in RUNNING.md up to the statistics: the e-mail arriving proves Brevo, the statistics prove the
admin list. In the received message, the headers show `spf=pass`, `dkim=pass` and `dmarc=pass`. Then:

```sh
./support.sh free <your address> 3650 "founder"
```

- **Check**: it answers `free for 3650 days: <your address> | …`.
- **Back**: the same with `0` days.

## 10. The nightly backup, here and off the VPS

```sh
cat > /etc/cron.d/souffle-backup <<'EOF'
15 3 * * * root systemd-cat -t souffle-backup /opt/souffle/server/deploy/backup.sh
EOF
./backup.sh && ./restore-check.sh "$(ls -t /var/backups/souffle/*.dump | head -1)"
./alert.sh "Souffle : essai" "Cette alerte est un essai."
```

- **Check**: `backup written: …`, then `accounts: restored N, live N` with the same number twice, and the
  alert in the admins' mailbox: that is what a failed backup sends. The next morning,
  `journalctl -t souffle-backup --since yesterday` shows the night's dump.
- **Back**: `rm /etc/cron.d/souffle-backup`.

**Off the VPS, to be chosen by Mathis.** Until then every run logs `WARNING: NO COPY OFF THE VPS`: a lost VPS loses
every account. The target is any [rclone](https://rclone.org) remote (S3-compatible storage, SFTP…), on another
provider or at least another site. The dumps hold the accounts' e-mails: put an rclone `crypt` remote over the storage,
and keep its passwords and the storage's access somewhere else than on the VPS (a password manager), or the copies
cannot be read the day it is lost.

On a server rebuilt after a loss, set this only once the accounts are restored (« On a new VPS » in RUNNING.md).

```sh
apt-get install -y rclone
rclone config                          # the storage, then a `crypt` remote over it, say `souffle-backups`
echo 'SOUFFLE_BACKUP_REMOTE=souffle-backups:' >> .env
./backup.sh && rclone ls souffle-backups:
```

Then restore it once **from there**, the only proof that the copies can be read:

```sh
file="$(rclone lsf --files-only souffle-backups: | sort | tail -1)"
rclone copy "souffle-backups:$file" /root/restore-test && ./restore-check.sh "/root/restore-test/$file"
rm -r /root/restore-test
```

- **Check**: `copied off the VPS: …`, the dump is listed, then `accounts: restored N, live N`. Do it right after the
  backup: a new row in between makes it fail.
- **Back**: remove the line from `.env`.

The app already calls `https://api.trysouffle.com` (`SouffleAPIRequest.releaseBaseURL`): only then is it given to anyone.

# What it can cost

At the providers' prices (ElevenLabs 0.27 $ an hour, the personal dictionary's words included; Anthropic per token,
`usage/price.rs`) and the default settings. Three bounds, from the nearest to the last resort: the day of each account,
the day of all the accounts of its kind, the limits set at the providers.

**One account, per day.** The app says how long each socket lasted, and nothing can check it. So the worst case counts
every socket it may open at its full length: 30 minutes for a meeting, 10 for a dictation.

| | Everything used, honestly | Worst case, the app lying | Of which the shared budget sees |
|---|---|---|---|
| Trial: meetings, 2 × 30 tokens | 1.62 $ | 8.10 $ | 8.10 $ |
| Trial: dictations, the other 240 tokens | 0.27 $ | 10.80 $ | 2.16 $ |
| Trial: text | 0.50 $ | 0.50 $ + 4 calls, about 1 $ | all |
| **Trial, total** | **2.39 $** | **about 20.40 $** | about 11.80 $, stopped at 10 $ |
| Friend (`support.sh free`), total | 8.40 $ | about 40 $ | about 21 $, stopped at 10 $ |
| Free part, **per week**, total | 0.46 $ | about 21 $ | about 7.60 $, stopped at 10 $ a day |

The four calls are those running at once when the account's own day runs out, two per model: that limit is checked before
a call, not reserved. The largest ones have a full body of 512 KB and the longest answer allowed (16,000 tokens for
Sonnet 5.5 at 2 $ the million tokens in and 10 $ out, 8,000 for Haiku 5.5 at 0.50 $ and 2.50 $ past 100,000 tokens):

| Four calls at once | Sonnet, two | Haiku, two |
|---|---|---|
| Longest French text, 4 bytes a token (an estimate) | 0.84 $ | 0.17 $ |
| Text made up to cost a token per byte, written to the cache (a quarter more) | 2.94 $ | 0.70 $ |

Sonnet 5 is what we expect behind `fallbacks: "default"`, not something the price page says; a model the server does not
know is counted at the dearest price, Fable 5's. Fewer `SOUFFLE_DAILY_TRANSCRIPTION_TOKENS` lowers the worst case most:
4.50 $ for each hundred.

**All the accounts of a kind, per day**: `SOUFFLE_TRIALS_DAILY_BUDGET_DOLLARS` for the trials, which anybody can open,
`SOUFFLE_TESTERS_DAILY_BUDGET_DOLLARS` for the accounts freed by `support.sh free`, and `SOUFFLE_FREE_DAILY_BUDGET_DOLLARS` for
those whose trial is over, 10 $ each. Past its own, a kind is
refused until midnight in Paris (`free_budget_reached`) and the admins get one e-mail; the others go on. Every call is
written before it leaves, at the most it can cost, one decision at a time: calls sent together cannot pass the budget.
Only an answer that takes two attempts (`fallbacks`) can cost more than was written, and it is corrected when it ends.

A lying app cannot bring its sockets to zero: a meeting token always counts for its full half hour, a dictation token for
two minutes at least. So the most that can be hidden is a dictation socket kept open ten minutes and counted two: about
**50 $ a day at ElevenLabs for each budget**, if every account lied and only dictated: four trials are enough, or two
friends. An
honest day of 10 $ is 37 hours of meeting audio, or 1,100 dictations: raise the testers' budget past five heavy testers.

**At the providers**, the last resort, for what nobody foresaw. To set by hand in each console (where exactly is to verify
there) **before** the keys are on the VPS. 30 days at the three budgets are 900 $: start far below, and raise it when the
number of accounts asks for it. Write here what was set:

| Provider | What | Suggested to start | Chosen | Set on |
|---|---|---|---|---|
| Anthropic | Monthly spend limit of the workspace whose key the server uses | 100 $ | | |
| ElevenLabs | Monthly limit if the plan has one, otherwise a usage alert | 100 $ | | |
