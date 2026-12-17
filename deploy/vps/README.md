# Deploying from GitHub Actions

A merge to `main` puts the API, the back office and the site online once CI has passed and **Mathis has approved the run**.
`.github/workflows/deploy.yml` builds without any secret, then one job, in the GitHub environment `production`, sends what
changed to the VPS over SSH. On the VPS that key opens one script, and nothing else. The Mac scripts
(`apps/api/deploy/ship.sh`, `ship-admin.sh`, `apps/web/deploy/ship.sh`) stay as the fallback: they build here and hand
what they built to `apply.sh` on the VPS, as a run does.

| File | What |
|---|---|
| `install.sh` | Run once by Mathis, as root on the VPS: Souffle's own disk, a swap file, the user, its key, the scripts below, sudo's rule, the guard's timer. Prints the line for `DEPLOY_KNOWN_HOSTS` |
| `gate.sh` → `/usr/local/sbin/souffle-deploy-gate` | Forced by the key: accepts `version`, `api <tag>`, `admin <tag>`, `site <tag> <domain>`, nothing else |
| `apply.sh` → `/usr/local/sbin/souffle-deploy-apply` | Run as root by sudo: checks the tar on stdin, loads the api's image, puts the pages of the back office and of the site in place, starts what must be, takes back what fails |
| `image.py` → `/usr/local/sbin/souffle-deploy-image` | Run by `apply.sh` only: reads a build's `image.tar`, refuses what it may not say or weigh, writes the archive `docker load` is given |
| `facts.sh` → `/usr/local/lib/souffle/facts.sh` | What the VPS says of Souffle (disks, containers, dumps), read only: shared by `apply.sh` and the two below |
| `guard.sh` → `/usr/local/sbin/souffle-guard` | Run every hour by `souffle-guard.timer`: looks, and e-mails the admins (« What watches it ») |
| `status.sh` → `/usr/local/sbin/souffle-status` | Where Souffle stands, in one screen, for whoever asks: `sudo souffle-status` |
| `test.sh` | All of it on a throwaway Ubuntu on this Mac, over real SSH. Run it after any change here; after a change to `image.py` or to `load_image`, a second time with `SOUFFLE_TEST_IMAGE_STORE=containerd` |
| `test-image.sh` | `image.py` alone on forged archives, without Docker: `test.sh` starts with it, CI runs it |
| `test-guard.sh` | `guard.sh` and `status.sh` alone, each thing they look at made to fail in turn |
| `test-watch.sh` | The script of `.github/workflows/watch.yml` against a real HTTPS server on this Mac; CI runs it |

## Who can deploy

**Whoever can deploy can run any container on the VPS, so is root there.** The tar sent carries the api's image, the
compose files, the migrations, and for the api the scripts that cron runs as root. Nothing in `gate.sh` or `apply.sh` changes that: they make
sure the key does only what a deploy does, and that a broken or hostile tar is refused: more than 1 GiB or compressed,
links, devices, setuid bits, sparse files, `..` or absolute names, `//` or `/./` in a name (one file under two names),
a name with a space or longer than 200 characters, more than 4096 entries, an entry there twice. A name that fails is
never printed: the log is public. The tar is read from stdin by GNU tar, which then refuses a compressed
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

**Docker never reads a build's `image.tar`.** `image.py` reads it, on its own terms: one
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

