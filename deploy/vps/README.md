# Deploying from GitHub Actions

A merge to `main` puts the API, the back office and the site online once CI has passed and **Mathis has approved the run**.
`.github/workflows/deploy.yml` builds without any secret, then one job, in the GitHub environment `production`, sends what
changed to the VPS over SSH. On the VPS that key opens one script, and nothing else. The Mac scripts
(`server/deploy/ship.sh`, `ship-admin.sh`, `apps/web/deploy/ship.sh`) stay as the fallback; the site's hands its pages
to `apply.sh` on the VPS, as a run does.

| File | What |
|---|---|
| `install.sh` | Run once by Mathis, as root on the VPS: the user, its key, the two scripts below, sudo's rule. Prints the line for `DEPLOY_KNOWN_HOSTS` |
| `gate.sh` → `/usr/local/sbin/souffle-deploy-gate` | Forced by the key: accepts `version`, `api <tag>`, `admin <tag>`, `site <tag> <domain>`, nothing else |
| `apply.sh` → `/usr/local/sbin/souffle-deploy-apply` | Run as root by sudo: checks the tar on stdin, loads the api's image, puts the pages of the back office and of the site in place, starts what must be, takes back what fails |
| `image.py` → `/usr/local/sbin/souffle-deploy-image` | Run by `apply.sh` only: reads a build's `image.tar`, refuses what it may not say or weigh, writes the archive `docker load` is given |
| `test.sh` | All of it on a throwaway Ubuntu on this Mac, over real SSH. Run it after any change here; after a change to `image.py` or to `load_image`, a second time with `SOUFFLE_TEST_IMAGE_STORE=containerd` |
| `test-image.sh` | `image.py` alone on forged archives, without Docker: `test.sh` starts with it, CI runs it |

## Who can deploy

**Whoever can deploy can run any container on the VPS, so is root there.** The tar sent carries the api's image, the
compose files, and for the api the scripts that cron runs as root. Nothing in `gate.sh` or `apply.sh` changes that: they make
sure the key does only what a deploy does, and that a broken or hostile tar is refused: more than 1 GiB or compressed,
links, devices, setuid bits, sparse files, `..` or absolute names, a name with a space or longer than 200 characters,
more than 4096 entries, an entry there twice. The tar is read from stdin by GNU tar, which then refuses a compressed
one; given the file's name, it would open it by itself and write far more than the cap. An `image.tar` is never given
to Docker as it came, and its layers are held to the same cap once opened (« What an image may say », below). The pages
of the back office and of the site land as plain `0644` files, and each folder Caddy serves holds the pages of the last
deploy, nothing else (« What pages may be »). The real gate is GitHub:

- The environment `production` asks Mathis to approve every run, and takes runs from `main` only. Only the job that
  deploys is in it; it alone sees `DEPLOY_SSH_KEY`, `DEPLOY_HOST` and `DEPLOY_KNOWN_HOSTS`.
- A pull request, from a fork above all, runs `ci.yml` with a read-only token and no secret; `deploy.yml` runs only from
  the copy on `main`, after CI passed on a push to `main` of this repository, or by hand from `main`.
- The provider keys never go through GitHub: they stay in `/etc/souffle/secrets` on the VPS, written by hand. A deploy
  never writes them, and a tar for the api that holds a `.env` or a `secrets` folder is refused. Of the `.env` files, a deploy
  writes exactly this: the line `SOUFFLE_API_TAG=` of the api's (`/opt/souffle/deploy/.env`, every other line stays as
  Mathis wrote it, `SOUFFLE_PROXY_SECRET` among them), and the whole of the site's (`/opt/souffle/web/.env`: one line,
  the domain).

Whoever gets Mathis's GitHub account can deploy. Two-factor authentication on it is what holds the rest.

## What an image may say

The build jobs run code that is not ours (npm packages for the site and the back office, the build scripts of crates for
the api). The deploy job runs none, and the scripts on the VPS are installed by hand. So what a build hands over is read
as hostile: an `image.tar` for the api, pages for the back office and for the site. Compose files, Caddyfiles and
scripts come from git, through the deploy job.

**Only the api runs an image from a build**: the VPS is too small to compile it. The back office and the site are
files, served by the VPS's own `caddy:2` (« What pages may be »): for them a build has no say in what runs.

