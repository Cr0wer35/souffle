# Review: phase 5, deployment files (2026-12-13)

Diff reviewed: `b36d521..d7d81c3` (the branch gained two doc-only commits during the review; both are included).
Method: runbook steps 4, 6, 7, 8, 10 replayed on a throwaway Debian 13 with systemd, Docker 29.10 and Compose 5.8, fake
keys, `SOUFFLE_DOMAIN=localhost`, rclone 1.60 (Debian's package) on a local folder. All removed afterwards.

VERDICT: ship: no
MAX SEVERITY: critical
CONFIDENCE: 0.9

## Findings

1. **[critical] `server/deploy/backup.sh:34` and `:41`: retention looks at age only, so the first backup of a rebuilt
   (empty) server deletes the last real dumps, here and off the VPS.**
   - Scenario: the VPS is lost and the newest off-VPS dump is 14 days old or more (late rebuild, or copies that had been
     failing unnoticed: « Nobody is alerted »). rclone is only explained in step 10, whose block ends with `./backup.sh`.
     It dumps the empty database, then `rclone delete --min-age 14d` removes every real dump. Every account is lost.
   - Same cause, milder: after 14 nights of failures, the first good night leaves a single dump.
   - Checked: replayed. Remote before: one 3.9 MB dump, 15 days old. After `./backup.sh`: one 10 KB dump of an empty
     database, exit 0, « copied off the VPS ».
   - Direction: always keep the N newest dumps whatever their age, on both sides.

2. **[major] `server/deploy/README.md:277`: « On a new VPS » cannot be followed, and leaves the new server without
   backups.**
   - Scenario: « steps 1 and 4 to 8 », then `rclone copy souffle-backups:…`. rclone is neither installed nor configured
     by those steps (step 10 does it, and leads to finding 1). Step 10 is not in the list, so a person who manages the
     restore has no cron and no off-VPS copy, and nothing says so.
   - Line 274 has the same gap: « copy and remove `souffle_postgres-data` » is the only step that destroys the live
     data, and it gives no command.
   - Checked: read steps 4 to 8; `rclone` appears only at lines 198 to 201.

3. **[major] `server/deploy/Caddyfile:2`, `README.md:337`: sign-in tokens do reach Caddy's log.** Without a `log`
   directive Caddy still logs, with the full URI, the requests it fails itself because the api is unreachable.
   - Scenario: someone clicks their sign-in link while the api is away (each update, each restore, a crash). Caddy
     answers 502 and writes `"uri":"/auth/open?token=…"`. The api never saw that token, so it stays valid until it
     expires. This breaks the server rule « never a query string (`/auth/open?token=…`) ».
   - Checked: this Caddyfile, api stopped, `GET /auth/open?token=SECRETX`: the token is in `docker compose logs caddy`.
     The `Authorization` header is redacted.

4. **[major] `server/deploy/backup.sh:41`: the remote cleanup is recursive, the local one is not** (`-maxdepth 1`).
   - Scenario: a dump set aside in `souffle-backups:archive/`, or a remote that points at the top of a shared bucket:
     every `souffle-*.dump` in any subfolder is deleted once 14 days old.
   - Checked: `sub/souffle-x.dump`, aged, is deleted by the same command. `test.sh` only puts files at the top level.

5. **[major] `server/deploy/README.md:213` (Update): a change to the `Caddyfile` is never applied.** It is mounted as a
   single file: `git pull` replaces it, the container keeps the old one, and Compose sees nothing to recreate.
   - Scenario: an update ships the fix of finding 3 or a new timeout; `up -d --build --wait` says healthy, and Caddy
     keeps running the old configuration.
   - Checked: 155s changed to 200s through a new file, then `docker compose up -d --wait`: the file in the container and
     the running configuration both still say 155.

6. **[major] `server/deploy/restore.sh:26-31`: if the api does not come back after the swap, the script fails without
   saying the database was replaced, nor the name of the previous one.**
   - Scenario: the dump restores, the databases are renamed, the api is unhealthy (bad key file, missing image). Output
     ends with « container souffle-api-1 is unhealthy », exit 1. The runbook says a dump that does not restore changes
     nothing, so the person believes the old data is live.
   - Checked: replayed with an unreadable `brevo.key`: exit 1, `souffle` is the restored copy, `souffle_before_…`
     exists, its name is never printed. No data is lost.

7. **[minor] `README.md:104-116` and `:122-126`: pasting the key blocks depends on bracketed paste.** Default bash on
   Debian 13 is fine. Where it is off (`TERM=dumb`, some terminals), `read` takes the next pasted line as the Brevo key,
   the keys shift by one, and the last one typed is run as a command, so it lands in the shell history. The step's check
   (« none empty ») does not see it. Checked: replayed both ways. Direction: the `for` loop in a block of its own.
8. **[minor] `README.md:88-93`**: one block shows the deploy key and clones at once; pasted whole, the clone runs before
   the key is on GitHub and fails. Checked: by reading.
9. **[minor] `README.md:147`**: `config --quiet` also prints nothing when the `<…>` placeholders are left in. Checked: exit
   0 with all three left; the api then restarts in a loop on `SOUFFLE_EUR_PER_USD`.
10. **[minor] `README.md:148`** (« Back: run the block again »): once step 10 is done, this drops
    `SOUFFLE_BACKUP_REMOTE` and any optional setting; the off-VPS copy stops with only a warning in the journal.
11. **[minor] `README.md:244`**: « a failed night removes nothing […] a failed copy does the same » is false for a failed
    copy: local retention has already run. Checked: with an unknown remote, exit 1 and the 15-day-old local dump is gone.
12. **[minor] `README.md:69`**: the swap is not in `/etc/fstab`; after a reboot, a later update compiles without it.
13. **[minor] `restore-check.sh:10-11`**: the trap is set after `docker run` with a fixed name; a killed run blocks the
    next ones until the container is removed by hand. Checked: exit 125, name conflict.
14. **[minor] `restore.sh:24`**: needs a database named `souffle` to exist; if it was dropped, the restore stops with
    « database "souffle" does not exist ». Checked: replayed. `createdb` first is enough, the runbook does not say it.
15. **[minor] `Caddyfile:3`, `server/AGENTS.md`**: Caddy does not append to a forged `X-Forwarded-For`, it replaces it.
    Checked: `6.6.6.6` sent, only the real address reaches the api. Reading the last entry is right either way.

## Checked, and right

- Secrets: no value in `docker inspect`, `docker compose config` or `.env`; the api and Postgres read their files with
  the owners of step 6. `install … /dev/stdin` works on Debian 12 and 13, Ubuntu 24.04 and 26.04. `backup.sh` never
  prints the output of `config --environment`. `deploy/` is left out of the image.
- Exposure: only Caddy publishes ports (80, 443). A forged `X-Forwarded-For` from another machine is replaced by Caddy
  with the real IPv4; `client_ip.rs` reads the last entry.
- Cron: run by the real cron daemon through `systemd-cat`: `PATH` and the rclone configuration of root are found, the
  output is in `journalctl -t souffle-backup`.
- Full disk during a dump: exit 1, nothing half-written, old dumps kept. (`pg_restore --list` alone accepts a dump cut
  in half; here the write error stops the script first.)
- Rollback: `db::migrate` sets `set_ignore_missing(true)`, and `db/tests.rs` covers it both ways. A missing tag with
  `--no-build` fails and leaves the running api alone.
- The runbook's « go back to the previous database » is atomic: a wrong name changes nothing, exit 1.
- `test.sh` run on the VPS would not reach the real remote: an empty variable wins over `.env`.

## Coverage claims

| Claim | Path | Holds? |
|---|---|---|
| « sign-in links carry their token », so not logged | Caddy access log | yes |
| same | Caddy error log when the api is unreachable | **no** (3) |
| « failing nights never empty the folder » | a failing night | yes |
| same | the first good night after 14 days | **no**: one dump left (1) |
| « checks that the dump is readable » (`README.md:242`) | `pg_restore --list` on a dump cut in half | **no**: accepted; only the exit code of `pg_dump` protects |
| « a dump that does not restore changes nothing » | `pg_restore` or rename fails | yes |
| same | api unhealthy after the swap | changed, and not said (6) |

## Unverified

- Real certificate, DNS, Brevo, OVH firewall, a real off-VPS storage and a `crypt` remote: no outside call made.
- The IPv6 claim (all visitors under one address): not reproduced; the plan says so too.
- `docker compose up --build` on the VPS itself and its memory needs: the image was built on the Mac and loaded.
- `server/deploy/test.sh` was not run; its scenarios were replayed separately. It never loads `compose.vps.yaml`.
- Duplicates: `socle-quality` has no `quality` section for this repo and checked nothing; none seen by reading.
- `weakened_tests` and the `sensitive` globs were not given; no file of the diff is in the paths `server/AGENTS.md` lists.

## Already seen

None: no earlier trap of the reviewer's memory covers deployment. Finding 1 was added to it.

## Fixes of 2026-12-13

`server/deploy/test.sh` now runs on a copy of the VPS configuration (`compose.vps.yaml` included). The checks named
below were written first and seen failing, except where noted. Full run after the fixes: 39 checks passed.

1. Fixed. A dump is removed only if it is older than 14 days **and** not among the 14 newest, on both sides. 14 and not
   7: an empty rebuilt server then has two weeks of nights before it pushes the last real dump out. Checks: « a rebuilt
   server, its last real dumps 15 days old » (both stay), « the first good night after 14 failed ones » (14 stay).
   Limit: an empty server left running still pushes them out after 14 backups; the runbook says to restore first.
2. Fixed. « On a new VPS » goes from step 4 to the old keys' deletion: restore before the DNS and before any backup, and
   `SOUFFLE_BACKUP_REMOTE` set last, with step 10. Setting the volume aside has its commands; the volume is removed only
   if its copy succeeded. Replayed by hand from an empty project: 5 accounts restored both ways, `/health` ok, the copy
   set aside starts and holds its 5 accounts. Not replayed: `rclone config`, a real storage, the DNS.
3. Fixed. Caddy's log keeps the path of the requests it fails, without query or headers (`Referer` repeats the link).
   Check: api stopped, `GET /auth/open?token=SECRETX` with that `Referer`: the 502 is logged, `SECRETX` is not. Also
   replayed with an api that cuts the connection mid-request (same result), and with a certificate issuer that does not
   answer: « could not get certificate from issuer » and its cause are logged in full.
4. Fixed. The remote cleanup lists the top level only and deletes by exact name. Check: « an old dump in a subfolder there
   stays ». Same commands checked with rclone 1.60.1, Debian's version.
5. Fixed in the runbook: « Update » ends with `docker compose up -d --force-recreate --no-deps --wait caddy`. Nothing
   automatic: Compose does not recreate the container for a file declared under `configs:` either (tried). Check: « an
   updated Caddyfile is applied by the update », which runs that command; its failure before the fix was not seen in
   `test.sh` (the run stopped earlier), only in the review's replay.
6. Fixed. The account count and the previous database's name are printed right after the swap, before the api starts; if
   it does not, the script says the database WAS replaced and exits 1. Checks: « but says the database was replaced »,
   « and names the previous one ».
7. Fixed. The loop that reads the keys is a block of its own, and the step's check shows the first characters of each
   key. By reading only.
8. Fixed. The deploy key and the clone are two blocks, with the GitHub step between them. By reading only.
9. Fixed. The step's check also looks for a `<` left in `.env`. By reading only.
10. Fixed. « Back » corrects the line, and says what running the block again would lose. By reading only.
11. Fixed in the script: the copy comes before any removal, so the runbook's sentence is now true. Check: « keeps the new
    dump and removes none ».
12. Fixed. The swap is added to `/etc/fstab`. By reading only.
13. Fixed. `restore-check.sh` removes a leftover container first, and sets its trap before starting one. Check: « a
    container left by a killed check does not block the next one ».
14. Fixed. `restore.sh` creates an empty `souffle` when there is none. Check: « restore succeeds when the live database is
    gone ».
15. Fixed in `Caddyfile` and `server/AGENTS.md`. Left: the comment of `server/src/http/client_ip.rs` still says
    « appended »; the Rust code was out of this pass.

Also, from « Coverage claims »: `backup.sh` reads the whole dump back (`pg_restore -f /dev/null`) instead of listing it.
Replayed on a dump of 50 000 accounts cut in half: `--list` accepts it, the full read refuses it.

## Review of the fixes (2026-12-13)

Diff reviewed: `d7d81c3..246ac13`, read and run from `feature/souffle-complet`. Findings 1 and 3 to 6 replayed on a
compose project of my own (`compose.vps.yaml`, fake keys, rclone on a local folder), not through `test.sh`, which was not
run. Everything was removed afterwards. All 15 findings are fixed. The new text of the runbook brings two defects.

1. **[major] `README.md`, « If Postgres itself no longer starts »: pasting the block twice destroys the volume it set
   aside, and a failed restore puts an empty server online.**
   - Scenario: the block is pasted, `restore.sh` fails (wrong file name, bad dump). The last line runs all the same:
     `docker compose up -d --wait` starts Caddy and the api on a new, empty database, with the DNS already pointing
     there. The person corrects the name and pastes the block again: `cp -a` now copies the new empty cluster over the
     copy set aside, then removes the volume. What the lost database held since the last dump cannot be recovered any
     more, and people who signed in meanwhile lose their new account at the second restore.
   - Checked: replayed with a truncated dump, then a good one. After the first paste: `/health` ok, 0 accounts served.
     After the second: the copy has another `system identifier`, 0 accounts instead of 5000, and a table created only in
     the old cluster is gone. The dumps themselves are never touched.
   - Direction: a dated name for the volume set aside (or stop if it exists), and
     `./restore.sh … && docker compose up -d --wait`, in a block apart from the copy.
2. **[minor] `README.md`, « Rollback »: after `git checkout <previous hash> -- Caddyfile`, the next « Update » fails.**
   - Scenario: the fix changes the `Caddyfile`, so `git pull --ff-only` aborts (local change). The block goes on: the tag
     is set to the current commit, the broken release, which is deployed again in place of the rolled back one.
   - Checked: replayed in a scratch repository: « Aborting », and the commit to be tagged is the broken one.
   - Direction: `git checkout HEAD -- Caddyfile` before the pull, and `&&` between the pull and the rest.

### The points asked

| Question | Answer | How |
|---|---|---|
| Which dumps `backup.sh` removes | Only past the 14 newest **and** older than the limit; 20 nights: 6 removed, 14 old ones alone: 0 | the function run on Debian 13 and Ubuntu 26.04 (uutils); BSD through the replay on the Mac |
| Odd names | A space, `;`, `../`, `.partial`, `souffle-old.dump`: never selected | same |
| Bad `KEEP_DAYS` | `abc`: the script fails after the copy, nothing removed; `0` or negative: the 14 newest still stay | same |
| Order, failures in the pipelines | Copy before any removal; `pipefail` and `set -e` stop on a failed `lsf` or `delete`; a partial listing can only keep more | reading |
| Rebuilt server, one real dump 15 days old | Stays on the remote, as does the one in `archive/` | replayed |
| Dump cut in half | Refused by the full read | replayed |
| What `restore.sh` can destroy | Only `souffle_restoring`, its own leftover. Databases are renamed in one transaction, never dropped | reading |
| `restore.sh` run twice | Each run keeps its own `souffle_before_…`; the first real one stays | replayed |
| Live database missing | An empty one is created, then set aside by the swap | reading; covered by `test.sh` |
| A session open on the live database | Swap refused, « the live database is unchanged » (true), api restarted | replayed |
| Api down after the restore | Says the database WAS replaced, names the previous one, exit 1 | replayed |
| Token in Caddy's log | Absent for an api away, cut before or in the middle of an answer, `Referer` included | replayed |
| Certificate problem | Still readable: issuer, URL and cause are in the log | replayed without network |
| Updated `Caddyfile` | Applied by the second `up` | replayed |
| « On a new VPS », followed in order | No order of the written steps loses a real dump: no remote before step 5, restore before the DNS | reading, and the rebuilt-server replay |

Findings 7 to 15: read, fixed as described. The comment left in `client_ip.rs` was corrected since, in `be6ccd0`.

Known limit, accepted and written in the runbook: an empty server left running pushes the real dumps out after 14
backups.

### Unverified

- A real storage, a `crypt` remote, `rclone config`, the DNS, a real certificate: no outside call made.
- The api image was yesterday's, with a healthcheck added, not a fresh build; no Rust code is in this diff.

VERDICT: the 15 findings are fixed; 0 critical, 1 major, 1 minor, both in the runbook.
Ship allowed: yes. Fix the major before the first install: merging runs none of this, following the runbook does.

Answer (2026-12-13): both fixed in the runbook. The volume set aside has a dated name and the restore is a block of its
own, which opens the server only if it worked; « Update » stops at the first failure and drops a `Caddyfile` put back by
hand before the pull. Checked: the first block pasted twice on throwaway volumes keeps both copies.
