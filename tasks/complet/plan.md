---
validated: yes (Mathis, 2026-12-15, « Je valide tout le plan sinon on peux continuer »)
branch: feature/souffle-complet
services: macos, server, design
track: full
---

# complet: everything left, in one merge request

## Context
Mathis, 2026-12-13: « continue sur toutes les phases », « tout dans une seule merge request », led by Claude with agents,
one big round of live tests when he is back. This branch holds live correction (#30), mute while dictating (#33), the
Notetaker (#32) and the server; their own plans stay the reference for their rules.

## Decisions
- One branch, one merge request; it replaces #30, #32 and #33. Mathis alone merges (Mathis, 2026-12-13).
- Réglages has one tab per module: Dictée, Correction, Réunions, Compte, Avancé. Asked by Mathis on 2026-12-13 (« bien
  structurer les réglages avec des onglets pour chaque module »), so built before the rest of phase 2. Live correction
  moves there from Plume: one setting, one place; Plume keeps words, shortcuts and tone (Claude, to confirm). Its look is approved (Mathis,
  2026-12-13: « Très bien pour le style des réglage »).
- Only workstreams whose own plan is already validated are coded while Mathis is away: `server` (validated 2026-12-12)
  and `notetaker`. The phases below and `tasks/web-fields/plan.md` wait for his explicit yes.
- Anything that needs a live Mac, a voice, an account or a payment is prepared as far as possible, then goes to
  `tests.md`: nothing is said to work before it has been seen working.
- Phase 5, the two points its third review left open, both approved by Mathis on 2026-12-15:
  - The api believes a visitor's address from our proxy alone. Traefik (a middleware on every router that leads to the
    api) and our Caddy write `X-Souffle-Proxy: $SOUFFLE_PROXY_SECRET` in place of a client's own; the api reads
    `X-Forwarded-For` on a request that carries it, compared in constant time, and takes the header off.
    `SOUFFLE_TRUST_FORWARDED_FOR` is gone: without a secret (a local run) the caller is the visitor. The secret is one
    line of the VPS's `.env`, drawn there; never in git.
  - The site is served as files, like the back office: no image of a build runs for it. A build hands over a tar of
    its pages; `apply.sh` gives it the checks and the swap of the back office's (one set of functions for both), and
    starts the VPS's own `caddy:2` with the compose.yaml and the Caddyfile of git; taken back, pages and files, when
    Caddy does not start. The installer has a folder of its own that no deploy writes (`ship.sh` sends it from the
    Mac), and pages that give an installer the VPS lacks are refused. `apps/web/deploy/image.sh` and `Dockerfile` are
    gone; `image.py` reads the api's image only. `caddy:2` stays taken by tag, as for the back office.
- Phase 5, the one case of the fourth review left open (Mathis, 2026-12-16): the roles are separated. `souffle_owner`
  owns the database and every object in it, and only a migration task connects as it, once per deploy, before the api
  starts (`souffle-api migrate`, the compose service `souffle-migrate`, in the local, VPS and Coolify variants alike);
  the api's role `souffle` gets `SELECT`, `INSERT`, `UPDATE`, `DELETE` and sequences through default privileges and
  owns nothing, so it can neither take a right back, add a trigger, force row security nor alter the database. The
  server no longer migrates at start. The owner's password is a secret file (`owner.password`) the api's container
  never sees.
- Phase 5, the migrations (Mathis, 2026-12-16): they are no longer applied by the build's binary. The migration task is
  the official `postgres:17` with its `psql`, running `server/deploy/migrate.sh` on the SQL files of `server/migrations`
  as they are in git (on the VPS, `/opt/souffle/migrations`, sent by the deploy job from its own checkout or by
  `ship.sh`, never by a build job): each in its own transaction, in version order, recorded in `_sqlx_migrations` as
  sqlx 0.9.1 records it (version, description, success, SHA-384 checksum, execution_time), those already applied
  skipped, the run refused when an applied one's checksum differs or one failed. `souffle-api migrate` stays for local
  runs; `cargo test` is unchanged.
- Phase 5, the disk (Mathis, 2026-12-16): Souffle is capped at 10 GB. Postgres's data and `/var/backups/souffle` live
  on a filesystem of that fixed size which `install.sh` makes once, so that Souffle can never fill the disk other
  projects share: a file set aside with `fallocate`, holding ext4, mounted in `/var/lib/souffle` (a file and not a
  quota: a quota needs the VPS's own filesystem made or mounted for it). `temp_file_limit=1GB` in Postgres's command
  in the compose, not on a role, which `open` resets. Before each dump `backup.sh` checks the room: the oldest dumps
  go first, never the three newest; without room it removes nothing, makes no dump and the admins are told. When the
  cap is reached Souffle's writes fail; nothing outside is touched. From 70 % full the admins get one e-mail a
  day (`alert.sh`); RUNNING.md, « A larger disk », says how the file and its filesystem grow while everything runs.
  Mathis keeps 10 GB: the VPS has 38 GB of disk, 30 free (read on 2026-12-16).
- Phase 7, the points the two reviews of its server part left open, decided by Mathis on 2026-12-15:
  - A payment that changes the plan (by the month to by the year at the portal, or any new subscription) opens 14 days
    on that payment's amount; only a plain renewal of the same plan opens nothing. `withdraw_until` and `refund_cents`
    follow.
  - Buying for life no longer ends a running subscription at once: it stops at the end of its paid period and is never
    renewed. A withdrawal of the lifetime purchase leaves that period as it is; a withdrawal of the subscription itself
    still works within its own 14 days. Lifetime wins while both exist; nothing is charged again.
  - Departures are kept three years, not one.
  - Deleting an account within 14 days: the app offers to withdraw first. The server lets the deletion go even while a
    refund is owed: the customer row stays, the refund is still followed and we are told if it fails.
  Mathis updates the site's legal pages and the app himself.

## Phases

### Phase 1: the corrections are right more often
Services: macos
Sensitive: no
Structure: `SouffleCore/LiveCorrection/CorrectionPrompt.swift`; a corpus in `apps/macos/scripts/live-correction/corpus/`
Interfaces: none
- [x] A corpus of French lines as people type them (mails, chat, notes), with the expected correction, right lines included
- [x] The prompt measured on it before and after, per kind of mistake, with the model used in the app
- [x] Capital at the start of a sentence in mails and documents; a chat line keeps its small letters and its open end.
      Changed while doing it (Claude, 2026-12-13): never a final point or question mark, anywhere, because the line may
      not be finished
Verification: the table of results before and after is written here; no right line is changed.

Results, 2026-12-13, `scripts/live-correction/bench/run.sh` (54 lines per half; Haiku 5.5, effort low, no thinking, as in
the app, plus about 600 tokens of context the command line adds). Synthetic lines, so a direction, not a promise:

| Corpus | Prompt | Right | Mistake left | Line damaged |
|---|---|---|---|---|
| `tune` (prompt adjusted on it) | `live-4`, before | 70 % | 4 % | 26 % |
| | `live-5`, after, 3 runs | 93 % | 6 % | 1 % |
| `check` (kept aside) | `live-4`, before | 65 % | 7 % | 28 % |
| | `live-5`, after, 3 runs | 95 % | 4 % | 1 % |

Played again on the final guard (017322e): `tune` 151 right, 9 missed, 2 wrong of 162; `check` 154, 7, 1.
"No right line is changed" is not fully met: 3 answers out of 324 touched one (« ok » to « OK » with « deploy » conjugated,
« se sont parlé » to « parlées »). They come from the model, not from the guard. The damage before was nearly always the same: capitals and final points put on chat lines, the word being
typed completed. `CorrectionRestraint` now forbids those in code, whatever the model answers. Still missed at times: the
capital or the space before « : » in a mail, « il ma dit ». A second wording was tried for them and dropped: same score,
more damaged lines (5 against 3). Accepted: in a chat, a name typed small at the start of a sentence (« paris est loin »)
stays small, since nothing tells it from a wish for small letters; acronyms and brands are corrected. `check` has been read since: new lines are needed before the next change of prompt.

### Phase 2: the menu bar menu is short, and every page looks like the same app
Services: macos, design
Sensitive: no
Structure: `Souffle/App/` (menu), `Souffle/Home/`, `Souffle/DesignSystem/`
Interfaces: none
- [x] Menu: at most seven lines; everything else in the window (asked again by Mathis on 2026-12-13: « pourquoi cela n'a pas changé »)
- [x] Réglages in tabs, one per module
- [x] Every screen rendered at the minimum and at a large size, reviewed against the same list, differences fixed
Verification: `--render-screens` images reviewed; `make test`.

### Phase 3: Mathis tests everything in one round
Services: macos
Sensitive: no
Structure: `tasks/complet/tests.md`
Interfaces: none
- [x] One list, in order, grouped by app to launch, each line with what to do and what to see
- [x] One test build holding everything: `dist/essai-13`
Verification: Mathis goes through `tests.md`; the results are written in it.

### Phase 4: where people came from, and whether they started
Asked by Mathis, 2026-12-15 (`docs/growth.md` §4.1 and §6 item 4): measured by our own server, no site analytics.
Services: macos, server, admin, web (the privacy notice only)
Sensitive: yes (`server/src/auth/**`, `server/src/admin/**`, `server/migrations/**`)
Structure: `server/src/auth/source.rs`, `server/src/admin/newcomers.rs`, `SouffleCore/Account/HeardFrom.swift`,
`Onboarding/Steps/DoneStep.swift`, `apps/admin/src/screens/Today.tsx`
Interfaces: `PUT /v1/me/source {source, detail?}` → 204 (400 for an unknown code, words with another code than `other`, or
more than 80 characters; 401 without a session); `GET /v1/admin/stats` gains `activation {activated, eligible}` and
`sources {code: count, unsaid: count}`
- [x] « Comment avez-vous connu Souffle ? » on « C’est prêt », with a Souffle account only: six chips, « Autre » opens one line
      of 80 characters; sent once per answer, a failure is silent and not retried
- [x] The answer kept on the account (code + the words of « Autre », trimmed), replaced when given again, never logged,
      deleted with the account
- [x] Activation: dictated on 3 distinct Europe/Paris days within the first 7 (day 1 is the day of creation), counted among
      the accounts created in the period whose 7 days are over
- [x] « Aujourd’hui »: a tile « Activés » (x sur y, %) and a card « D’où ils viennent » (accounts created in the period)
- [x] One sentence in the privacy notice
Verification: `cargo test` (route, activation days and boundaries, logs), `./scripts/test.sh`, `bun --bun run test`;
`--render-screens` `onboarding-6-source*.png` looked at; « Aujourd’hui » seen at 1728, 1024 and 390 px against the local stack.

### Phase 5: a merge to main deploys, and only Mathis can make it happen
Asked by Mathis, 2026-12-15 (« des bonnes pipelines GitHub Actions pour deploy […] personne peut deploy à part moi »; the
repository is public).
Services: server, web, admin, ci
Sensitive: yes
Structure: `.github/workflows/deploy.yml`, `deploy/vps/` (`install.sh`, `gate.sh`, `apply.sh`, `image.py`, `test.sh`,
`test-image.sh`, `README.md`), `apps/web/deploy/` (`pages.sh`, `ship.sh`, `compose.yaml`, `Caddyfile`, `test.sh`),
`server/src/http/client_ip.rs`, `server/src/main.rs` and `config.rs` (the `migrate` mode, local runs), `server/deploy/`
(`compose.yaml`, `compose.coolify.yaml`, `compose.vps.yaml`, `Caddyfile`, `Caddyfile.admin`, `postgres-init.sh`,
`migrate.sh`, `data-volume.sh`, `backup.sh`, `restore.sh`, `restore-check.sh`, `rebuild.sh`, `ship.sh`, `test.sh`,
`test-coolify.sh`)
Interfaces: SSH command `version | api <tag> | admin <tag> | site <tag> <domain>`, one tar on stdin (for the site:
`pages.tar`, `compose.yaml`, `Caddyfile`; for the api: `image.tar`, `deploy/`, `migrations/`); `SOUFFLE_PROXY_SECRET` (or `_FILE`, at least 32 characters) in place of
`SOUFFLE_TRUST_FORWARDED_FOR`; header `X-Souffle-Proxy` between our proxy and the api; compose services `souffle-api`
and `souffle-admin`, `souffle-migrate` (`postgres:17` running `migrate.sh` on `../migrations`, before the api; with
`postgres` on the network `database` alone, under the alias `souffle-postgres`); three roles in Postgres, `postgres` (superuser,
`postgres.password`, given to Postgres's container alone), `souffle_owner` (owns the schema, used by the migrations
alone, `owner.password`; locally `SOUFFLE_OWNER_PASSWORD`) and `souffle` (the api's, rows only,
`database.password`, the one `database.url` holds; locally `SOUFFLE_DB_PASSWORD`); `postgres-init.sh [open | database
<name>]`; `SOUFFLE_POSTGRES_VOLUME` in `.env`,
written by `rebuild.sh <dump>`; every column of any length has a limit in the schema; Souffle's own disk
(`/var/lib/souffle.img` mounted in `/var/lib/souffle`, 10 GB; `postgres/<volume>` for the data, `backups` shown by
`/var/backups/souffle`); `data-volume.sh [volume]`; `SOUFFLE_BACKUP_RESERVE_MIB` in `.env` (2048 by default); the
Traefik router `souffle-no-service-worker`; `/var/lib/souffle-deploy/*.log` hold 1 MiB a command at most
- [x] `deploy.yml`: after CI passed on main of this repository, or by hand from main on a commit where CI passed; builds
      without any secret; one job in the environment `production` (Mathis approves each run) sends what the VPS lacks
- [x] On the VPS, a user whose key runs `gate.sh` only, and `apply.sh` as root through one sudo rule: no shell, no other
      command; the secrets never written, of `.env` only the tag (the site's `.env`, one line, is written whole); the
      api and the site taken back when the new one fails
- [x] What a build hands over is read as hostile: Docker never reads its `image.tar` (`image.py` checks it, then writes
      the archive `docker load` is given), an image says nothing Traefik or Coolify would obey, the back office's
      folder holds exactly the pages sent (`deploy/vps/README.md`, « What an image may say »)
- [x] Every workflow: read-only token by default, actions pinned by SHA, no secret where a pull request runs;
      `.github/dependabot.yml`, `SECURITY.md`
- [x] The api believes a visitor's address from our proxy alone, which proves itself with a secret of the VPS's `.env`
- [x] The site is files served by the VPS's own Caddy with git's Caddyfile; the installer in a folder no deploy writes
- [ ] Mathis: the first install, in this order. `deploy/vps/install.sh` on the VPS (it asks for `timeout` and GNU tar,
      and takes 10 GB for Souffle's own disk and 2 for a swap file: 13 GB must be free),
      the three secrets of `production`, a first run by hand, which leaves the image and the files and starts nothing;
      then `server/deploy/COOLIFY.md` from step 2: the secrets as README.md « 6. The secrets » says (eight files, among
      them `postgres.password` for the superuser, `owner.password` for the role of the migrations,
      `database.password` and `database.url` for the api's), `.env` with `SOUFFLE_PROXY_SECRET`, the first `docker compose up`; the installer sent once with
      `apps/web/deploy/ship.sh`
Fourth review (2026-12-15), two reviewers, every finding fixed and tested (474fdc0, 6cec739, c04d15e, 98a6959, 2cda678,
cab8669, 4b6dfe3, 9afc7a0; the roles separated on 2026-12-16: 27cf5c6, d3e593b, d702db4; the migrations by psql:
6d6d30f and the VPS side after it; results in « Tried and failed », fifth entry):
- 1, the api as Postgres's superuser: the role `souffle` (`postgres-init.sh`), Postgres held and on an internal network,
  `rebuild.sh` and RUNNING.md « After a bad build of the api », played with a planted trigger.
- 2, no time limit: every wait on a build's container cut (`apply.sh`, `backup.sh`, compose's own health check); a dump
  that does not end stops the api and ends its role's sessions; what the role may say of its database is put back
  before each dump. A block from inside the database by the api's role (its own rights on a table taken back, row
  security forced) is closed by the separate roles Mathis decided on 2026-12-16 (« Decisions »), and the owner's role
  never reaches a build: the migrations are git's SQL, applied by `postgres:17`'s psql.
- 3, entries: 32 768 at most, 4 KiB each against the cap; the api read-only; older api images removed.
- 4, the site's service worker: 403. 5, `##[`: names checked before printed, `shown()`, `::stop-commands::`.
- 6, `rootfs.diff_ids`. 7, `souffle-api`, `souffle-admin`. 8, `//` and `/./` refused, README and this plan corrected.
Final review (2026-12-16, two reviewers at f11b6ba, both « ship: no »), every finding fixed and tested (« Tried and
failed », sixth entry):
- 1, the roles were put back while the api that could undo it still ran: now once it is stopped and its sessions
  ended, so before the migrations, the new api, the image before when a deploy is taken back and a second dump; the
  dump is the owner's.
- 2, a build's container filled the shared disk through `apply.sh`'s logs: 1 MiB a command, the answer of `/health`
  not kept, a target's logs emptied when its next deploy begins.
- 3, nothing refused a service worker in front of the api: Traefik (a router of git) and our Caddy answer 403.
- 4, `/_astro` kept for a year under names nothing checks: `no-cache` with its ETag, the site and the back office.
- 5, minors: psql reads a migration itself, a version no BIGINT holds is refused, the rotation check of `rebuild.sh`
  is true, sessions are ended at once, two stale comments.
- The disk (« Decisions »): Souffle's own filesystem of 10 GB, `temp_file_limit`, the room checked before each dump.
What watches it (approved by Mathis on 2026-12-16; layout fixed here before the code): no Grafana, no Prometheus, no
Docker socket given to anything.
Structure: `.github/workflows/watch.yml` (inline, no checkout) and `deploy/vps/test-watch.sh`; `deploy/vps/facts.sh` (what is
read: disks, containers, dumps; sourced by `apply.sh`, `guard.sh` and `status.sh`), `guard.sh` with `souffle-guard.service`
and `.timer`, `status.sh`, `test-guard.sh`; the swap in `install.sh`; `memswap_limit` in the compose files;
`server/src/billing/mod.rs` and `main.rs`; `server/deploy/{RUNNING.md,test.sh,backup.sh}`
- [x] From outside: a scheduled workflow asks the api's health, the site's home page and how long their certificates last
- [x] On the VPS: an hourly guard (disks, memory, containers, the last dump and its copy), one e-mail a day per problem
- [x] `status.sh`, read-only
- [x] A swap file of 2 GB, and the containers' memory caps still true
- [x] The server does not start with a Stripe key and nobody to alert
- [x] RUNNING.md for the money part; `refunds`, `settle` and `retry` run in `server/deploy/test.sh`
- [ ] Mathis, once the addresses answer: the repository's variable `SOUFFLE_LIVE_DOMAIN` (the domain alone), and his own GitHub
      setting that sends an e-mail when a workflow fails (`deploy/vps/README.md`, « What watches it »)
Last reviews of the deployment (2026-12-16, Opus and Fable at ca94c21, both « ship: no »), every finding fixed, test first:
- 1, critical: a large object made by the api's role failed every dump, so every deploy. `--no-large-objects`; a restore skips
  what that role owns (its `ALTER DEFAULT PRIVILEGES` stopped it). Nothing else a role without a table may make was found.
- 2, critical: the refusal of a service worker went away with the back office's container. Now labels of the api's own
  container, answered by Traefik itself (`ipAllowList`, seen on 3.6), and the api's routers exclude such requests.
- 3: `ship.sh` and `ship-admin.sh` go through `apply.sh` (roles put back, waits bounded, pages swapped). 4: sessions end by
  role, whatever the database, and `restore.sh` closes the old base. 5: pages are dated by the VPS, not the build. 6: the
  disk before any script, `/etc/fstab` changed on a copy `findmnt` reads, the image formatted under another name.
  — showed: the checks of `deploy/vps/test.sh` run on ca94c21 without stopping: 33 fail, four of them the swap caps and several
  the consequence of the first large object; `test-coolify.sh` there answers 200 to a service worker, the back office stopped.
  At fc60c50: 387 checks with each image store, `server/deploy/test.sh` 206, `test-coolify.sh` 42, the site's 57,
  `test-guard.sh` 44, `cargo test` 412. Without a test: the image formatted under another name.
Reviews of the same deployment at 292fdb8 (2026-12-17, Opus and Fable, the same two critical findings), fixed at their root,
test first:
- 1, the api that runs could refuse every deploy from its own role (`ALTER ROLE` never committed, or without end): the
  first `open` ran while it was up. Now the api is stopped first, always; its sessions end, the roles are put back, then one
  dump, the migrations, the start. The second dump and status 75 are gone. Postgres that does not answer is restarted once,
  then the deploy gives up and names the way out. `lock_timeout` of 10 s for the superuser's sessions. The price: the
  service is away for the time of a dump more at each deploy.
- 2, one row of 200 MB (two or three on the disk) had `pg_dump` killed at 512 MiB: a limit on every column of any length
  (`20261217090000_no_text_without_a_limit.sql`), a test that refuses a new column without one, the way out by hand in
  RUNNING.md. Found on the way, the same end by another door: 600 MB of comments on large objects, which any role may make;
  the dump leaves comments out (`--no-comments`, our migrations write none).
- Minor: a margin around the guard's limits, its notes in `/run` while the VPS's disk is full, the copy off the VPS not said
  to be over when it was not looked at; `souffle-status` counts the errors logged inside a request; `restore.sh` says what
  it leaves aside and refuses a dump where the api's role owns more than rights; `init: true` for Postgres.
  — showed: the new checks on the code of 292fdb8: 16 fail in `deploy/vps/test.sh` (one row keeps the deploy from the Mac out
  too), four in `server/deploy/test.sh`. At 91fc5d2: 396 checks with each image store, `server/deploy/test.sh` 216,
  `test-coolify.sh` 42, the site's 57, `test-image.sh` 232, `test-guard.sh` 54, `test-watch.sh` 21, `cargo test` 421. Not seen
  failing before: the refusal of `restore.sh`.
- The recheck of 749d6c1 (two reviewers, blind to each other) found one thing, the same: a deploy nobody reads any more (a run cancelled, a
  network cut) died with the api stopped. Whatever ends `apply.sh` while the api is away now brings the one before back; the cut is played
  over a real SSH in `deploy/vps/test.sh` (red before). 399 checks with each image store.

Verification: `deploy/vps/test.sh` passes with both image stores (as it is, then `SOUFFLE_TEST_IMAGE_STORE=containerd`:
install, refusals, the three deploys, roll-backs, sudo, forged images); `deploy/vps/test-image.sh`; `actionlint` and
`zizmor` find nothing; `shellcheck` on the new scripts; `cargo test`, `server/deploy/test-coolify.sh` (whose address a
request counts under, behind a real Traefik) and `apps/web/deploy/test.sh` (the pages, the Caddyfile, the installer).

### Phase 6: people who want Souffle on Windows leave an address, and hear the day it exists
Asked by Mathis, 2026-12-15 (« Les deux mais facultatif le numéro de téléphone »; `tasks/site/plan.md`, « Decisions »).
Services: server, web, admin
Sensitive: yes (`server/migrations/**`, `server/src/admin/**`; personal data in a new table)
Structure: `server/src/windows/` (`phone.rs`, `waitlist.rs`, `routes.rs`), `server/src/email/windows.rs`,
`apps/web/src/pages/windows*.astro`, `apps/web/src/sections/windows/`, `apps/web/src/components/api.ts`,
`apps/admin/src/screens/Today.tsx`
Interfaces: `POST /v1/windows` (form `email`, `phone?`, `website` honeypot; no app version) → 303 to the site
(`/windows/merci`, or `/windows#adresse|telephone|plus-tard`); `GET /v1/windows/confirm|leave?token=` → a page with one
button that posts to the same path → 303 (`/windows/confirme`, `/windows#efface`, `/windows#lien`); `GET /v1/admin/stats`
gains `windows_waiting`; `SOUFFLE_SITE_URL` (default `https://trysouffle.com`); `SOUFFLE_SITE_API` at the site's build
(default `https://api.trysouffle.com`)
- [x] The form on `/windows`, without script: e-mail, phone « facultatif », one button, one promise, the privacy link; every
      « Windows, bientôt » and the question « Et Windows ? » lead there
- [x] Double opt-in: one e-mail with a link to confirm (24 hours), purged within 48 hours unconfirmed, 24 months at most
      confirmed; a link to leave in every e-mail deletes the row; the same answer whether the address was there or not
- [x] Strict input: the server's address type, phone of 6 to 20 digits kept as « + » and digits, honeypot, a small form
      only, per network and per mailbox limits, the day's e-mails shared with sign-in; never the address or phone in a log
- [x] « Aujourd’hui » shows how many confirmed; no list of addresses in the back office
- [x] `form-action 'self' https://api.trysouffle.com` on the site; one paragraph in the privacy notice
- [ ] Mathis: the API live at `api.trysouffle.com`, then the site deployed, for the form to work online
Verification: `cargo test` (form, refusals, honeypot, repeated address, links valid, reused and expired, leave, purge,
limits, logs), `cargo clippy`, `cargo sqlx prepare --check`; `bun --bun run test` in `apps/web` and `apps/admin`;
`apps/web/deploy/test.sh`; the form posted, confirmed and left in Chrome against the local API at 1728 and 390 px.

### Phase 7: leaving a subscription, and changing one's mind within 14 days
Asked by Mathis, 2026-12-15 (« Okay je valide tout », on the seven sketches of the canvas, « 18 · À construire », with the
automatic refund and the offer of two months at 4,49 €; « Renoncer au contrat ici » is too visible: a small link, not a row).
Services: server, macos, web, admin
Sensitive: yes (money: refunds and coupons; `server/migrations/**`; a page reached by an e-mail link)
Structure: `server/src/billing/` (`stopping.rs`: stop and resume; `withdrawal.rs`: the 14 days and the refund; `reason.rs`;
`stripe.rs` gains the calls), `server/src/email/` (acknowledgements, reminder), `apps/macos/Sources/Souffle/Home/Offers/`,
`apps/web/src/pages/resilier.astro`
Interfaces: `GET /v1/me` billing gains `withdraw_until` (null past the 14 days) and `can_take_offer`;
`POST /v1/billing/stop {reason?}`, `POST /v1/billing/resume`, `POST /v1/billing/stay` (the half-price offer),
`POST /v1/billing/withdraw {reason?}`; from the site, a form posts an e-mail address, the link received opens a page of the
api with the same choices; `GET /v1/admin/stats` gains the reasons, counted
- [x] Stop at the end of what is paid, resume until then, both at Stripe first; acknowledgement by e-mail with date and time
- [x] Withdraw within 14 days of the purchase (not of a renewal), month, year or lifetime: the whole amount back through
      Stripe, the subscription ended at once, once only even if asked twice at the same time; acknowledgement by e-mail
- [x] Monthly subscribers are offered two months at 4,49 € once, on the sheet that confirms, never as a step of its own
- [x] The reason is optional, one of five, never a free text
- [x] The yearly renewal is announced by e-mail between one and three months before
- [x] The app: « Carte et factures », « Résilier votre contrat », the small link « Renoncer au contrat ici », the two sheets
- [x] The site: `/resilier`, « Résilier votre contrat » in the footer, the terms say where both are, no `<mark>` left but
      the mediator's
- [x] The boards leave « À construire » for « 12 · Compte et essai »
Verification: `cargo test` against the fake Stripe (refund once, refused after 14 days, a renewal opens no new 14 days,
Stripe away changes nothing, offer once); `./scripts/test.sh`; `bun --bun run test`; then one purchase, one stop, one
withdrawal in Stripe's test mode.

Server, app, site, back office and boards written and committed. Missing: the two reviews of the server part, the e-mails and
the page of the link looked at in a browser, and the run in Stripe's test mode.

Review fixes (2026-12-15, two reviews of the server part, 68ae3f4 and what follows): a refund is kept with its id, amount
and status (`refunds`, `billing/refund.rs`), read again at night and on `refund.updated`/`refund.failed`; a withdrawal is
done once every refund left, « reçue » by e-mail until then, « parti » after; a refund that comes back is asked once more
under a new key, then left to us, and each failure is told to us; a key that got an error is not used again. What a
withdrawal covers gives nothing from the request on. A request written in time is never forgotten: the night or the next
event finishes it, and tells us every night it cannot. A stop is written before Stripe is asked, then confirmed or dropped
at night. E-mails the law wants are taken, then marked sent. A purchase is a payment (M3), lifetime lets a subscription
run out (M4). Reasons are counted by month and kept on a request only until counted. `withdraw_until` is the first
deadline. A cap per address and network for the site's links.

Redone (2026-12-16, after the second round of reviews; see « Tried and failed »): access, money and acknowledgements apart,
each withdrawal on its own. A withdrawal is a request of its own (its own time, its own deadline), with the payments it owes
in `payments_owed` (one row per payment for ever); it ends what it covers at once, Stripe away or not. Stripe then stops
the subscriptions it ends (retried every night), each payment goes back on its own, and what the subscription billed since
joins it; an error on one stops nothing else. Where a payment stands is read from the refunds table (never the charge's
`amount_refunded`); a part refunded by hand settles only its amount; only a lost dispute settles a payment, an open one holds
it. A refund waiting more than three days, a request more than ten days old, a refusal, a dispute, a refund that came back:
told to Mathis once a day per request, by its id. `support.sh refunds` lists what is owed, `support.sh settle` records money
given back outside Stripe, and « parti » then leaves with that amount. A payment given back for nothing is followed the
same way. Every request gets « reçue » when asked, then « parti » once settled, sent by whatever settles it. A resume
whose answer was lost, or one made at the portal, undoes the earlier stop. A subscription stopped after a
refused card has its unpaid invoices voided before « vous ne devez rien » is written (Mathis, 2026-12-16). Reasons are
counted at the request and never kept on it: a stop Stripe then refuses is counted too (a request retried the same day is
not counted twice; one asked again after the night dropped it is).

Final reviews of the money part (2026-12-16, Fable then Opus, both « ship: no », no critical; migrations
`20261216180000` and `20261216190000`, two files because the first was already applied to the shared test database when
the second review came). A payment is settled when what went back reaches what was owed, each part for its amount: card,
hand, bank; settled by hand no longer settles it for good, and `settle` adds. A dispute open never closes the 14 days: the
request is written, held, and told to Mathis; only what the bank gave back (a dispute lost, for its amount) is left out.
Each turn keeps on the payment whether Stripe cannot give it back (blocked: the only state `settle` accepts) or the bank
holds it (disputed: never by hand); the alert gives the command for the first only. What was given back outside Stripe is
kept for good in `payments_settled_by_hand` (the payment's id and the day): the three-year purge used to bring a lifetime
access back, or a second refund by card. A stop made at Stripe's portal, which is set without its cancel button, is
written and acknowledged by `sync` all the same (not counted among the reasons); a withdrawn subscription is nothing to
stop. « parti » promises that no payment will be taken only once Stripe stopped the subscription. A law e-mail the mailer
refuses is told to Mathis once a day. Left for Mathis: an open dispute still ends the access and hides the subscription in
`GET /v1/billing` (the rule of `RUNNING.md`, « a dispute opened or lost »). Since da47463 the server does not start with a
Stripe key and no `SOUFFLE_ADMIN_EMAILS`.

Closing reviews (2026-12-16, Opus and Fable at cf57f32, two majors; migration `20261216210000`). A block lasts: once
Stripe cannot give a payment back, or a part of it was settled by hand, the api never asks Stripe for it again by itself
(asked again without an amount, 14,98 € went back for 8,99 € owed, and a transfer made between the alert and `settle` was
paid twice); it goes on reading what Stripe did and telling Mathis. By hand only: `support.sh settle` (first, then the
transfer: the alert says the order), or the new `support.sh retry`, one more ask of what is left, refused once a part was
settled by hand; after it one failure blocks again. Every refund asked says its amount, the smaller of what is still owed
and what Stripe still has, and its key changes with it. `sync` writes no stop from a reading that began before a resume;
one living stop for a customer and an end (a unique index); the end of a withdrawn subscription undoes its own stops
only; `settle_by_hand` locks its payments first; a 4xx met while reading the refunds blocks too; « en entier » is not said
when the bank gave a part back; `canceled_by_retention_policy` is not a request.

Last checks (2026-12-16, Opus and Fable at fd9d7df, two regressions of the closing pass; migration `20261216230000`).
Only a turn that has read the payment at Stripe writes or lifts its dispute, right after that reading; a turn that could
not read touches no mark, except the block for a final refusal (a night without Stripe lifted the dispute of a blocked
payment, and `settle` was allowed while the bank held it). What Stripe had already given back of a payment when it is
written owed is never counted as given by us: the payment is read, then the list of its refunds, and their ids are kept
with the row (`refunds_before`), for a request, for the renewal of a withdrawn subscription and for a payment made for
nothing (3 € given back in the dashboard half a minute before the request were counted twice: 5,99 € went back for
8,99 € paid, told « en entier », no alert). When that list could not be read (a request written while Stripe was away),
the refunds made before `since` are the ones left out, without the minute of margin there was: at worst more is owed
than Stripe has left, the payment is blocked and Mathis is told, never less given back in silence. The fake Stripe of
the tests loses the answer of the refund asked, not of the list; the alert after a night without answer no longer says
what `settle` refuses, it sends to `support.sh refunds`.

One answer of Stripe for what is owed and what was given back before (2026-12-16, after the two closing checks of
3034d86, both « ship: yes » with one same root left; migration `20261216235000`). The point had been patched twice (a
minute of margin, then none): both told our refunds from the others by a clock, and took what is owed and what is
taken off it from two readings. Redone at the root, with no clock at all. A payment is read with its refunds in one
answer (`expand[]=latest_charge.refunds`): what is left of it and the refunds already out of it are of the same instant,
for a request, a renewal, a payment made for nothing, and for the last reading of a customer, which keeps them
(`withdrawable.refunds_before`) so that a request written while Stripe is away owes an amount and leaves refunds out
that are of that one reading. Every other refund of the payment counts as given back, once. Ours carry our name
(`metadata[souffle_owed]`), under the same idempotency key as before. The list is never read apart, so the turn has
nothing to block on before it knows the payment: it reads the payment first, notes the dispute, then keeps the
refunds. A turn that could not read the payment writes nothing, no block either, even when Stripe refuses for good to
show it: told as such (« Stripe refuse de montrer ce paiement »), never settled by hand, and it leaves by itself once
read again. This takes back « a 4xx met while reading the refunds blocks too » of the closing reviews: a block now
always comes from a turn that read the dispute. Simpler than keeping the instant of the reading with the row, which
was asked: an instant still compares two clocks, Stripe's and ours, in whole seconds. The alert of a blocked payment
says first to look at Stripe for what was already given back in all, and to transfer nothing if it reaches what was
paid; `support.sh refunds` shows the refunds Stripe had made before (`at_stripe_before`).

Known and left as they are: an open dispute still ends the access and hides the subscription in `GET /v1/billing`; the
server starts with a Stripe key and no admin address; a stop found at Stripe is not counted among the reasons, and who
once bought for life is not covered by that net; a withdrawal Stripe never ended would be forgotten with its request
after three years; a refund made in the dashboard and a `settle` the same day, before the night, count twice; a refusal
with a passing cause blocks until `retry`; a « parti » written while Stripe had not stopped the subscription is not
followed by a second one when it does. Not confirmed at Stripe: `cancellation_details.reason` and `canceled_at` of a stop
made at the portal, `amount_refunded` after a failed refund or a lost dispute, what a refund asked after a dispute lost in
part gives; what Stripe answers to an amount above what it has left.

Known and left after the last checks, each replayed on the code as it is (the reviewers' replays, not kept as tests):
- (Closed since: the list of the refunds is no longer read apart, and a payment Stripe refuses to show is not
  blocked.) The answer of a refund is lost, then Stripe refuses the list of the refunds with a 4xx: the payment was
  blocked, so `settle` was allowed while the refund left.
- Several events at once about a payment made for nothing: one refund leaves, once, but the others answer 503 to
  Stripe (which sends them again) and the payment is blocked for nothing 5 to 12 times of 25 (the same before this
  pass); `retry` or `settle` then.
- Stopped at Stripe then resumed at Stripe, never through the api, the older reading written between the start and
  the end of the newer: a stop is written and « Votre résiliation est enregistrée » leaves once; the night undoes the
  stop, not the mail.
- A stop found at Stripe after a resume made through the api is written and acknowledged again (a true stop made at
  the portal looks the same); stop, resume, stop for the same end acknowledges each stop.
- Migration `20261216210000` on tables that already held two living stops for one end keeps one whose acknowledgement
  had not left, so it may leave again. Not known: whether a database holds such rows.
- (Closed since, `fix/refunds`.) A refund made in the dashboard, still `pending` when its payment is written owed, that
  fails afterwards was not followed. It is now, and told after three days of waiting.
- A payment settled by hand is forgotten with its request after three years: nothing is asked again, no access comes
  back (replayed, holds).
- A `retry` whose answer is lost, then everybody at once: nothing leaves twice, `settle` and `retry` stay refused
  (replayed, holds).

Known and left after « one answer of Stripe »:
- Tried against Stripe itself, test mode, version 2026-11-18.endive (2026-12-16): `expand[]=latest_charge.refunds` on a payment is
  accepted; it gives 10 refunds at most, `has_more` true beyond, while `amount_refunded` counts them all; the list by payment gives
  the 14 made; the same idempotency key with our name added is refused (400, `idempotency_error`). When there are more than 10, the
  list is read right after (a second instant: at worst more is owed than Stripe has, blocked and told).
- A refund asked before this change, without our name, and asked again within a day under its key would be refused
  (Stripe refuses another request under a key), blocked and told. Test data only.
- A payment owed written before its refunds were kept (`refunds_before` absent, test data only) counts only our own
  refunds: one made in the dashboard since is not recognised, the payment ends blocked and told.
- A payment Stripe refuses for good to show is told every day and has no way out by hand: `settle` wants a block, and
  a block wants a reading. It is a matter of key or of account, to mend there.
- A payment blocked while Stripe gave everything back (the alert says to transfer nothing) has no clean end: `settle`
  would write « par un autre moyen » in the acknowledgement. For Mathis to decide.
- (Closed since, `fix/refunds`.) `support.sh refunds` did not show the amounts of the refunds made before.
- Several events at once about a payment made for nothing: the wrong block is not seen any more (the reviewer's
  replay, 7 runs of 25, none blocked: the refund of another turn now comes in the same answer as what is left), the
  503 answered to Stripe for the others stays, and Stripe sends them again. No test kept: it would be the test of a
  race.

API contract, as the code has it. `/v1/billing/*` wants the session and the app's version; at most 20 posts an hour per
account, payment pages included.

- `GET /v1/billing` → `{ is_open: bool, lifetime_left: int, subscription: null | { offer: "month"|"year", state:
  "active"|"ending"|"card_refused", ends_at: RFC 3339 }, withdraw_until: null | RFC 3339, refund_cents: null | int,
  can_take_offer: bool, withdrawal: null | { state: "pending"|"sent", cents: int, asked_at: RFC 3339, owed_by: RFC 3339 }
  }`. `withdraw_until` is the last second included of the first purchase to close: its day in Paris is the last day, and
  `refund_cents` is what goes back until then (less afterwards); neither counts what a request under way already owes.
  `refund_cents` is null with it. `withdrawal` sums the withdrawals under way and those whose money all left within the
  day (a person has several only when a new purchase is withdrawn while an older request waits): `pending` while one of
  them waits (Stripe away, our balance short, a refund that came back, a dispute), `sent` once all left; `cents` is, for
  each one under way, what it owed when asked, and for each one done, what went back (by card or by hand); `asked_at` is
  the last request; `owed_by` is the first instant the law holds us to: 14 days from the oldest request under way (from the
  last one when all left). A subscription is not shown beside a lifetime place, nor anything a request covers. Not in
  `GET /v1/me`.
- `POST /v1/billing/stop`, body none or `{ "reason": null | "too_expensive" | "little_use" | "missing_feature" |
  "works_badly" | "other" }` → 200, the object above, `state: "ending"`; `subscription: null` when the card was refused (it
  ends at once, and its unpaid invoice is voided). Asked again: 200, nothing more is done, also the same day after a 503
  whose subscription Stripe did end. 409 `no_subscription`.
- `POST /v1/billing/resume`, no body → 200, the object above, `state: "active"`. 409 `no_subscription`, `card_refused`.
- `POST /v1/billing/stay`, no body → 200, the object above, `can_take_offer: false`. 409 `offer_unavailable`.
- `POST /v1/billing/withdraw`, body as `stop` → 200 as soon as the request is written, the object above and
  `refunded_cents: int` beside its fields (flat, equal to `withdrawal.cents`, kept for the builds that read it);
  `withdrawal.state` says whether the money left. Asked again within a day: the same answer. A purchase whose payment the
  bank disputes is not closed: 200, `pending` until the bank decides. 409 `withdraw_closed`. 503
  only when nothing could be written (Stripe away and nothing known open).
- For all: 400 `invalid_request` (unknown reason), 401 `signed_out`, 429 `rate_limited`, 503 `upstream_unavailable`
  (stop, resume, stay: Stripe did not do it, or not all of it; ask again; a stop Stripe did whose answer was lost is
  confirmed and acknowledged at night).
- Site, no version, `application/x-www-form-urlencoded`: `POST /v1/leaving` with `email` and `website` (hidden, left empty) →
  303 to `/resilier#envoye`, `#adresse` (not an address) or `#plus-tard` (too many from this network, or three links to
  that address today from this network, ten from all; said for any address). The e-mail's link, one hour, opens
  `GET /v1/leaving/open?token=…`, a page of the api (it shows a withdrawal under way); its buttons post to
  `/v1/leaving/stop`, `/withdraw`, `/stay` → 303 to `/resilier#resilie`, `#renonce` (the money left),
  `#renonce-en-cours` (written, the money not left yet: we finish it), `#reste`, `#echec` (Stripe away, try again with
  the same link), `#plus-rien` (nothing left to do) or `#lien` (expired, or used). The site shows one message per
  fragment, all ten.
- `GET /v1/admin/stats` gains `leaving: { stop: { <reason>: int }, withdraw: { <reason>: int } }`, with `unsaid` when no
  reason was given; a reason nobody gave is absent. Reasons are counted by month: a period counts the whole months it
  touches.

## Hypotheses
- None beyond those of the plans above.

## Open questions

Server part of phase 7, 2026-12-15:

- `withdraw_until`, `refund_cents` and `can_take_offer` are in `GET /v1/billing`, which the app already reads, and not in
  `GET /v1/me`: `auth` would have had to depend on `billing`, which depends on it.
- `server/deploy/RUNNING.md`, « Payments »: the portal must lose its cancel button (a stop made there is neither
  acknowledged by e-mail nor counted), and nobody makes the coupon by hand. Not written: that folder was another agent's.

Seen while closing phase 5 on 2026-12-15, outside what was asked, left as they are:

- A run no longer sends the installer: after a release it goes to the VPS from the Mac (`apps/web/deploy/ship.sh`), and
  until then the VPS refuses the site's pages. A command `installer <version>` for the deploy job would bring it back
  into a run: one more thing the key can do, so Mathis decides.
- `caddy:2` and `postgres:17` are taken by tag. Pinning the three by digest needs an updater (Dependabot's
  `docker-compose`) and `deploy/vps/test.sh` loading images by digest: one change for all, not done.
- `server/deploy/test.sh` stops at its first check on this branch since phase 6: `compose.yaml` does not pass
  `SOUFFLE_SITE_URL`. Run with that one line added to a copy, it passes (81 checks, the new ones for Caddy among them).
- A changed `Caddyfile.admin` reaches the VPS with a deploy of the api, but the back office's Caddy reads it only when
  it starts again: nothing restarts it.
- `apps/web/deploy/test.sh` line 76: shellcheck SC1087, there before this change.

Seen while fixing the fourth review of phase 5 on 2026-12-15, outside what was asked, left as they are:

- `migrate.sh` does not take sqlx's advisory lock: on the VPS deploys take turns, and two runs at once apply nothing
  twice (the second row clashes and takes its transaction back). It refuses what sqlx accepts and we do not use:
  reversible migrations, `-- no-transaction`, names other than `<version>_<lowercase words>.sql`.
- `postgres:17` is taken by tag, as everywhere in this phase: its psql is trusted as Postgres itself is.
- A failed api image stays on the VPS until the next deploy that goes through (the cap each time); the older ones go then.
- `deploy.yml`: if what the VPS says ends without a newline, `::<token>::` lands inside a line and the runner's commands
  stay off for the rest of the step (fail-safe: only the group and the last line are lost).
- A deploy ends every session of the two roles, the nightly dump's too if it runs at that moment (it fails and tells the
  admins; the deploy makes its own dump just after).
- A build of the api can have Postgres killed by its memory cap whenever it wants (a statement of 200 MB is enough, refused
  or not): Postgres starts again by itself, nothing is lost but the requests of that second. A deploy stops the api
  first, so it keeps none out.
- A refused row is quoted by Postgres in its own log, 64 characters a column at most (`DETAIL: Failing row contains …`), as
  any constraint does: on the VPS, for root alone. No honest request meets a limit. `log_error_verbosity=terse` would end it.
- `install.sh`: a `swapon` the kernel refuses (a container, some VPS) ends the install there; it could say it and go on.
- Large objects count in the room `backup.sh` wants for a dump (the database's size), though no dump holds them: a build that
  fills the database with them makes every dump refused for want of room, until `rebuild.sh`.
- What the api's pages may leave in a browser besides a service worker: data stored under the api's address, and a
  page it told the browser to keep (`Cache-Control`). Neither runs by itself; nothing in front of the api rewrites
  what it says of its own answers. Written in RUNNING.md, « After a bad build of the api », step 11.
- The rules of the api are written for Traefik 3 (`HeaderRegexp`, `ipAllowList`): on a Coolify whose proxy is Traefik 2
  the api's address answers 404 to everything (COOLIFY.md, step 5). To look at on the VPS at the install.
- A large object a bad build of the api leaves in the database is in no dump, and stays there until `rebuild.sh`: it takes
  room on Souffle's disk, nothing reads it. Removing them at each deploy could itself be made to fail by their number.
- Souffle's disk is 10 GB whatever the VPS has: `install.sh` refuses when 13 are not free, the swap file and 1 GB of margin with it. Postgres's WAL (1 GB by
  default) and the volume of before after a `rebuild.sh` share it; a table that fills it while it writes its WAL
  stops Postgres until room is made (a dump removed, the volume of before removed).
- Without `deploy/vps/install.sh` (the README's own Caddy variant, a Mac) there is no such disk: `data-volume.sh` does
  nothing and Postgres's volume is Docker's own.
- The services are `souffle-api` and `souffle-admin` now: on this Mac, the containers of the stack started before
  (`souffle-api-1`) are orphans at the next `docker compose up` (`--remove-orphans` once, the volume is the same). The
  local volume was initialised with `souffle` as superuser: a new one is needed for the two roles to exist
  (`docker compose down -v` in `server/deploy`, local data lost; Mathis runs it).
- An SSH connection cut in the middle of `apply.sh` leaves what was done: the next deploy starts from there. The
  limits bound each command, not the connection.
- shellcheck, there before: SC2059 in `server/deploy/test.sh`, SC2015 in
  `test-coolify.sh`.

## Tried and failed

- **Telling what Stripe gave back before a payment is owed from what it gave back since, by a clock** (phase 7,
  2026-12-16, two attempts). First: every refund made since the request minus a minute counted as given back for it —
  showed: a part given back in the dashboard the minute before was counted twice, the person got that much less, told
  « en entier », no alert. Second: the list of the refunds read right after the payment and kept, and when that list
  could not be read, the refunds made since the request, without the minute — showed: Stripe counts in whole seconds,
  so a refund of the same second was still counted twice when the list got no answer; and a request written while
  Stripe was away owed what an older reading said while leaving out what was made since, so the alert ordered a
  transfer the person had already received. Redone without a clock: one answer for both (see « One answer of
  Stripe » in phase 7). — retry only if: never; two readings or two clocks cannot say what one answer says.

Phase 5, on one point: what a build job hands over is refused on the VPS when it is hostile. Three attempts on
2026-12-15; an independent review answered « ship: no » to the first two, and two reviews of the third (« ship: no »,
and « ship: yes, with majors ») found what the fourth entry closes.

- **Reading the names of `image.tar` before `docker load`, each file under its exact name** (073dabd, f038c8d): a Python
  check read `manifest.json`, `index.json` and `repositories`, then `docker load` read the tar as it came and its
  « Loaded image » lines were compared. — showed (first review, as its fixes in 4353f64 and 8704cd8 record): Docker
  normalises names, so a second manifest named `x/../manifest.json` passed the check and was the one Docker read; a
  compressed tar went past the size cap; setuid bits and loose modes landed in the back office; the build jobs also
  handed over the compose files and the scripts that run as root. — retry only if: never.
- **Reading those names « as Docker reads them », then putting back any tag that changed during the load** (4353f64,
  8704cd8): names normalised and refused twice, `docker image ls` compared before and after. — showed (second review):
  the image config was never read, so a `traefik.…` or `coolify.…` label of the image reached a container that already
  has `traefik.enable=true` on the `coolify` network (another address routed to it, with a certificate); a link
  `x -> .` then `x/manifest.json` passed the check while Docker's loader extracts through the link; any tag that
  changed during the load was taken for ours, on a VPS where Coolify builds and pulls at the same time, and one failed
  `docker image rm` stopped the loop; the back office's files were only ever added; the README said `.env` is never
  touched. Shown again on 2026-12-15 with the tests of the third attempt run against that `apply.sh`, on Docker
  29.1.3: an image with a Traefik label, with a volume, an api image with a Coolify label are deployed and run (exit
  0); for the link, Docker goes looking for the config the forged manifest names (`open …/c.json: no such file`); the
  tags another project moved meanwhile are put back and the deploy refused; a file left by a build is still served
  after the next deploy. Found on the way: a manifest with `"RepoTags"` and `"repotags"` also passes that check, Go
  matching JSON keys whatever their case. — retry only if: never. A check that mirrors Docker's reading is one parser
  difference away from wrong, and Docker has two loaders (classic and containerd).
- **Docker never reads the build's archive** (35ff540, 4ade6d5; reviewed, see the next entry): `deploy/vps/image.py` reads
  `image.tar` on its own terms, refuses what the image may not say (labels outside `org.opencontainers.image.`,
  volumes, ONBUILD; JSON keys twice or in two cases), and writes from scratch the archive `docker load` is given;
  after the load the same rule is applied to `docker image inspect`, and only the names the load itself reported are
  put back; the back office's entries are swapped inside its folder, which Caddy's container holds. Building the
  site's image in the deploy job was weighed and not done (`deploy/vps/README.md`, « What an image may say »). — showed:
  `deploy/vps/test.sh` passes with both image stores of Docker 29.1.3 (171 checks each), `test-image.sh` on forged
  archives (125 checks), and the same tests fail on the `apply.sh` of before as said above. Not covered, and said in the
  README: the files of an image are the build's, so a build that was tampered with still runs its code in the
  container; a browser that opened bad pages of the back office keeps what they left. — retry only if: a review finds
  a way through; then the fix belongs in what `image.py` accepts or in what reaches the VPS at all (serving the site
  as files, as the back office is), never in a new reading « as Docker ».
- **The names were held; the weight, the container and the public log were not** (adedc20, dcf46fa, 3640b06; third
  review, two reviewers whose findings came merged, the higher severity kept; they differed on one point, Caddy's
  capability). What each finding showed, and what was changed:
  - *Critical, the tar itself.* `receive` looked for « ustar » at byte 257, and GNU tar was given the file's name: a
    gzip whose file name carries the word passed, and tar opened it by itself (300 KB sent, 300 MB written, replayed
    here with 32 MiB). A name with a space first or last lost it before the check. Changed: the payload is read from
    stdin everywhere, where GNU tar stops on a compressed archive; the first header's checksum is checked; 4096
    entries, 200 characters a name, names read whole, no entry saying more bytes than the tar holds (a sparse file),
    and `admin.new` goes at exit when the extraction stops half-way.
  - *Critical, the containers.* The site's and the api's containers kept Docker's usual capabilities on the `coolify`
    network: `NET_RAW` answers for a neighbour's address. Changed: `cap_drop: [ALL]`, `no-new-privileges`, `pids_limit`,
    `mem_limit` on both and on the back office's Caddy. One review said Caddy then needs `NET_BIND_SERVICE` to start;
    measured: its file capability is permitted only in caddy 2.11.9 (`getcap`: `=p`), it starts and serves with none.
  - *Major, the layers.* They went to Docker byte for byte, and `docker load` opens a compressed one: 215 KB loaded
    200 MB. **The fix asked, refusing a layer that is not a plain tar, could not be applied as said**: a Docker that
    keeps its images in containerd saves every layer as a gzip (seen with 29.1.3 and 29.8.2), so every image built
    there would be refused, the second run of `test.sh` first. Changed: `image.py` opens a gzip layer itself, up to
    `SOUFFLE_DEPLOY_MAX_MIB` for all the layers together, then reads each as a plain tar to its end (no sparse file, no
    negative size, nothing after the last entry). Two things found on the way, both shown on Docker 29.1.3 with both
    stores before being closed. A tar check alone is one more reading « as Docker »: a file that is a tar for Python
    and a gzip or a zstd by its first bytes (a zstd skippable frame holds the tar header) passes it and is opened by
    Docker, 20 KB read as 200 MiB; so Docker is given each layer inside a gzip of ours, stored, which it opens once.
    And Go reads `GNU.sparse` records that Python's tarfile does not: 20 KB of layer written as 200 MB; so any such
    record is refused, read or not.
  - *Major, the public log.* The health check ran the image's own `curl` beside `/run/secrets` with its stderr open,
    and compose's output went to the run's log. Changed: both stay in `/var/lib/souffle-deploy/api.log` and `site.log`
    (mode 600); the log gets the command and its status.
  - *Major, taking back a deploy sent under the tag that runs* (by hand, on the commit that runs): `docker load` moved
    the tag, so « back to » started the failed image, and a failed dump started the new one while the log said it was
    not. Changed: `load_image` refuses another image under the tag that runs and puts the tag back; the workflow adds
    the minute to every tag sent by hand.
  - *Minor.* The back office's Caddy answers 403 to a service worker fetch. `install.sh` stops before installing
    anything when tar is not GNU's or `AuthorizedKeysFile` names another file. The README says what to change after a
    bad build of the api (keys, the database's password, sessions), and that a container of the `coolify` network can
    tell the api any visitor's address (`X-Forwarded-For`): written down, not closed, it needs the api to trust that
    header from Traefik alone.
  — showed: `deploy/vps/test.sh` passes with both image stores of Docker 29.1.3 (211 checks, then 211),
  `test-image.sh` on forged archives (166 checks, Python 3.11 and 3.12); run on the code of before (c5e6c19), 35 of
  the checks fail in `test.sh` (classic store) and 49 in `test-image.sh`, at least one per finding fixed in code. Not
  covered, and said in the README: a layer's tar is still read twice, by Python then by Docker, so a sparse file only
  Docker would see gets through (the known ways are refused); the site's answers are its build's (its Caddyfile is in
  the image); a container on `coolify` talks to every neighbour. Seen and left as it is: with the containerd store,
  `docker load` ends with status 0 after « Error unpacking image », the tag naming an image that cannot start (the
  deploy then fails at `compose up` and is taken back); with the classic store, a layer already on the VPS is taken by
  the id the config says, without reading the one sent. Also run with the real images: `apps/web/deploy/test.sh` (43
  checks) and `server/deploy/test-coolify.sh` (15), which start the site and the api without any capability. — retry
  only if: a review finds a way through; then the answer is no longer a check: no image from a build for the site
  (its pages as files, as the back office), and for the api, layers written from scratch as the archive is, which
  changes the image's ids (Mathis decides).

Since then (2026-12-15, « Decisions »): the site is files, so no image of a build is left but the api's, and the api
takes a visitor's address from Traefik alone. Of what the fourth entry lists as not covered: the site's answers are
git's now (its Caddyfile), a layer read twice is the api's only, and a container of `coolify` still talks to every
neighbour.

- **What survives a clean deploy, and what keeps one from happening** (474fdc0, 6cec739, c04d15e, 98a6959, 2cda678,
  cab8669, 4b6dfe3; fourth review, two reviewers, merged). What each finding showed, and what was changed:
  - *Critical, the api as Postgres's superuser.* Replayed on a throwaway postgres:17: as the superuser,
    `COPY (SELECT 1) TO PROGRAM 'id > /tmp/ran'` ends with status 0 and writes `uid=999(postgres)`; as the new role, it
    is refused (`permission denied`, status 1). Changed: the role `souffle`, `NOSUPERUSER NOCREATEDB NOCREATEROLE
    NOREPLICATION NOBYPASSRLS`, owner of its database alone (`postgres-init.sh`, every compose variant); the superuser's
    password given to Postgres's container alone; Postgres as its own user, no capability, bounded, on an internal
    network; `rebuild.sh` and RUNNING.md « After a bad build of the api », played with a planted trigger.
  - *Major, no time limit.* Changed: `timeout` around every command that waits for a build's container, compose's own
    health check, `pg_dump --lock-wait-timeout`; a dump that does not end stops the api and ends its role's sessions
    as the superuser from `postgres`, then dumps once more. Found on the way, replayed on a throwaway postgres:17: a
    session whose statement runs (`LOCK TABLE …; SELECT pg_sleep(600)`) keeps its lock 15 s after its client's
    container was killed, so stopping the api was not enough; and the role may close its own database to itself
    (`ALTER DATABASE souffle CONNECTION LIMIT 0`, `REVOKE CONNECT … FROM PUBLIC, souffle`, refused dump) or leave a
    setting on every session of it (`ALTER ROLE souffle SET statement_timeout = 1`): put back before each dump.
  - *Major, entries.* 32 768 entries at most over all the layers (the api's image holds 4 057), 4 KiB each against the
    cap; the api read-only; the api's older images removed, the one that runs and the one before kept.
  - *Major, the site's service worker*; *minors*: `##[` (names checked before printed, `shown()`, `::stop-commands::`),
    `rootfs.diff_ids`, names of ours on `coolify`, `//` and `/./`.
  — showed: `deploy/vps/test.sh` passes with both image stores of Docker 29.1.3 (310 checks each), `test-image.sh`
  (232), `server/deploy/test.sh` with the real api, all migrations to 20261216090000, as its role and read-only (136),
  `test-coolify.sh` (32), `apps/web/deploy/test.sh` (53); shellcheck adds nothing new, actionlint and zizmor find
  nothing. Run on the code of before (`deploy/vps` at 913b319, `backup.sh` at 2cda678^, the workflow at 913b319; the
  service renamed in `apply.sh` alone in the second run so that the rest is compared): 50 checks fail in the first
  run, 23 in the second (`//`, `/./`, a name with `##[` printed, the workflow's `::stop-commands::`, 33 000
  folders loaded, older images kept, the image's curl and a start that never end, cut by the harness at 480 s, a held
  table that blocks the deploy for good, the session still holding it), and `test-image.sh` at its `shown()` check. Not
  replayed end to end on the code of before: the database its role closed to itself (the second run lost its folder
  to another session sharing the scratchpad, the third stopped when Docker stopped answering on this Mac); replayed on a throwaway postgres:17 instead, where the dump is refused after the role's
  `REVOKE CONNECT` (status 1) and goes through once the superuser puts it back; the site's check fails on
  c04d15e^ (200 for a service worker); `test-coolify.sh` on the compose files of 2cda678^ (its
  service names put back in the test alone): a neighbour finds ours under « api » and « admin », 3 checks fail.
  `server/deploy/test.sh` up to its checks of the api's container, on the same compose files: `ReadonlyRootfs` false,
  and the health check is the image's own. Shown failing before by a replay only, not by the test: the superuser
  (throwaway postgres:17). The roles separated on 2026-12-16 (« Decisions »): `server/deploy/test.sh` on the code of
  before (the api's role owning the database, the server migrating at start), up to its checks of what the api's role
  may do: 9 checks fail (it takes its own right to read a table back, forces row security, adds a trigger, makes a table
  and a function, writes the migrations' own table, closes the database); after, 150 checks pass with the real api and
  every migration to 20261216120000, `test-coolify.sh` 33, `deploy/vps/test.sh` 314 with each image store, `cargo test`
  377. The migrations by psql (Mathis, 2026-12-16, « Decisions »): on a throwaway postgres:17, `migrate.sh` and the real
  binary record the same 18 rows (version, description, success, checksum) and the same schema, the binary finds
  nothing to apply on the database `migrate.sh` made, `sqlx migrate info` (sqlx-cli 0.9.1) shows all 18 installed, a
  file changed after it was applied and a migration recorded as failed are refused, a file that fails leaves neither
  its table nor its row. On the code of before (d702db4), the fake api's own `migrate`, made to print the secrets it can
  read and fail, runs at the first start, prints the owner's password and keeps the api from starting (8 checks
  fail); after, it never runs. `server/deploy/test.sh` 157 (the same comparisons with the real image),
  `test-coolify.sh` 33, `deploy/vps/test.sh` 320 with each image store, `test-image.sh` 232, `apps/web/deploy/test.sh`
  53, `cargo test` 377. — retry only if: a review finds a way through.

Phase 7, on one point: a withdrawal gives the money back exactly, ends what it covers, and tells the person and us what
became of it. Two attempts on 2026-12-15; two rounds of two independent reviews (Opus and Fable) answered « ship: no »
to both, the second round finding new defects in the model the first fix pass built.

- **The server of phase 7** (f6d0c91..72bb92a): a withdrawal asked Stripe for the refunds, then cancelled, then wrote it
  done. — showed (first round): a refund `pending` (our balance short) was taken as paid and acknowledged « parti »; a
  request Stripe could not finish was forgotten after three nights; a stop whose answer was lost was never acknowledged;
  the amounts said were not those given back. — retry only if: never.
- **A refunds table and the night** (68ae3f4..ed53bc2): each refund kept with its status, the request finished by the
  next request, Stripe's events or the night, money first and the cancel after. — showed (second round): a request
  blocked on a refund absorbed every later purchase withdrawn (one row, one `asked_at`, one `owed_by`), so a new purchase
  waited on an old failure; a refund pending for weeks alerted nobody before the legal deadline; a withdrawn
  subscription kept its access and could renew while its refund waited (« money first »); an open dispute closed the
  payment as taken back; a resume whose answer was lost left the earlier stop standing, which then swallowed the next
  stop's acknowledgement. — retry only if: a design where access, money and acknowledgements are separate and each
  request stands alone.
- **Access, money and acknowledgements apart, each request alone** (c4d0d25, 8aef1f8, 567718a, 977d1ac; « Redone » in
  phase 7):
  the design asked above. — showed: 23 tests, new or changed for each finding, fail on the code of before (ed53bc2's flow,
  the new migration set aside, so that they fail on behaviour: a withdrawn subscription still `subscriber` while Stripe is
  away or a refund is refused, one refused payment holding the other, an open dispute closing the request, a partial
  refund by hand taken as all of it, a refund that came back taken as given from the charge, the night silent about a
  refund waiting four days, a new purchase joining a blocked request, « reçue » marked sent unsent, « parti » waiting for
  the night after Stripe's event, the next stop's acknowledgement swallowed); four also need the new schema. A review
  of that state (Fable, as advisor) found four more, each shown by a test failing before its fix: a « parti » leaving
  while its money came back marked the request sent, so the next « parti » never left; a payment for nothing not written
  owed when its reading failed, its subscription stopped anyway; a bill that could not be read holding a cancel; an
  inquiry of the bank holding a refund. All pass after, with the whole suite (377), five runs in a row. Then the two
  final reviews (see « Final reviews » in phase 7): 15 tests, the seven replays of the second among them, fail on the
  code of before (17f10fd, a copy with the new tests laid over it: exit 101, 377 pass) and pass after, with the whole
  suite (393), three runs in a row. Then the closing reviews (see « Closing reviews »): 22 tests fail on the code of
  before (14d564f, a copy with the tests laid over it: exit 101; 16 on behaviour, 6 for want of the new `retry`) and pass
  after, with the whole suite (405), three runs in a row. Then the last checks (see « Last checks »): 5 tests, the
  reviewers' replays of the two regressions among them, fail on the code of before (79e6d97, a copy with the tests laid
  over it: exit 101, 407 pass) and pass after, with the whole suite (412), three runs in a row. Then « one answer of
  Stripe » (see phase 7): 7 tests fail on the code of before (40dc733, a copy with the tests laid over it: exit 101; 6 on
  behaviour, 1 for want of the new column), the reviewer's three replays with them, and pass after; nine mutations of
  the new lines each make a test fail; the whole suite (419), three runs in a row. — retry only if: a
  review finds a way through.

- **What a bad api does while it is replaced, and what it leaves in browsers and on the disk** (the commits of
  2026-12-16 after f11b6ba; final review, two reviewers, both « ship: no »). What each finding showed, and what was
  changed:
  - *Critical, the roles.* `postgres-init.sh open` ran before the first dump only, while the api that runs could undo
    it at once: an api that goes on changing its password or a setting of its role made the clean api fail, and the
    deploy taken back brought the bad one back, for ever. Replayed on a throwaway postgres:17: a session that sets
    `default_transaction_read_only` on its role after the reset finds it set again. Changed: `stop_api` ends every
    session of the database at once (15 s to be gone, instead of 5 s a session under one cut of 30), then runs
    `open`; it is called before the migrations and the new api, before the image before when a deploy is taken back,
    and before a second dump. The dump is made as `souffle_owner`.
  - *Critical, the logs.* `kept` wrote all a build's container printed to `/var/lib/souffle-deploy`, on the shared
    disk (18 GB in 40 s, replayed by the reviewer). Changed: the first mebibyte of each command, the command ended
    there (status 141, a command that failed), `/health`'s answer not kept, the logs of a target emptied when its
    next deploy begins, before anything is received.
  - *Critical, the api's address had no refusal of a service worker.* Changed outside the build: a Traefik router of
    git, ahead of every other, brings a request that says `Service-Worker` to the back office's Caddy on both
    addresses (403); `server/deploy/Caddyfile` says it where our Caddy is the entry.
  - *Major, `/_astro`.* Changed: `no-cache` on every answer of the site and of the back office, asked again with its
    ETag (304 when unchanged).
  - *Minors.* `migrate.sh` passed the file as an argument (128 KiB at most): psql reads it (`\set` from `cat`,
    `\gexec`), still sent whole in one transaction with its row; a version beyond a BIGINT is refused. `rebuild.sh`
    tried the file's password on the old database, which proved nothing once a bad build had changed its role's
    password: `postgres-init.sh` keeps the fingerprint of every password the role was given, and the new one must be
    none of them.
  - *The disk (Mathis, 2026-12-16).* A filesystem of 10 GB for Postgres's data and the dumps, `temp_file_limit=1GB`,
    the room checked before each dump.
  — showed: on the code of before (f11b6ba for the scripts, the new tests not stopping at a failure): `deploy/vps/test.sh`, 16 checks fail (after a deploy under an api that keeps changing its role, the role cannot sign in with the password of `database.url` and keeps a setting; 67 MiB of a container's words are kept and its deploy goes through, the endless print bounded to 64 MiB there for the Mac's disk; a table of 2 GB is written whole, 2 000 408 KiB outside any disk of Souffle's; no disk at install); `server/deploy/test.sh`, 16 (a service worker reaches the api, 200; a migration of 200 KB is not applied; a version beyond a BIGINT is taken; `temp_file_limit` is -1; a dump without room is made; `rebuild.sh` runs with the password the bad build read); `test-coolify.sh`, 4 (a service worker gets 200 on the api's address and 401 on `/v1/admin`; `/_astro` is immutable); `apps/web/deploy/test.sh`, 1 then 1 (`/_astro` immutable; no `media-src`). Found by the tests on the way: `pg_stat_activity` is read once a statement, so the wait for the sessions to end saw the first ones for ever (`pg_stat_clear_snapshot`), which would have failed every deploy of a real api; `docker compose exec` ends with 255, not 141, when nobody reads it, so the overflow is told by what is left to read. The check that a setting the api's role left on itself does not stop a dump passes before too: `pg_dump` sets its own. After: `deploy/vps/test.sh` 351 checks with the classic store, 351 with containerd, `server/deploy/test.sh` 171 (the real api, every migration to 20261216120000), `test-coolify.sh` 40, `apps/web/deploy/test.sh` 57, `test-image.sh` 232; growing the disk played on a throwaway (200 MB to 400 MB mounted, files intact, `e2fsck` clean). — retry only if: a review finds a way through.

## Out of scope
- Deploying by hand, buying a domain, paying for an account, merging (phase 5 only prepares the deploys; Mathis installs and
  approves them).

## Rollback
Revert the merge. Live correction and the Notetaker are off by default, the server is not called without an account.