**Docker never reads a build's `image.tar`.** `image.py` reads it, on its own terms and without writing a file: one
manifest, one image, named exactly `souffle-api:<tag>`; no entry twice, absolute, going up or named
through a link; JSON whose keys are there once, in one case. It then writes a new archive from scratch (a manifest of
ours with that one name, the config byte for byte, the layers as said below, under names of ours), and that archive is
what `docker load` gets. It is the plain form both of Docker's image stores read (classic and containerd), so nothing
depends on which one the VPS has. Checking the archive « as Docker reads it » was tried twice and failed twice
(`tasks/complet/plan.md`, « Tried and failed »): Docker normalises names, writes through links, matches JSON keys
whatever their case, and has two loaders.

**What its layers weigh.** `docker save` writes a layer as a plain tar or as a gzip, depending on where the Docker that
built it keeps its images, and Docker opens a compressed layer when it loads one: 215 KB of `image.tar` were 200 MB on
the VPS. So `image.py` opens a gzip layer itself, into a file beside `image.tar` that goes with it, and stops at the
cap: all the layers together, one listed twice counted twice, weigh no more than `SOUFFLE_DEPLOY_MAX_MIB` (1 GiB) once
opened. Each is then read as a plain tar, to its end: no sparse file (written at the size it says, whatever it holds),
no entry of negative size, nothing after the last entry. Docker tells a compressed layer by its first bytes, and a file
can be a tar and a zstd at once; so each layer is given to Docker inside a gzip of ours, not compressed, which it opens
once: what it reads there as a tar is the tar that was read here. A layer in another compression than gzip is refused.

**What the image's config may say**, checked in the archive before anything is loaded, then again on what Docker itself
says of the image it loaded (`docker image inspect`); refused there, the image is removed:

