# Running Souffle's API on a VPS that Coolify already holds

For the beta: a small VPS shared with other sites, where Coolify's Traefik owns ports 80 and 443. [README.md](README.md)
is the install on a VPS of our own; this file says only what changes. Nothing of Coolify is modified, and Coolify does
not manage Souffle.

| | README.md | Here |
|---|---|---|
| Public entry, certificate | our Caddy | Coolify's Traefik, through the labels of `compose.coolify.yaml` |
| The image | compiled on the VPS | compiled on the Mac and sent by `ship.sh`: under 4 GB of RAM, compiling there would starve the other sites |
| The files | a clone in `/opt/souffle` | `/opt/souffle/deploy`, sent by `ship.sh`: no clone, no `git pull` |
| Docker, security updates, reboot | step 4 | **not ours to change**: the machine serves other sites |

Below, `<host>` is the VPS's name in the Mac's SSH configuration and `<domain>` the product's domain.

## 1. Before the VPS

Steps 1 to 3 of README.md: the DNS of `api.<domain>` and, the same way, of `admin.<domain>`, Brevo, then one key per provider **with its spending limit**.

- **Check**: `dig +short A api.<domain>` and `dig +short A admin.<domain>` give the VPS's address, and the AAAA query gives nothing.

The sender's address must also **receive** mail: people answer the sign-in e-mails. « Votre avis » no longer writes to it: it
always goes to the server, account or not. Send it one e-mail from outside and read it before the
first tester.

## 2. The visitor's address, through Traefik

The limits per network need the visitor's real address, which the proxy passes on. To prove it before anything else, as
root on the VPS (`sudo -i`), a throwaway page that shows what it receives:

```sh
docker run -d --rm --name souffle-whoami --network coolify --label traefik.enable=true \
  --label 'traefik.http.routers.souffle-whoami.rule=Host(`api.<domain>`)' \
  --label traefik.http.routers.souffle-whoami.entryPoints=https \
  --label traefik.http.routers.souffle-whoami.tls.certresolver=letsencrypt \
  --label traefik.http.services.souffle-whoami.loadbalancer.server.port=80 traefik/whoami
```

- **Check**, from the Mac: `curl -s -H 'X-Forwarded-For: 1.2.3.4' https://api.<domain>/ | grep -i forwarded-for` ends
  with the Mac's public address, neither `1.2.3.4` nor an internal one (`10.…`, `172.…`). The certificate is valid: it
  will serve the API.
- **Check**, on the VPS: `docker inspect coolify-proxy --format '{{range .Config.Cmd}}{{println .}}{{end}}' | grep -i accesslog`
  prints nothing. An access log would keep the sign-in links, which work for 15 minutes: leave Coolify's « traffic
  analytics » off (checked on 2026-12-14: off).
- **If not**: stop there. With one address for everybody, the whole beta would share one limit of sign-in links.
- **Back**: `docker stop souffle-whoami`, in every case.

## 3. Send the server, from the Mac

```sh
./ship.sh <host>
./ship-admin.sh <host>   # the pages of the back office
```

They refuse changes that are not committed, and hand what they built to the VPS's own `souffle-deploy-apply`, as a run
from GitHub does. `ship.sh` sends the image, the files of this folder and the migrations
(`/opt/souffle/migrations`, those of the commit and no other), and Postgres's volume is made on Souffle's own disk
(`data-volume.sh`); without a `.env` on the VPS it starts nothing.

Before this step, `deploy/vps/install.sh` has run (`deploy/vps/README.md`, « Once, on the VPS »): it makes Souffle's
own disk of 10 GB, where Postgres's data and the dumps live. Without it they would go to the disk other projects share,
and there is no `souffle-deploy-apply` to hand anything to.

- **If** Souffle already runs on this VPS without that disk (`docker volume inspect souffle_postgres-data` finds a volume;
  there is none on 2026-12-16), this step stops on « Postgres's data is outside Souffle's own filesystem » and what runs
  stays. In `/opt/souffle/deploy`: `./backup.sh`, then RUNNING.md, « If Postgres itself no longer starts », which moves
  Souffle to a volume on its disk and restores that dump there; then this step again.

- **Check**: the last line of the first starts with `first install:` and names the tag.
- **Back**: on the VPS, `docker image rm souffle-api:<tag>` and `rm -r /opt/souffle`.

## 4. The secrets and the settings, on the VPS

As root, step 6 of README.md as it is: eight files, `database.password` and `owner.password` among them. Copy `trial-history.key` to a
password manager, as it says. Then:

```sh
cd /opt/souffle/deploy
cat > .env <<EOF
COMPOSE_FILE=compose.yaml:compose.vps.yaml:compose.coolify.yaml
SOUFFLE_API_TAG=<the tag of step 3>
SOUFFLE_DOMAIN=api.<domain>
SOUFFLE_PUBLIC_URL=https://api.<domain>
SOUFFLE_ADMIN_DOMAIN=admin.<domain>
SOUFFLE_PROXY_SECRET=$(openssl rand -hex 32)
SOUFFLE_MAIL_FROM=<the sender created in Brevo>
SOUFFLE_ADMIN_EMAILS=<the addresses that open the back office and get the alerts, separated by commas>
SOUFFLE_REPLY_TO=<the mailbox where people's answers to a reply from the back office arrive>
SOUFFLE_EUR_PER_USD=<today's rate>
EOF
chmod 600 .env
```