**How many files they write.** A tar's weight says little of what it costs once written: 60 000 empty folders are
30 MB of tar, and each takes an inode and a block of the VPS's disk. So the entries of all the layers are counted, one
listed twice counted twice: 32 768 at most (the api's image holds 4 057, measured on 2026-12-15), and each is charged
4 KiB against the cap above.

**Whose layers they are.** The config lists each layer by the sha256 of its plain tar (`rootfs.diff_ids`). Each layer
opened is compared with the one listed at its place, as many and in that order: Docker may take a layer it already has
under that name without reading the one sent.

**What the image's config may say**, checked in the archive before anything is loaded, then again on what Docker itself
says of the image it loaded (`docker image inspect`); refused there, the image is removed:

| In the config | Rule | Why |
|---|---|---|
| `Labels` | only the keys the OCI specification defines under `org.opencontainers.image.` (what a base image may carry; the api's image has none) | A container gets its image's labels, and compose can add labels but not take one away. Traefik and Coolify obey labels: our containers already have `traefik.enable=true` and sit on the `coolify` network, so one `traefik.http.routers.…` label would send another address (the api's, another project's) to that container, with a valid certificate |
| `Volumes` | none | Our images declare none. An anonymous volume stays on the VPS when its container goes, and compose hands it to the next container whose image declares the same path: a place where a build would keep files from one deploy to the next, outside the image that is checked |
| `OnBuild` | none | Our Dockerfiles have none, and nothing on the VPS builds from our images |
| `Entrypoint`, `Cmd`, `Env`, `User`, `WorkingDir`, `Healthcheck`, `StopSignal`, `Shell`, `ExposedPorts` | free | They act inside the container, whose every file is the build's already. An exposed port publishes nothing: compose publishes only `ports:`, and Traefik's port is set by our label. The image's health check is not the one that counts: `compose.yaml` says its own. A stop signal can only keep the image's own container from stopping on time, which Docker ends after three minutes (« What a deploy waits for ») |

After the load, Docker says each name it gave (« Loaded image: … »). Another name than the expected one cannot be; if
one is there, the names this load gave are put back where they were and the deploy is refused. Only those names: Coolify
builds and pulls on the same VPS, and a tag that changed meanwhile is another project's, left as it is.

**What this does not cover.** The files of the api's image are the build's: a build that was tampered with runs its
code in the api's container, with the provider keys and the database, on the `coolify` network beside other projects.
The checks above keep an image from saying what Traefik, Coolify or Docker would obey (labels, volumes), and from
weighing more than the cap. They do not decide what runs inside. Mathis approves a run, not the bytes it built.

What holds each container is in the compose files (`apps/api/deploy/compose.yaml` and `compose.coolify.yaml`,
`apps/web/deploy/compose.yaml`): no capability, so no packet forged on the shared network (Docker's usual set has
`NET_RAW`, enough to answer for a neighbour's address and take what Traefik sends it), no way to gain one, a bounded
number of processes and share of memory. For the api, three more things:

- **Its own files cannot be written** (`read_only`): what was loaded and checked is what runs until the next deploy,
  and code that ran there leaves nothing in the container.
- **In Postgres it is `souffle`**, a role that reads and writes the rows and owns nothing: no superuser, so no program
  run in Postgres's container (`COPY … TO PROGRAM`), no setting of the server changed (`ALTER SYSTEM`), no file of it
  read; and no owner, so no table changed, no right taken back, no trigger, no row security forced, no database
  closed. The migrations run before it, once per start, as `souffle_owner`, which owns the schema: the SQL files of
  git (sent by the deploy job from its own checkout, never by a build), applied by `migrate.sh` with the psql of
  `postgres:17`, on the database's network alone. Nothing of the build runs there, and the api's container holds
  neither that password nor the superuser's. What the
  api's role may still change of itself, its password and its settings, is put back at each deploy once the api that
  runs is stopped and its sessions ended: whatever starts next finds the role as the secret files say. Postgres runs as
  its own user with no capability, bounded, on a network it shares with the api and the migrations only, which leads
  nowhere: it calls nobody. `apps/api/deploy/test.sh` asks for each of these with the real api.
- **On Coolify's network it answers to `souffle-api`, the back office to `souffle-admin`**, never to `api` nor
  `admin`, which a neighbour may look for as its own (`apps/api/deploy/test-coolify.sh`).

What stays open to code that runs in the api's container:

- **It talks to every container of the `coolify` network**, as any of them does: Traefik, the other projects' services
  on the ports they listen on, our api on `8080`. Nothing here filters that. What the api no longer takes from such a
  caller is a visitor's address (below).
- **The database, as `souffle`.** Every row, read and written.
- **Souffle's own disk can fill, and nothing else with it.** Nothing bounds the rows that role writes, but they land
  on a filesystem of 10 GB that is Souffle's alone (« Souffle's own disk », below): full, Souffle's writes fail and
  the admins are told; the disk other projects share is left as it was. The images are bounded too (the cap, the
  entries, the older ones removed at each deploy), the containers' logs (50 MB each), and what a deploy keeps of a
  container's words (1 MiB a command).
- **A layer is read twice**, here by Python and on load by Docker. An entry only Docker would read as a sparse file
  would be written at the size it says. The known ways are refused (the `S` type, any `GNU.sparse` record); none other
  is known.

**Whose word the api takes for a visitor's address.** Traefik's, and nobody else's. The limits per visitor's address
read the last `X-Forwarded-For` entry, the one Traefik writes; a container that calls `souffle-api:8080` without Traefik writes
it itself, and would be a new visitor at each call. So Traefik says who it is: a middleware of
`apps/api/deploy/compose.coolify.yaml` (`souffle-proxy`, on every router that leads to the api) sets the header
`X-Souffle-Proxy` to `SOUFFLE_PROXY_SECRET` on each request, in place of whatever the client sent under that name
(Traefik's documentation of `customRequestHeaders`: « Custom headers will overwrite existing headers if they have
identical names »; `apps/api/deploy/test-coolify.sh` sends one through a real Traefik). The api takes the forwarded
address from a request that carries the secret, compared in constant time; any other request counts under the address
that called. The header is taken off before the request is handled, and the api logs no header.

- The secret is one line of `/opt/souffle/deploy/.env` (`SOUFFLE_PROXY_SECRET`, drawn with `openssl rand -hex 32`:
  `apps/api/deploy/COOLIFY.md`, step 4), which compose gives to Traefik's label and to the api. Never in git; a deploy
  never writes it. It is also in what `docker inspect` says of the api's container, which root alone reads.
- It opens no data: who holds it can only tell the api another visitor's address, as any container could before.
  Changing it: a new line in `.env`, then `docker compose up -d --no-build --wait` in `/opt/souffle/deploy`.
- Traefik must show its settings to nobody on the network (`--api.insecure` off; the check is in
  COOLIFY.md, step 4): its own API lists every middleware with its headers.

## What a deploy waits for

A build decides when its container is healthy, when a command run inside it ends, and which table its code holds.
Left to wait, one deploy would never end, and no later one would start: they take turns. So `apply.sh` cuts every
command that waits for a build's container, and **a command cut is a command that failed**: the deploy is taken back.

| What | How long | Then |
|---|---|---|
| The api that runs, to stop | 3 minutes (`compose.yaml`) | killed, and the deploy goes on |
| Postgres healthy, its sessions ended, its roles put back | 2 minutes, then 30 seconds each | restarted once, then taken back |
| The migrations, then the new api healthy | 5 minutes | taken back |
| The image's `curl` asked for `/health` | 30 seconds | taken back |
| The dump made before the start | 30 seconds for a table (`pg_dump --lock-wait-timeout`), 5 minutes for the dump, 10 for `backup.sh` | taken back |
| The site's Caddy healthy | 2 minutes | taken back |

**Healthy is what `compose.yaml` says**, from git: `/live` asked every 30 seconds, three seconds to answer, three
failures. The check an image declares for itself is not used: it could never conclude.

**The api is stopped first, at every deploy, before anything is asked of the database.** It is a build's: a table it
holds keeps every dump waiting, a change of its own role that it never commits keeps whoever puts the roles back waiting,
and one it makes without end fails theirs. Each of these, with the api up, kept every later deploy out, the clean one
included. So once what arrived is accepted: the api stops (three minutes at most, for the text calls already sent), every
session of its role in Postgres is ended (one whose statement runs goes on after its client is gone, and keeps what it
holds), the roles are put back, and only then come the dump, the migrations and the start. The price: the service is
away for the time of a dump more at each deploy, a time that grows with the database. If the dump fails, the image
before starts again. If Postgres itself does not answer, it is restarted, once; then the deploy gives up and names the
way out (`apps/api/deploy/RUNNING.md`, « If Postgres does not answer »).

**What the two roles may say to keep a dump or a start from happening** is put back by Postgres's superuser from the
database `postgres` (`postgres-init.sh open`): the api's password and attributes as the secret files say (it may
change its own password, which would keep the next api out), connections to the database allowed again and their limit
removed, its right to connect given back, every setting left on a role or on the database removed
(`statement_timeout`, `default_transaction_read_only`; our migrations set none). **Once the api is stopped and every
session of its role ended**, so nobody is left to undo it: the dump, the migrations, the new api, and the image before
when a deploy is taken back, all find the roles as the secret files say. It waits 10 s for a lock and no longer, less
than a deploy gives it: one that was cut never goes on by itself later. The dump itself is made as the role that owns the
schema, which the api cannot change. The owner's role is used by git's migrations alone: what they do inside the database
is reviewed with them.

**What the api writes cannot keep a dump from ending either.** `pg_dump` holds a value whole in memory, in a container of
512 MiB: one row of 200 MB, which weighs two or three on the disk, ended every backup. Every column the api's role may
write has a limit (`apps/api/migrations`, « no text without a limit »; a test refuses a new column without one), and the
dump leaves out what any role may write beside the tables (large objects, and what is said about them).

At the very worst (Postgres restarted twice, a dump, a start, then the start of the image before) the api's deploy ends
within 51 minutes (each limit, its 10 s to kill, and the questions to Postgres); the deploy job waits 75, so that it is
the VPS that takes a deploy back, never a job cut half-way. And when nobody reads
it any more (a run cancelled, a machine of GitHub's lost, a network cut), the image before comes back: send it again.

## Souffle's own disk

The VPS's disk is other projects' too. Everything of Souffle that grows with its use lives on a filesystem of **10 GB**
that `install.sh` makes once: a file of that size (`/var/lib/souffle.img`, set aside at once with `fallocate`) holding
an ext4 filesystem, mounted in `/var/lib/souffle`. Past it a write fails, there and nowhere else.

| What | Where | Bound |
|---|---|---|
| Postgres's data | `/var/lib/souffle/postgres/<volume>`, which Docker knows as the volume `souffle_<volume>` (`apps/api/deploy/data-volume.sh`, run by each deploy before Postgres starts and by `rebuild.sh`) | the filesystem; `temp_file_limit=1GB` for what one session writes aside (`compose.yaml`) |
| The dumps | `/var/lib/souffle/backups`, which `/var/backups/souffle` shows (a bind mount) | `backup.sh` makes a dump only if it leaves `SOUFFLE_BACKUP_RESERVE_MIB` (2048 by default) free for Postgres |

**Why a file and not a quota.** A quota needs the VPS's own filesystem to have been made or mounted for it (ext4's
project quota is set on an unmounted filesystem, XFS's at mount), on a VPS that is other projects' too. A file works
on any of them, and its bound is the kernel's. The space is taken when it is made, not as it fills: Souffle is sure
of it, and the other projects see it gone from the start (`du -m /var/lib/souffle.img` says 10,240 or a little more). Neither
`mkfs` (`nodiscard`) nor Ubuntu's weekly `fstrim` (`X-fstrim.notrim` in `/etc/fstab`) may give it back: the first install,
on 2026-12-17, held 69 MB of its 10 GB. Each run of `install.sh` takes again what would be missing. `install.sh` refuses when there is not room for it, for the swap file (2 GB) and for 1 GB more: 13 GB
the first time.

**What counts in it.** Everything of that filesystem: Postgres's data, its WAL (`max_wal_size`, 1 GB by default, which
Postgres keeps between two checkpoints), and the dumps (14 nights; the copies off the VPS do not count). A row of
`usage_events` weighs about 350 bytes with its index (measured). Taking a dump for a third of the data (not measured:
the first real dumps will say), 14 dumps, the room `backup.sh` wants before each (the size of the database) and the 2 GB
kept free for Postgres leave room for about 1.2 GB of data, some 3.5 million calls; past that the dumps kept here become
fewer, never less than three, which leaves room for about 2.6 GB of data, some 7 million calls. Each backup says how many dumps are there and how many more of that size would fit.

**When it fills.** From 70 % full the admins get one e-mail a day from the guard (« What watches it »), well before
anything is refused. A dump is made only if it leaves `SOUFFLE_BACKUP_RESERVE_MIB`
free for Postgres: short of room the oldest dumps are removed, never the three newest, and when that is not enough no
dump is made, nothing is removed and the admins are told (« la sauvegarde a échoué »); a deploy without its dump is
taken back. Full, Postgres refuses the write that has no room: the api answers an error, nothing already written is
lost, and nothing outside this filesystem is touched. `df -h /var/lib/souffle` says where it stands; making it larger
is `apps/api/deploy/RUNNING.md`, « A larger disk ».

**If it is not mounted** (a start of the VPS where it failed): Postgres does not start, its volume being a folder of
it, `data-volume.sh` refuses to make another one elsewhere, and `backup.sh` writes no dump on another filesystem than
the data's. `mount /var/lib/souffle && mount /var/backups/souffle`, then `docker compose up -d` in
`/opt/souffle/deploy`.

**Not bounded by it:** the api's images (the cap above), the pages, the containers' logs (50 MB each, Docker's).

## What watches it

Two things, kept small: GitHub asks from outside, the VPS looks at itself. No dashboard, and Docker's socket is given to
nothing.

**From outside**, `.github/workflows/watch.yml`: every ten minutes, the api's `/health` (with its database) and the site's
home page over HTTPS, and their certificates, which must last 14 days more. A failure is tried again for five minutes,
longer than a deploy stops the api; then the run fails, and GitHub writes. It holds no right, no secret, no action of
somebody else, and nobody's pull request starts it.

- **To turn it on**, once the addresses answer: Settings › Secrets and variables › Actions › Variables, `SOUFFLE_LIVE_DOMAIN` =
  the bare domain (it asks `https://<domain>` and `https://api.<domain>`). Without it nothing runs. Removing it is the
  switch for a planned stop.
- **Who gets the e-mail**: the person who made the schedule, then whoever last changed its `cron` line, or turned the workflow
  back on; if their GitHub settings ask for it (Settings › Notifications › Actions, « Failed workflows only »). Check that
  setting. A run that fails every ten minutes may write every ten minutes.
- **What GitHub does not promise** (its documentation, read on 2026-12-16): a scheduled run may start late, most of all at the
  start of an hour, and some are dropped when it is busy. So an outage may be told after twenty minutes rather than ten.
- **It stops by itself**: in a public repository GitHub disables a schedule after 60 days without activity in it. To turn it back
  on: Actions › Watch › Enable workflow, or `gh workflow enable watch.yml`. Look at it when a month went by without a commit.

**On the VPS**, `souffle-guard`, every hour at 17 minutes past (and once after a start, if it missed one):

| What | Told when |
|---|---|
| Souffle's own disk | 70 % full, or not mounted |
| The VPS's disk, every project in it | 85 % full (`SOUFFLE_GUARD_ROOT_PERCENT` in `/etc/souffle-deploy.conf`) |
| The memory the kernel can still give | under 300 MiB (`SOUFFLE_GUARD_MEMORY_MIB`, same file) |
| Souffle's containers, and no other | one does not run, fails its health check, or restarted three times since the last look; or Docker does not answer |
| The last dump here, and its copy off the VPS when `SOUFFLE_BACKUP_REMOTE` is set | older than 26 hours, or none |

One e-mail a day per problem, through `apps/api/deploy/alert.sh`, to `SOUFFLE_ADMIN_EMAILS`; one more when two looks in a row no
longer find it: for the disks and the memory, a few points under the limit, so that a value hovering around it is one
problem. Its notes are on the VPS's own disk; when that one is full they go on in memory (`/run/souffle-guard`), or every
problem would be told every hour. If Brevo does not answer, nothing is noted as said and the next look tries again. It deletes and restarts
nothing: it writes, and somebody decides. A deploy in progress is not a problem: its containers are left for
the next look. What to do for each e-mail: `apps/api/deploy/RUNNING.md`, « What the guard says ». It starts looking once `.env`
exists, and looks at the site once it has been put in place.

- `sudo souffle-status`: what is online, the last deploy, the containers, the disks, the dumps, what the guard found, the hour and
  the module of the api's last errors. It shows no secret, no address and nobody's words, so it can be pasted anywhere.
- `journalctl -u souffle-guard`: what each look found. `systemctl list-timers souffle-guard.timer`: the next one.
- A VPS that is down writes nothing: that is what the first half is for.

**Swap.** When the VPS has none, `install.sh` makes a file of 2 GB (`/var/lib/souffle.swap`), so that a peak of memory slows the
VPS down instead of having the kernel kill a container, whoever's. `vm.swappiness = 10`: used when memory is short, not by
habit; that setting is the whole VPS's. Souffle's containers have no part of it, their cap being the same with and
without swap. A VPS that already has some is left as it is.

## What pages may be

The back office and the site are pages a build made, and nothing else of a build: no image, no Caddyfile, no compose
file. `caddy:2` comes from Docker Hub, the same image for both, started with no capability and none to gain; what it
says of every answer is a Caddyfile from git, mounted read-only (`apps/api/deploy/Caddyfile.admin`,
`apps/web/deploy/Caddyfile`: for the site, scripts from our files only and nothing kept without asking).

- **What arrives.** For the back office, the tar of its built pages. For the site, a tar of three files: `pages.tar`
  (the build's tar, byte for byte: the deploy job never opens it), `compose.yaml` and `Caddyfile` (git's). Anything
  else in it is refused.
- **The same checks for both** (`extract_pages` in `apply.sh`), those of « Who can deploy »: a first header whose
  checksum holds, read from stdin by GNU tar, files and folders only, short names that stay inside, no setuid bit, no
  entry twice, no more bytes said than held, its first page there (`connexion.html`, `index.html`). `pages.tar` goes
  through them on its own, after the tar that holds it.
- **The swap.** The pages are extracted beside (`<folder>.new`, removed when `apply.sh` ends, however it ends), set to
  `0644` and `0755`, dated now (Caddy's `ETag` is a file's date and size: with the build's dates, a browser that holds
  a bad file of the same name, size and date would be told it did not change), then exchanged inside the folder Caddy holds: `/opt/souffle/admin`, `/opt/souffle/site`. Those of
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

After the first install of `apps/api/deploy/COOLIFY.md` steps 1 and 2 (`/opt/souffle` does not need to exist yet).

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
   - **Check**: one line says `Souffle's disk: … MiB in /var/lib/souffle`, and `df -h /var/lib/souffle
     /var/backups/souffle` shows the same filesystem of 10 GB twice (« Souffle's own disk »).
   - **Check**: `swapon --show` names one swap, `cat /proc/sys/vm/swappiness` prints 10 if the line `Swap:` says
     `/var/lib/souffle.swap`, and `systemctl list-timers souffle-guard.timer` shows its next look.
   - **If** it stops on `Souffle's disk and the swap file take 12288 MiB and leave 1024`: the VPS has not that much free; free some, or
     Mathis decides another size.
   - **If** it stops on `findmnt refuses it with this line`: `/etc/fstab` is as it was. `findmnt --verify` says what it
     reads of it.
   - **If** it stops on another `ERROR`: neither the user, nor its key, nor the scripts are installed (a run again keeps
     those of before); Souffle's disk may be, and the next run finds it. `timeout is missing`: `apply.sh` cuts with it what waits for a
     build's container (coreutils). `GNU tar is missing`: `apply.sh` counts on GNU tar refusing a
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

`install.sh` is run again, the same way, after any change to a script of this folder that it installs: CI never changes them.
Run again with another key, it replaces the one before.

## What a run does

- **After CI on `main`**: each target whose paths changed since the commit of the last run that went through is built
  (`apps/api/` → api; `apps/admin/`, `packages/design/` → admin; `apps/web/`, `packages/design/` → site). A run refused,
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
  and the image and files of before come back if the dump or the health check fails or does not end in time (« What a
  deploy waits for »). Once the new image runs, the api's older images are removed: the one that runs and the one
  before stay, and only images named `souffle-api` under a deploy's tag are touched; the site comes back to the pages
  and the files of before if its Caddy does not start. What compose and the health check say stays on the VPS, in
  `/var/lib/souffle-deploy/api.log` and `site.log`, which root alone reads: it may quote an image's config or what its
  container prints, a secret or a line GitHub would obey; the run's log says which command failed and its status. Of
  what one command says the first mebibyte is kept, and a command that says more is ended there (a build's container
  decides how much it prints); the logs of a target are emptied when its next deploy begins. What
the VPS does say is printed by the workflow with the runner's commands off (`::stop-commands::`, with a token drawn
for each deploy): neither « ::error:: » nor « ##[error] » in it is obeyed. The
  folders of the back office and of the site (`/opt/souffle/admin`, `/opt/souffle/site`) end with exactly the pages
  sent; those of the deploy before wait in `/opt/souffle/admin.before` and `/opt/souffle/site.before`, which nothing
  serves. A page left open across a deploy may ask for a file that is gone: reload it. Each prints the tag that ran before.
  `/etc/souffle/secrets` is never written, `.env` only as said above, the api's logs never printed: the Actions
  log is public.

## Back

- One deploy: by hand on the VPS, as `apps/api/deploy/RUNNING.md` « Rollback » and `apps/web/deploy/README.md` « Back » say,
  or with the Mac scripts from the older commit. The workflow never sends a commit older than what runs.
- The back office, to the pages of the deploy before, as root on the VPS. The folder is emptied, never replaced: Caddy's
  container holds the folder itself, and would go on serving one that was renamed. `cp -r`, never `cp -a`: the files
  must get the date of now, or a browser may keep the bad ones (« What pages may be »).

  ```sh
  cd /opt/souffle && find admin -mindepth 1 -delete && cp -r admin.before/. admin/ \
    && cp /var/lib/souffle-deploy/admin.before.tag /var/lib/souffle-deploy/admin.tag
  ```

- What a bad build of the back office left. On the VPS, nothing to do after the next deploy from the workflow: the
  folder then holds its pages only. The pages of the bad build stay in `/opt/souffle/admin.before`, served by nothing,
  until the deploy after: `rm -rf /opt/souffle/admin.before` removes them now. The Mac's `ship-admin.sh` goes
  the same way. None of this reaches a browser that
  opened the bad pages: they ran there as the signed-in admin, and may have left a service worker or stored data. In
  that browser, clear the site data of the back office's address. A browser that fetches a service worker gets 403
  on every address of Souffle, so a bad page cannot install one: the back office's Caddy and the site's say it, and
  for the api, whose image is a build's, the proxy in front does (Traefik itself, by labels of the api's own container;
  `apps/api/deploy/Caddyfile` says it where our own Caddy is the entry). Nothing a build makes is kept
  by a browser without asking either: every file is served `no-cache`, `/_astro` included, with a date that is the
  deploy's, not the build's.
- The site, to the pages of the deploy before, and what a bad build of it left: `apps/web/deploy/README.md`, « Back ».
- A bad build of the api (a crate, a base image). Its code ran in the api's container, with the provider keys, the
  proxy's secret, and the database as the role `souffle`, so every row, read and written. It never ran as the owner:
  the migrations are git's SQL, applied by psql. **A clean deploy replaces the container and nothing else.** It leaves
  no file of the bad build (the container cannot write its own, the older images go), no table, trigger or function
  (its role can make none), and what it changed of itself (its password, its settings) is put back once it is
  stopped, before anything else starts. But the rows stay
  as it left them, and what it read stays read. Getting back is `apps/api/deploy/RUNNING.md`, « After a bad build of the
  api », whose order matters: the api stopped first, a new password for its role, then `rebuild.sh`, which starts
  Postgres on a new volume, takes the schema from the migrations and only the rows of a dump made before the bad
  deploy, and signs everybody out; then the provider keys, the proxy's secret, and what Mathis decides for
  `trial-history.key` and for telling people. `apps/api/deploy/test.sh` plays it, with a trigger the owner's role
  planted (what a bad migration could leave), which must be gone.
- The whole thing: on the VPS, as root, `userdel souffle-deploy && rm -r /home/souffle-deploy /etc/sudoers.d/souffle-deploy
  /usr/local/sbin/souffle-deploy-* /etc/souffle-deploy.conf /var/lib/souffle-deploy`; in GitHub, delete the three secrets.
  Nothing else of Souffle changes.
- The key leaked: run `install.sh` with a new one, replace `DEPLOY_SSH_KEY`. The old one opens nothing any more.