| In the config | Rule | Why |
|---|---|---|
| `Labels` | only the keys the OCI specification defines under `org.opencontainers.image.` (what a base image may carry; the api's image has none) | A container gets its image's labels, and compose can add labels but not take one away. Traefik and Coolify obey labels: our containers already have `traefik.enable=true` and sit on the `coolify` network, so one `traefik.http.routers.…` label would send another address (the api's, another project's) to that container, with a valid certificate |
| `Volumes` | none | Our images declare none. An anonymous volume stays on the VPS when its container goes, and compose hands it to the next container whose image declares the same path: a place where a build would keep files from one deploy to the next, outside the image that is checked |
| `OnBuild` | none | Our Dockerfiles have none, and nothing on the VPS builds from our images |
| `Entrypoint`, `Cmd`, `Env`, `User`, `WorkingDir`, `Healthcheck`, `StopSignal`, `Shell`, `ExposedPorts` | free | They act inside the container, whose every file is the build's already. An exposed port publishes nothing: compose publishes only `ports:`, and Traefik's port is set by our label. A health check or a stop signal can only keep the image's own container from starting or stopping on time, and a deploy whose container is not healthy is taken back |

After the load, Docker says each name it gave (« Loaded image: … »). Another name than the expected one cannot be; if
one is there, the names this load gave are put back where they were and the deploy is refused. Only those names: Coolify
builds and pulls on the same VPS, and a tag that changed meanwhile is another project's, left as it is.

**What this does not cover.** The files of the api's image are the build's: a build that was tampered with runs its
code in the api's container, with the provider keys and the database, on the `coolify` network beside other projects.
The checks above keep an image from saying what Traefik, Coolify or Docker would obey (labels, volumes), and from
weighing more than the cap. They do not decide what runs inside. Mathis approves a run, not the bytes it built.

What holds each container is in the compose files (`server/deploy/compose.coolify.yaml`,
`apps/web/deploy/compose.yaml`): no capability, so no packet forged on the shared network (Docker's usual set has
`NET_RAW`, enough to answer for a neighbour's address and take what Traefik sends it), no way to gain one, a bounded
number of processes and share of memory. What stays open to code that runs in the api's container:

- **It talks to every container of the `coolify` network**, as any of them does: Traefik, the other projects' services
  on the ports they listen on, our api on `8080`. Nothing here filters that. What the api no longer takes from such a
  caller is a visitor's address (below).
- **A layer is read twice**, here by Python and on load by Docker. An entry only Docker would read as a sparse file
  would be written at the size it says. The known ways are refused (the `S` type, any `GNU.sparse` record); none other
  is known.

**Whose word the api takes for a visitor's address.** Traefik's, and nobody else's. The limits per visitor's address
read the last `X-Forwarded-For` entry, the one Traefik writes; a container that calls `api:8080` without Traefik writes
it itself, and would be a new visitor at each call. So Traefik says who it is: a middleware of
`server/deploy/compose.coolify.yaml` (`souffle-proxy`, on every router that leads to the api) sets the header
`X-Souffle-Proxy` to `SOUFFLE_PROXY_SECRET` on each request, in place of whatever the client sent under that name
(Traefik's documentation of `customRequestHeaders`: « Custom headers will overwrite existing headers if they have
identical names »; `server/deploy/test-coolify.sh` sends one through a real Traefik). The api takes the forwarded
address from a request that carries the secret, compared in constant time; any other request counts under the address
that called. The header is taken off before the request is handled, and the api logs no header.

- The secret is one line of `/opt/souffle/deploy/.env` (`SOUFFLE_PROXY_SECRET`, drawn with `openssl rand -hex 32`:
  `server/deploy/COOLIFY.md`, step 4), which compose gives to Traefik's label and to the api. Never in git; a deploy
  never writes it. It is also in what `docker inspect` says of the api's container, which root alone reads.
- It opens no data: who holds it can only tell the api another visitor's address, as any container could before.
  Changing it: a new line in `.env`, then `docker compose up -d --no-build --wait` in `/opt/souffle/deploy`.
- Traefik must show its settings to nobody on the network (`--api.insecure` off; the check is in
  COOLIFY.md, step 4): its own API lists every middleware with its headers.

## What pages may be

The back office and the site are pages a build made, and nothing else of a build: no image, no Caddyfile, no compose
file. `caddy:2` comes from Docker Hub, the same image for both, started with no capability and none to gain; what it
says of every answer is a Caddyfile from git, mounted read-only (`server/deploy/Caddyfile.admin`,
`apps/web/deploy/Caddyfile`: for the site, hidden from search engines and scripts from our files only).

- **What arrives.** For the back office, the tar of its built pages. For the site, a tar of three files: `pages.tar`
  (the build's tar, byte for byte: the deploy job never opens it), `compose.yaml` and `Caddyfile` (git's). Anything
  else in it is refused.
- **The same checks for both** (`extract_pages` in `apply.sh`), those of « Who can deploy »: a first header whose
  checksum holds, read from stdin by GNU tar, files and folders only, short names that stay inside, no setuid bit, no
  entry twice, no more bytes said than held, its first page there (`connexion.html`, `index.html`). `pages.tar` goes
  through them on its own, after the tar that holds it.
- **The swap.** The pages are extracted beside (`<folder>.new`, removed when `apply.sh` ends, however it ends), set to
  `0644` and `0755`, then exchanged inside the folder Caddy holds: `/opt/souffle/admin`, `/opt/souffle/site`. Those of
  the deploy before wait in `<folder>.before`, which nothing serves. A folder is never renamed nor replaced: a bind
  mount follows the folder, not its name.
- **The site's Caddy starts again at each deploy**, since it reads its Caddyfile when it starts; the back office's
  goes on. If the site's is not healthy within two minutes (the home page answered), the pages, the `compose.yaml`,
  the `Caddyfile` and the `.env` of before come back, and Caddy starts on them. Pages alone cannot fail that check;
  a Caddyfile or a compose file can.
- **The installer is not among the pages.** `/opt/souffle/installer` is mounted read-only beside them and answers
  `/installation/…`; no deploy writes there, so no deploy removes an installer. `apps/web/deploy/ship.sh` puts it there
  from the Mac. Pages that give `/installation/Souffle-<version>.dmg` while the VPS does not have that file are
  refused: a button never promises a file that is not there.

**What this does not cover.** The pages are the build's: a bad build's pages and scripts are served under our address,
to visitors for the site, to the signed-in admin for the back office (« Back », below). The Caddyfile bounds what they
may do in a browser (scripts from our files only, nothing loaded from elsewhere); it does not make them ours.

`caddy:2` is taken by its tag, not by its digest, for the site as for the back office: the VPS pulled it once, and
keeps that image until someone pulls again. Pinning it by digest is worth doing for the three images at once (both
Caddys and `postgres:17`), with an updater that moves the digests: alone, it would freeze Caddy's security fixes.
Not done here: Mathis decides.

## Once, on the VPS

After the first install of `server/deploy/COOLIFY.md` steps 1 and 2 (`/opt/souffle` does not need to exist yet).

1. On the Mac, a key for GitHub alone, never used elsewhere:

   ```sh
   ssh-keygen -t ed25519 -N '' -C souffle-github-deploy -f ~/.ssh/souffle-github-deploy
   ```

2. Send this folder and run `install.sh` with the public key, as root:

   ```sh
   scp -r deploy/vps <host>:souffle-vps
   ssh <host> "sudo ~/souffle-vps/install.sh '$(cat ~/.ssh/souffle-github-deploy.pub)' && rm -r ~/souffle-vps"
   ```

   - **Check**: no `WARNING` line, and the last line starts with `souffle-vps ssh-ed25519 `.
   - **If** a warning says `AllowUsers` does not name `souffle-deploy`: add it in `/etc/ssh/sshd_config`, then
     `sshd -t && systemctl reload ssh`.
   - **If** it stops on `ERROR`, nothing was installed. `GNU tar is missing`: `apply.sh` counts on GNU tar refusing a
     compressed tar on stdin. `sshd also reads keys from …`: `AuthorizedKeysFile` names another file than
     `.ssh/authorized_keys`, where a key would open a shell instead of the gate; put the default back for this user
     (a `Match User souffle-deploy` block with `AuthorizedKeysFile .ssh/authorized_keys`), then run it again.

3. In GitHub, environment `production`, three secrets:

   | Secret | Value |
   |---|---|
   | `DEPLOY_SSH_KEY` | the whole of `~/.ssh/souffle-github-deploy` (the private key) |
   | `DEPLOY_HOST` | the VPS's address or name, as GitHub reaches it on port 22 |
   | `DEPLOY_KNOWN_HOSTS` | the last line `install.sh` printed |

   Then delete the private key from the Mac: `rm ~/.ssh/souffle-github-deploy`. A new one is made if it is ever needed.

4. **Check**: Actions › Deploy › Run workflow, target `all`, approve. Its log starts with `on the VPS before:`. On a VPS where
   nothing of Souffle runs yet, the api ends with `first install:`: go on with COOLIFY.md step 4.

`install.sh` is run again, the same way, after any change to `gate.sh`, `apply.sh` or `image.py`: CI never changes them.
Run again with another key, it replaces the one before.

## What a run does

- **After CI on `main`**: each target whose paths changed since the commit of the last run that went through is built
  (`server/` → api; `apps/admin/`, `packages/design/` → admin; `apps/web/`, `packages/design/` → site). A run refused,
  failed or cancelled moves nothing: the next one carries its targets. A merge that changes none of them builds nothing
  and asks nothing. The deploy job asks the VPS what runs (`version`) and sends a target only if the VPS runs another
  commit, never one older than what runs. It warns about a target it did not build that the VPS runs at another commit
  than `main` (a deploy from the Mac): run it by hand.
- **By hand** (Actions › Deploy › Run workflow, from `main` only, on a commit where CI passed): the target chosen is built and
  sent, even if it runs already, unless the VPS runs newer.
- **Tags**: the last commit that changed the target's paths, 12 characters, as the Mac scripts tag them; a target sent
  by hand adds the minute.
- **The installer**: the site's download page gives `Souffle-<version>.dmg` of the latest GitHub release, or says the
  app is coming if there is none. A run sends the version, never the file: after a new release, the installer goes to
  the VPS from the Mac first (`apps/web/deploy/ship.sh <host> <dmg>`, which also puts the site online); until then the
  VPS refuses the site's pages.
- **The image that runs is never replaced under its own tag.** Taking a failed deploy back is starting the tag of
  before again, so that tag must still name what ran. Another image sent under it is refused, and the tag put back; the
  same image sent again (a run started again) goes through. Hence the minute in the tags sent by hand.
- **On the VPS**: the api is dumped before it starts (`backup.sh`, whose output stays in `/var/lib/souffle-deploy/backup.log`),
  and the image and files of before come back if the dump or the health check fails; the site comes back to the pages
  and the files of before if its Caddy does not start. What compose and the health check say stays on the VPS, in
  `/var/lib/souffle-deploy/api.log` and `site.log`, which root alone reads: it may quote an image's config or what its
  container prints, a secret or a line GitHub would obey; the run's log says which command failed and its status. The
  folders of the back office and of the site (`/opt/souffle/admin`, `/opt/souffle/site`) end with exactly the pages
  sent; those of the deploy before wait in `/opt/souffle/admin.before` and `/opt/souffle/site.before`, which nothing
  serves. A page left open across a deploy may ask for a file that is gone: reload it. Each prints the tag that ran before.
  `/etc/souffle/secrets` is never written, `.env` only as said above, the api's logs never printed: the Actions
  log is public.

## Back

- One deploy: by hand on the VPS, as `server/deploy/RUNNING.md` « Rollback » and `apps/web/deploy/README.md` « Back » say,
  or with the Mac scripts from the older commit. The workflow never sends a commit older than what runs.
- The back office, to the pages of the deploy before, as root on the VPS. The folder is emptied, never replaced: Caddy's
  container holds the folder itself, and would go on serving one that was renamed.

  ```sh
  cd /opt/souffle && find admin -mindepth 1 -delete && cp -a admin.before/. admin/ \
    && cp /var/lib/souffle-deploy/admin.before.tag /var/lib/souffle-deploy/admin.tag
  ```

- What a bad build of the back office left. On the VPS, nothing to do after the next deploy from the workflow: the
  folder then holds its pages only. The pages of the bad build stay in `/opt/souffle/admin.before`, served by nothing,
  until the deploy after: `rm -rf /opt/souffle/admin.before` removes them now. The Mac's `ship-admin.sh` only adds files:
  before using it after a bad build, `find /opt/souffle/admin -mindepth 1 -delete`. None of this reaches a browser that
  opened the bad pages: they ran there as the signed-in admin, and may have left a service worker or stored data. In
  that browser, clear the site data of the back office's address. The back office's Caddy answers 403 to a browser
  that fetches a service worker, so a bad page cannot install a new one. The site's Caddyfile has no such line.
- The site, to the pages of the deploy before, and what a bad build of it left: `apps/web/deploy/README.md`, « Back ».
- A bad build of the api (a crate, a base image). Its code ran with what the container holds: the provider keys, the
  database's address and password, so every row. A clean deploy stops it and takes nothing back of what it read. Then,
  as root on the VPS, in `/opt/souffle/deploy`:
  1. Each provider key (Brevo, ElevenLabs, Anthropic; Stripe's key and webhook secret if payments are on): a new one
     in the provider's console, the old one revoked there, the new one written as `server/deploy/README.md` « 6. The
     secrets » › Back says.
  2. The database's password, then everybody signed out (the sessions were readable, and could be written):

     ```sh
     password="$(openssl rand -hex 32)"
     docker compose exec -T postgres psql -U souffle -d souffle -c "ALTER ROLE souffle PASSWORD '$password'"
     printf %s "$password" | install -m 400 -o 999 -g 999 /dev/stdin /etc/souffle/secrets/postgres.password
     printf 'postgres://souffle:%s@souffle-postgres:5432/souffle' "$password" |
       install -m 400 -o 10001 -g 10001 /dev/stdin /etc/souffle/secrets/database.url
     unset password
     docker compose exec -T postgres psql -U souffle -d souffle \
       -c 'DELETE FROM sessions; DELETE FROM admin_sessions; DELETE FROM login_tokens'
     docker compose up -d --force-recreate --wait api
     ```

     - **Check**: `docker compose ps` shows the api `healthy`; the app asks to sign in again.
  3. `trial-history.key` was readable too. Changing it forgets who already had a trial (`server/deploy/RUNNING.md`,
     « What a deleted account leaves »): Mathis decides.
  4. What it read stays read: the accounts' addresses, what people wrote to support. Whether people and the CNIL must
     be told is Mathis's call, within 72 hours of knowing. What it may have changed: compare with a dump made before
     the bad deploy (`server/deploy/RUNNING.md`, « Restore »).
- The whole thing: on the VPS, as root, `userdel souffle-deploy && rm -r /home/souffle-deploy /etc/sudoers.d/souffle-deploy
  /usr/local/sbin/souffle-deploy-* /etc/souffle-deploy.conf /var/lib/souffle-deploy`; in GitHub, delete the three secrets.
  Nothing else of Souffle changes.
- The key leaked: run `install.sh` with a new one, replace `DEPLOY_SSH_KEY`. The old one opens nothing any more.