`SOUFFLE_PROXY_SECRET` is drawn here and written nowhere else. Every container of the `coolify` network can call the
api, and could say it is any visitor; so Traefik writes this secret on each request it brings (a label of
`compose.coolify.yaml`), and the api takes the visitor's address from a request that carries it, from no other.

- **Check**: `grep '<' .env; docker compose config --quiet` prints nothing, and
  `grep -c @souffle-postgres: /etc/souffle/secrets/database.url` prints `1`.
- **If** the `.env` was written before this setting existed, add it before the next deploy of the api:
  `printf 'SOUFFLE_PROXY_SECRET=%s\n' "$(openssl rand -hex 32)" >>/opt/souffle/deploy/.env`. Without it compose stops at
  `set it in .env`, and the deploy is taken back.
- **Check**, on the VPS, that Traefik shows its settings to nobody on the network: `docker inspect coolify-proxy
  --format '{{range .Config.Cmd}}{{println .}}{{end}}' | grep -i 'api.insecure'` prints nothing or `false`. With `true`,
  any container reads the secret at `coolify-proxy:8080/api/http/middlewares`.

## 5. Start

```sh
docker compose up -d --no-build --wait
```

- **Check**:
  - `docker compose ps`: `postgres`, `souffle-api` and `souffle-admin`, all `healthy`, none with a published port.
    The last two are also their names on Coolify's network, which other projects share: never `api` nor `admin`,
    which a neighbour may look for as its own. Postgres is not on that network.
  - `docker compose exec postgres psql -U postgres -d postgres -tAc "SELECT rolsuper FROM pg_roles WHERE rolname = 'souffle'"`
    prints `f`: the api's role is not the superuser.
  - `curl -i https://api.<domain>/health`: `200` and `ok`, without a certificate warning.
  - `https://admin.<domain>` asks for an address; one of `SOUFFLE_ADMIN_EMAILS` receives a code, which opens « Aujourd'hui ».
  - `curl -i https://admin.<domain>/v1/me` answers the page « not found » of Caddy, never the API.
  - `curl -s -o /dev/null -w '%{http_code}\n' -H 'Service-Worker: script' https://api.<domain>/health` prints `403`, and
    the same on `https://admin.<domain>/v1/admin/feedback`: a browser that fetches a service worker never reaches the
    api, the back office stopped or not. The rules are written for Traefik 3 (`HeaderRegexp`, `ipAllowList`): on
    another one the api's address answers `404` to everything.
    `docker inspect coolify-proxy --format '{{.Config.Image}}'` says which one runs.
  - `docker volume inspect -f '{{index .Options "device"}}' souffle_postgres-data` prints
    `/var/lib/souffle/postgres/postgres-data`: Postgres's data is on Souffle's own disk.
  - The other sites of the VPS still answer.
- **If not**: `docker compose logs --tail 50 souffle-api`; for the certificate, `docker logs --tail 50 coolify-proxy`.
- **Back**: `docker compose down` keeps the data and leaves Coolify as it was.

Then steps 9 and 10 of README.md from `/opt/souffle/deploy`, with `/opt/souffle/deploy/backup.sh` in the cron line.

Payments come after, when everything above holds: « Payments » in RUNNING.md, with
`COMPOSE_FILE=compose.yaml:compose.vps.yaml:compose.payments.yaml:compose.coolify.yaml`.

## Update

A merge to `main` deploys, once CI has passed and Mathis has approved the run in GitHub (Actions › Deploy, environment
`production`): the api if `apps/api/` changed, the back office if `apps/admin/` or `packages/design/` did. Set up once with
[deploy/vps/README.md](../../../deploy/vps/README.md). The run does what the scripts below do, and takes the api back to the image
before if the new one fails its health check.

The fallback, from the Mac: the back office with `./ship-admin.sh <host>`, nothing to restart; the API with `./ship.sh <host>`.
The VPS does the same as for a run: the dump, the new image, and the one before if it fails. Either way the last line names the tag that
ran before, for the rollback of RUNNING.md, which is the same here. When Coolify's nightly cleanup has removed that image
(`docker image ls souffle-api` no longer shows it), send it again from the Mac: `git switch --detach <old tag>`, then
`./ship.sh <host>`. Once a month, as root on the VPS:
`docker compose pull postgres && docker compose up -d --no-build --wait`. A deploy from the workflow removes the api's
older images itself: the one that runs and the one before stay.

Support, backups, restore and statistics: RUNNING.md as it is, from `/opt/souffle/deploy`, without its lines about Caddy.
On a new VPS, this file replaces README.md: `ship.sh` brings the image, so « docker compose build souffle-api » of
RUNNING.md is skipped. In Coolify, « Delete unused volumes »
stays off (Server › Docker Cleanup): it would remove a database that happens to be stopped.

## Moving to the final domain

« Changing domain later » in RUNNING.md, except its step 2: `SOUFFLE_DOMAIN` holds a single name here. To serve both for a
while, in the three rules of `compose.coolify.yaml` that name it (`souffle-http`, `souffle-https` and
`souffle-no-service-worker`, without which the old address would take a service worker), ``Host(`${SOUFFLE_DOMAIN}`)`` first
becomes ``(Host(`<new>`) || Host(`<old>`))``, with its parentheses.
