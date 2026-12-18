# Running Souffle's API

After the [first install](README.md), which also says where everything is and what `<domain>` means. As root (`sudo -i`),
from `/opt/souffle/apps/api/deploy`, unless a step says otherwise.

## Update

```sh
cd /opt/souffle/apps/api/deploy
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
docker compose up -d --no-build --wait souffle-api
```

`--no-build` matters: without it a missing tag would be rebuilt from the current code. If the `Caddyfile` is what
broke: `git checkout <previous hash> -- Caddyfile`, then the second `up` of « Update ». Then fix on a branch and deploy
the fix. Never roll back to an image from before the `settings` of `POST /v1/transcription/token`
(`src/relay/scribe_session.rs`): the apps built since cannot transcribe without them. A dump restore is never a rollback: it loses everything since the night before.

## Support

`support.sh` acts on one account, as root on the VPS. No HTTP route can do any of this, with one exception: an invitation made in
the back office gives three months of free access to the friend who uses it (`src/auth/invitation.rs`). Every change asks for a
reason and leaves a row in `admin_actions`, with who did it.

```sh
./support.sh find camille                                   # accounts whose address holds this, and what was done
./support.sh extend <address> 7 "problème de micro"         # 7 more days of trial
./support.sh free <address> 60 "testeuse"                   # wide limits for 60 days; 0 ends them now
./support.sh block <address> "partage de compte"            # account_blocked at the next call
./support.sh unblock <address> "erreur de notre part"
./support.sh block <id>                                     # a deleted account, by the id that costs shows
./support.sh costs 2026-12-14                               # the 20 most expensive accounts of a day
./support.sh refunds                                        # money owed back and not settled, request by request
./support.sh settle <request id|pi_…> "virement du 18/12"   # to pay back outside Stripe: run it first, then the transfer
./support.sh retry <request id|pi_…>                        # Stripe can give it back again: ask it once more
```

Blocking somebody who pays does not stop their subscription: cancel it in Stripe's dashboard, and give the money back there.

A reason is read by whoever looks the account up, and by the person if they ask for their data: no judgement, no secret.

`costs` shows `dollars`, which believes the seconds the app reported, and `counted`, which does not (« What it can cost » in
README.md). An honest dictation counts about ten times its dollars, being shorter than the two minutes every one counts
for; `counted` near the day's worst case with `dollars` at zero is an app that lies.

## What a deleted account leaves

`DELETE /v1/me` (« Supprimer mon compte » in the app) removes the address, the sessions, the pending links and the support
actions at once, after cancelling its subscription at Stripe. Four things stay, and the privacy notice says so ([text](../../web/src/content/legal/confidentialite.md)):

| What stays | Why | Until |
|---|---|---|
| `trial_history`: a fingerprint of the address (HMAC-SHA-256 with `trial-history.key`, which is not in the database), the end of the trial, the date of a block if there was one, and the account's random id | Otherwise deleting an account and signing in again would give a new trial, or lift a block | No end yet: to be decided with the privacy notice |
| The random id on the calls of the last seven days | Otherwise the week of the free part would start again | The nightly purge, eight days at most |
| `customers`: Stripe's id for who went to the payment page, the account's random id, and the date of a lifetime payment | What was bought for life is found again; Stripe keeps the invoices and receipts, as the law asks | No end yet: to be decided with the privacy notice |
| The address in the dumps made before | A dump is never edited | The dumps' own end: `SOUFFLE_BACKUP_KEEP_DAYS`, 14 days |

The calls themselves stay without any id, for the totals. After a restore, the accounts deleted since the dump are back:
delete them again.

## Payments

In Stripe's **test environment** only: the server refuses to start with a live key. Stripe says what is paid; the table
`customers` is a copy, written over at each event and, for everybody, every night and at each start.

Once, in this order:

1. **On the Mac**, from `apps/api/deploy`: the key of the test environment (Developers › API keys) in a file, then the product, the prices and the webhook:

   ```sh
   (umask 077; mkdir -p ~/.config/souffle; pbpaste > ~/.config/souffle/stripe.key)   # the key just copied from Stripe
   STRIPE_API_KEY_FILE=~/.config/souffle/stripe.key ./stripe-setup.sh https://api.<domain> ~/.config/souffle/stripe-webhook.secret
   ```

2. The settings below, in Stripe's dashboard.
3. Both files on the VPS, through the connection itself, so that no copy stays in a home folder:

   ```sh
   # on the Mac, once for each file
   for name in stripe.key stripe-webhook.secret; do
     ssh <vps> "sudo install -m 400 -o 10001 -g 10001 /dev/stdin /etc/souffle/secrets/$name" < ~/.config/souffle/$name
   done
   ```

4. `SOUFFLE_ADMIN_EMAILS` filled in `.env`: with a Stripe key and nobody to alert, the server does not start
   (`docker compose logs souffle-api` says so). Then `compose.payments.yaml` in `COMPOSE_FILE`, right after
   `compose.vps.yaml`, then `docker compose up -d --no-build --wait`.

- **Check**: `curl -si -d '{}' https://api.<domain>/stripe/webhook | head -1` answers `400` (an event nobody signed), not `503`;
  the app shows the offers.
- **Back**: without the key, the server hears nothing from Stripe any more, but **Stripe goes on taking money**. So first, in
  Stripe's dashboard, pause the collection of each running subscription, or cancel it. Only then take the file out of
  `COMPOSE_FILE` and start again. A payment page opened just before can still be paid for 24 hours: the next day, look at
  Stripe's payments and give back what came in. Nothing is for sale any more, who paid keeps the days already paid, and an
  account whose subscription still renews cannot be deleted until the key is back.
- **Another Stripe account** (from test to live above all): the customers of one do not exist in the other, and each account that
  once opened a payment page would be stuck. With the api stopped, after a backup, empty the table, then change the two files:

  ```sh
  docker compose stop souffle-api && ./backup.sh
  docker compose exec postgres psql -U souffle -d souffle -c 'DELETE FROM customers'
  ```

  Never on the same Stripe account: it would forget who paid.

### What Stripe must be set to

Settings › Billing. Set on the test environment on 2026-12-14; **to set again on the live account**, none of it is in the code.

| Where | Setting | Why |
|---|---|---|
| Subscriptions, « all retries fail » | **cancel the subscription** | Otherwise a refused card blocks the account for good: the person can only change their card, never subscribe again |
| Subscriptions, a payment left unconfirmed for 15 days | cancel the subscription | The same |
| Subscriptions, a dispute is opened | cancel at the end of the period | Nothing more is taken; a dispute won leaves the days already paid |
| E-mails to customers | expiring card, refused card, confirmation asked by the bank | They leave from Stripe, not from Brevo |
| Customer portal | card, invoices, the two subscription prices to switch between (month to year at once, year to month at the end of the year paid), **no cancellation** (Mathis, 2026-12-15) | « Carte et factures » opens it. A stop is asked in the app or on `/resilier`, which acknowledge it by e-mail as the law wants. The button stays off: a stop made there all the same is found at the next reading of Stripe, written and acknowledged, but not counted among the reasons |
| Branding | icon of the app, `#9DE833`, buttons `#141414` | |

Payment pages only take cards, with Apple Pay and Google Pay: that one is in the code (`billing::stripe`), whatever the dashboard says.

### Disputes and refunds

A payment taken back by the bank ends its access at the next event: a dispute opened or lost. Won, the access is back by itself.

A whole refund made by hand in the dashboard ends the access too, and **stops the subscription**: otherwise its next month would be
taken. Souffle does not follow that one: if Stripe fails it later (card closed), **nothing here says so** and the person has neither
the access nor the money. Look at it in the dashboard again a week later; failed, refund it another way. To offer a month and keep the subscription, give a credit or a discount on it, or refund a part only. A lifetime place given
back is not for sale again.

### Money owed back that does not leave

A withdrawal (« Renoncer », within 14 days) is written when it is asked, and ends what it covers at once; its money goes back
payment by payment, followed until it arrives. A payment given back for nothing (a 101st lifetime place, a second subscription)
is followed the same way. When money does not leave, the alert « un remboursement demandé n’est pas parti » names the request
(or the `pi_…` given back for nothing) and why, once a day while it lasts: a refund failed twice or came back (card closed), Stripe
refuses it, a refund has waited more than three days (our Stripe balance is short: Stripe keeps it waiting up to 45 days, then
fails it), the customer's bank disputes the payment, or the request is more than ten days old. The law gives 14 days from the
request. Then:

1. `./support.sh refunds` shows each request not settled, its customer (`cus_…`, the address is in Stripe's dashboard), each
   payment, what was paid (`paid`, empty until the api has read the payment at Stripe), what Stripe had given back of it
   before the request and still holds (`at_stripe_before`), what is owed (the rest), what Stripe gave back since, what was
   settled by hand, what is left, what waits at Stripe (`waits_at_stripe`: counted as given back when it was made before
   the request, but not arrived), and its state, which says what may be done. What is owed is all that was paid: a refund
   that fails, whoever made it and whenever, is owed again and shows in what is left:

   | State | What to do |
   |---|---|
   | `owed: Stripe may still give it back` | Nothing: it is asked again every night. Never a transfer: the refund could still leave |
   | `a refund waits at Stripe` | Top up the Stripe balance; it leaves by itself and the request ends |
   | `DISPUTED: accept it at Stripe, never pay by hand` | Accept the dispute at Stripe: the bank gives the money back. Refunded or transferred meanwhile, it could be paid twice. Lost, the payment counts as given back; won, the money is owed again and asked |
   | `blocked: settle then pay it another way, or retry` | Step 2, or step 3 if the cause of the refusal is gone |
   | `blocked, a part settled by hand: settle then pay the rest` | Step 2 for the rest; `retry` is refused |
   | `settled, but a refund made before waits at Stripe: top up the balance` | Top up the Stripe balance: the person does not have that part yet |
   | `settled` | Nothing: the request ends with its other payments, or the next night |

2. *Pay it another way*, **in this order**: look at the payment in Stripe's dashboard, agree on it with the person (write
   from there), then `./support.sh settle <request id|pi_…> "virement du 18/12"`, which prints the amount, then the
   transfer **of exactly that amount**. From `settle` on it counts as given back; the other way round, `settle` may refuse
   a payment already transferred (the bank disputes it since).
   - In Stripe's dashboard first: what the payment shows as refunded, failed refunds left out, must be what `refunds`
     shows (`at_stripe_before` + `by_stripe`). If Stripe shows more, `settle` would print too much: wait until `refunds`
     shows it too. If Stripe shows that all that was paid went back, make no transfer.
   - It takes blocked payments only, and names those of the request it leaves: disputed, waiting, or not refused yet. If it
     takes none it ends with an error, and no transfer is to be made.
   - It adds to what was settled before and never writes over it: if money comes back later, `settle` again gives the rest.
   - The reason is kept three years beside the request: a date and a means, never a name nor an account number. That the
     payment was given back outside Stripe is kept for good (its `pi_…` and the day), or it could be given back twice.
   - A part refunded by hand in Stripe's dashboard counts too, for its amount only, as soon as Stripe's event about it is
     read (seconds later; the next night if the event was lost). Never run `settle` before `refunds` shows that part: both
     would count.
   - The request ends the next night, or at the api's next start (`docker compose restart souffle-api`), and the « parti »
     e-mail leaves with the amount settled by hand (« par un autre moyen que celui de votre achat, comme convenu avec vous »).
3. *Ask Stripe once more*: `./support.sh retry <request id|pi_…>`, when what made Stripe refuse is gone. The next night, or at
   the api's next start, Stripe is asked for what is left; one more failure blocks it again. Refused for a payment that is
   disputed, or a part of which was settled by hand: the card would give back what the transfer already did.

A block lasts: after a refusal by Stripe, or two failed refunds, the api never asks for that payment again by itself. It goes
on reading what Stripe did, and the alert comes back every day until somebody runs one of the two commands.

A subscription stopped after a refused card ends at once, and its unpaid invoice is voided at Stripe so that the
acknowledgement's « vous ne devez rien » is true. When Stripe refuses to void it, the alert « une facture impayée n’a pas pu être
annulée » names the stop, the acknowledgement waits, and the night tries again; by hand: the invoice in Stripe's dashboard,
Change status › Void.

**« un e-mail obligatoire n’est pas parti »**: the acknowledgement of a stop or of a withdrawal, or the notice before a yearly
renewal, was refused by Brevo or got no answer. Nothing is lost: the api sends it again every night and at each start, and
says so once a day while it lasts. Look at Brevo's status and at the day's quota, then
`docker compose logs souffle-api | grep -e 'was not sent' -e 'was not announced'`, which give the request's id or the account's, never an address. Once
Brevo answers, `docker compose restart souffle-api` sends it without waiting for the night.

Stripe writes an invoice for each payment of a subscription, **none for the lifetime offer**: only a receipt. Invoices for single
payments cost extra at Stripe; the accountant says whether one is needed.

### After a restore

Payments made since the dump are unknown here, but not lost. The nightly reading corrects every customer the dump knows; those who
paid for the first time since then are only known by Stripe. Their next event logs
`an event for a customer we do not know customer=cus_…`. To find them all: Stripe's dashboard, Customers, created since the dump;
each one carries its account in the metadata `account`. If that account exists (`SELECT id FROM accounts`), link it and read again:

```sh
docker compose exec postgres psql -U souffle -d souffle \
  -c "INSERT INTO customers (stripe_id, account_id) SELECT 'cus_…', id FROM accounts WHERE id = '<account id>'"
docker compose restart souffle-api
```

- `INSERT 0 1`: linked.
- `INSERT 0 0`: no such account. The person signed in again since, with another id: `./support.sh find <address>` shows it. Never
  link a customer to an account that does not exist: its subscription would be stopped and given back.
- An error on `account_id`: this account has another customer, opened since the dump. Link nothing: in Stripe, refund and cancel
  whichever of the two was paid twice, or write to the person.

## Backups

`backup.sh` writes `pg_dump -Fc` (files `chmod 600`), reads it back in full, copies it to `SOUFFLE_BACKUP_REMOTE`, then
removes the old dumps on both sides. The dump waits 30 seconds for a table somebody holds and five minutes in all, then
fails rather than wait for ever. At night the api runs, and may hold one; a deploy from the workflow stops it before its
dump (`deploy/vps/README.md`, « What a deploy waits for »). A failed copy removes nothing, a failed backup only the oldest dumps
that had to go to make room for it. Either logs `ERROR: backup failed` and
e-mails the admins (`alert.sh`, through Brevo); a failed copy keeps the new local dump. What no e-mail can tell is a
backup that never started (VPS stopped, cron gone): look at `journalctl -t souffle-backup` from time to time.

A dump is removed when it is both older than `SOUFFLE_BACKUP_KEEP_DAYS` days and not among the 14 newest: two weeks
without backups, or a rebuilt and still empty server, do not cost the last real dumps at the first good night. Each
run counts, so an empty server left running pushes them out after 14 backups: restore before step 10. Only files named
`souffle-<date>.dump` at the top of the folder or of the remote are removed; to keep a dump for good, put it in a
subfolder or rename it.

**Room.** On the VPS the dumps share Souffle's own disk with Postgres's data (10 GB, `deploy/vps/README.md`,
« Souffle's own disk »). `backup.sh` makes a dump only if it leaves `SOUFFLE_BACKUP_RESERVE_MIB` free for Postgres
(2048 by default, a line of `.env` to change it): it counts twice the newest dump, or the database's size before the
first one. Short of room it removes the oldest dumps here, never the three newest, and only when that is enough;
otherwise it removes nothing, makes no dump, and the admins get the alert of a failed backup. Its last line says how
many dumps are here and how many more of that size would fit. The copies off the VPS are not counted: they stay as
`SOUFFLE_BACKUP_KEEP_DAYS` says. The dump is made as `souffle_owner`: nothing the api's role does to itself stops it.

From 70 % full the guard writes to the admins once a day (« What the guard says »): the data, Postgres's WAL (1 GB at most between two checkpoints) and the dumps all count. What to do then, in
this order: look at what grows (`df -h /var/lib/souffle`, `du -sh /var/lib/souffle/*`); remove a volume of before left
by a `rebuild.sh` or by « If Postgres itself no longer starts »; keep fewer nights here (`SOUFFLE_BACKUP_KEEP_DAYS`,
the copies off the VPS stay); or make the disk larger, below.

**A dump that fails every time** keeps every deploy out, since none starts without one. Why, as root in
`/opt/souffle/deploy`: the end of `/var/lib/souffle-deploy/backup.log` after a deploy, or `./backup.sh` by hand.

- *No room*: just above.
- *`canceling statement due to lock timeout`*: a session holds a table. `docker compose stop souffle-api`, then
  `./backup.sh`: the api gone, so are its sessions within a minute, unless one still runs a statement; then
  `docker compose restart postgres` ends them all.
- *`Dumping the contents of table "…" failed`, `Killed`, or Postgres that restarts meanwhile*: one value is longer than the
  memory of its container (512 MiB). The limits of `apps/api/migrations` refuse such a value since 2026-12-17; one written
  before would also keep the migration that sets them from applying (`check constraint … is violated by some row`). The
  error names the table. The size of a value is read without opening it, one column at a time:

  ```sh
  docker compose exec postgres psql -U souffle_owner -d souffle \
    -c "SELECT id, octet_length(message) FROM feedback WHERE octet_length(message) > 10000000"
  ```

  Then empty it, by its id (`UPDATE feedback SET message = '' WHERE id = '<id>'`), and `./backup.sh` again. Nothing a
  person sent is that long: the api refuses far shorter. It is the trace of something else: « After a bad build of the api ».

`restore-check.sh <dump>` restores a dump into a throwaway Postgres container and compares the `accounts` and
`usage_events` counts with the live database, which it only reads. Run it right after a backup: a new row makes it fail.
That container is on the disk the VPS's projects share, not on Souffle's, where a restore short of room would stop the
live Postgres: look at `df -h /` first, it takes about the size of the database, given back at the end.

`test.sh` proves these scripts, `support.sh` and the Caddy setup on a throwaway copy of this configuration, on any machine with
Docker.

### What the guard says

`souffle-guard` looks every hour and writes once a day per problem (`deploy/vps/README.md`, « What watches it »). First, as root:
`souffle-status`. Commands below run in `/opt/souffle/deploy`.

| Subject of the e-mail | What to do |
|---|---|
| « le disque de Souffle est plein à plus de 70 % » | The list just above |
| « le disque de Souffle n’est pas monté » | `mount /var/lib/souffle && mount /var/backups/souffle`, then `docker compose up -d --no-build --wait`. If it refuses: `journalctl -k` and `findmnt --verify` |
| « le disque du VPS est plein à plus de 85 % » | `docker system df`, `du -xh -d 2 / \| sort -h \| tail -20`: look first, it is every project's, so remove only what you know. Never a `docker system prune` here: it would take what other projects have stopped |
| « le VPS manque de mémoire » | `docker stats --no-stream` says who holds it. Souffle's own containers are capped |
| « … ne tourne pas », « … ne répond plus à son contrôle » | `docker compose logs --tail 50 <service>`, then `docker compose up -d --no-build --wait`. If it began with a deploy: « Rollback » |
| « … redémarre sans cesse » | Same logs: the last lines before each start say why |
| « Docker ne répond pas sur le VPS » | `systemctl status docker`: every project of the VPS is down with it |
| « aucune sauvegarde », « la dernière sauvegarde a plus de 26 heures » | `journalctl -t souffle-backup --since yesterday`, then `./backup.sh` by hand |
| « la copie des sauvegardes hors du VPS ne répond pas », « aucune copie récente » | `rclone lsf <SOUFFLE_BACKUP_REMOTE>` says why; `./backup.sh` makes a dump and copies it |

« c’est fini, … » means two looks in a row no longer found it.

### A larger disk

Souffle's disk is a file holding a filesystem: both grow while everything runs, without stopping Postgres (played on a
throwaway: 200 MB to 400 MB under a mounted filesystem, the files intact, `e2fsck` clean afterwards). As root, for
20 GB instead of 10, once the VPS has that much free (`df -h /var/lib`):

```sh
fallocate -l 20G /var/lib/souffle.img             # the file, larger: what it holds stays
device="$(findmnt -no SOURCE /var/lib/souffle)"   # the loop device it is mounted from
losetup -c "$device"                              # which reads the file's new size
resize2fs "$device"                               # and the filesystem takes it
```

- **Check**: `df -h /var/lib/souffle /var/backups/souffle` shows the new size twice; `docker compose ps` still shows
  `postgres` and `souffle-api` `healthy`.
- **If** `resize2fs` refuses to grow it mounted: `docker compose down` in `/opt/souffle/deploy`, `umount
  /var/backups/souffle /var/lib/souffle`, `e2fsck -f /var/lib/souffle.img && resize2fs /var/lib/souffle.img`, `mount
  /var/lib/souffle && mount /var/backups/souffle`, `docker compose up -d --wait`: a few minutes without the service.
- **Back**: a filesystem does not shrink while mounted, and shrinking it is not worth the risk: leave it.

Nothing else changes: `/etc/fstab` names the file, not its size, and `install.sh` run again leaves a disk it finds.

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
docker compose stop souffle-api
docker compose exec postgres psql -U postgres -d postgres --single-transaction \
  -c 'ALTER DATABASE souffle RENAME TO souffle_restored' -c 'ALTER DATABASE <previous> RENAME TO souffle' \
  -c 'REVOKE CONNECT ON DATABASE souffle_restored FROM souffle' -c 'GRANT CONNECT ON DATABASE souffle TO souffle'
docker compose up -d --no-build --wait souffle-api
```

**Who does what in Postgres.** The api and every script of this folder act as `souffle`, which reads and writes the
rows and owns nothing (`psql -U souffle -d souffle`, as the commands of this file do). `souffle_owner` owns the database
and every table: only the migrations connect as it (`souffle-migrate`, at each start: `migrate.sh` and git's SQL files,
with the psql of `postgres:17`), and `restore.sh` restores a dump as it. The superuser makes, renames and removes databases, always from the database `postgres` (`psql -U postgres -d
postgres`), and puts both roles back as they must be at each deploy (`postgres-init.sh open`): **never connect to the
database `souffle` as `postgres`**. A trigger, a function or a search path written there by the owner would run with the
superuser's rights, which is the one way that role has out of its database.

A dump holds everything the owner defined, triggers and functions included. `restore.sh` is for a database lost or
corrupt, from a dump you trust; after a bad build of the api, the next section.

## After a bad build of the api

A build that was tampered with (a crate, a base image) ran its code in the api's container: the provider keys,
`trial-history.key`, `SOUFFLE_PROXY_SECRET`, and the database as the role `souffle`, so every row, read and written.
What it did not hold: Postgres's superuser, the owner's role (the migrations are git's SQL, applied by psql), a
program in Postgres's container, a file of the VPS, a file of its container that outlives it (they cannot be written).
It could not change a table, add a trigger or a function; what it changed of itself, its password and its settings,
the next deploy puts back once that api is stopped, before anything else starts.

**A clean deploy does not undo it.** It replaces the container; the rows stay as that code left them: a session it
wrote opens an account, an address it changed receives the next sign-in link. So the rows are taken from a dump made
before it, on a new volume: the same way also takes out what a bad migration of git, or anybody who held the owner's
role, would have left (a trigger, a function, a policy). As root, in `/opt/souffle/deploy`, in this order:

1. Stop the api, whatever image it runs: `docker compose stop souffle-api`.
2. Choose the dump: the last one made **before** the bad deploy. A deploy dumps the database before it starts an image,
   so `ls -l /var/backups/souffle` beside the hour of the bad run in GitHub (Actions › Deploy) says which. Everything
   written since is lost, as for a restore.
3. Name the commit that ran when that dump was made, the one before the bad one: `docker image ls souffle-api` (a
   deploy keeps the image that runs and the one before), then
   `sed -i "s/^SOUFFLE_API_TAG=.*/SOUFFLE_API_TAG=<that tag>/" .env`. `rebuild.sh` refuses a dump made under other
   migrations than those in `/opt/souffle/migrations`, and says which. Then put that commit's migrations in place,
   from the Mac: `git archive <that commit>:apps/api/migrations | ssh <host> "sudo -n sh -c 'find
   /opt/souffle/migrations -mindepth 1 -delete && tar -xf - --no-same-owner -C /opt/souffle/migrations'"`
   (`server/migrations` for a commit from before the move to `apps/api`). If the image is gone, send it again
   (COOLIFY.md, « Update ») and stop the api again.
4. A new password for the api's role: the bad build read it. The owner's never reached a build.

   ```sh
   password="$(openssl rand -hex 32)"
   printf %s "$password" | install -m 400 -o 999 -g 999 /dev/stdin /etc/souffle/secrets/database.password
   printf 'postgres://souffle:%s@souffle-postgres:5432/souffle' "$password" |
     install -m 400 -o 10001 -g 10001 /dev/stdin /etc/souffle/secrets/database.url
   unset password
   ```

5. Rebuild the database:

   ```sh
   ./rebuild.sh /var/backups/souffle/<file>.dump
   ```

   It starts Postgres on a new volume (the roles are made again, the api's with its new password), takes the schema
   from the migrations in place, then the rows of the dump and nothing else of it, signs everybody out (the sessions
   were readable, and could be written), and starts the api. It refuses to begin while `database.password` is
   one the api's role was ever given. When it fails on the way, Postgres is back on the volume of before and the api
   stays stopped: correct what it names, and run it again.
   - **Check**: it ends with `rebuilt: N accounts`; `docker compose ps` shows `postgres` and `souffle-api` `healthy`;
     the app asks to sign in again.
6. Each provider key (Brevo, ElevenLabs, Anthropic; Stripe's key and webhook secret if payments are on): a new one in
   the provider's console, the old one revoked there, the new one written as README.md « 6. The secrets » › Back says.
7. `SOUFFLE_PROXY_SECRET`: a new line in `.env` (`openssl rand -hex 32`), then `docker compose up -d --no-build --wait`.
8. `trial-history.key` was readable too. Changing it forgets who already had a trial (« What a deleted account
   leaves »): Mathis decides.
9. Deploy the corrected build through the workflow: its commit's migrations run on the rebuilt database.
10. Once the service is checked, remove the volume of before with the command `rebuild.sh` printed (Docker's volume
    and, on Souffle's own disk, its folder: both volumes share its 10 GB until then), and put aside the
    dumps made since the bad deploy (a subfolder of `/var/backups/souffle`, and of the storage off the VPS): they carry
    what the bad build left. `rebuild.sh` reads only their rows; `restore.sh` would bring everything back.
11. Browsers. The api's address opens pages too (the sign-in link, the pages for leaving): a bad build served its own
    there. None could install a service worker, which would have gone on reading sign-in links after the clean
    deploy: the proxy in front of the api answers 403 to a browser that fetches one, and that is git's, not the
    build's. What such a page could still leave in a browser that opened it is data stored under the api's address,
    and a page it told the browser to keep; neither runs by itself. For the admins: clear the site data of
    `api.<domain>` and of `admin.<domain>`, then sign in again. Nobody else can be asked, and everybody is signed out
    by step 5.
12. What it read stays read: the accounts' addresses, what people wrote to support. Whether people and the CNIL must be
    told is Mathis's call, within 72 hours of knowing. What it may have changed before the dump was made cannot be told
    from the dump alone: compare with an older one.

`test.sh` plays steps 4 and 5 with a planted trigger, which must be gone, and once more from a dump made after it was
planted.

### If Postgres does not answer

A deploy that ends with « Postgres does not answer » has stopped the api, restarted Postgres once, and given up; what ran
before could not start either. The service is away. As root in `/opt/souffle/deploy`:

1. `docker compose ps -a postgres` and `docker compose logs --tail 50 postgres` say why: no room on Souffle's disk
   (`df -h /var/lib/souffle`, « Backups » above), the disk not mounted (« What the guard says »), a setting it cannot read,
   a recovery that is not over (`database system is starting up`: wait, it ends by itself).
2. Once that is gone: `docker compose restart postgres`, then `docker compose up -d --no-build --wait` starts what ran
   before, whose files and tag are back in place.
3. `curl -i https://api.<domain>/health`, then deploy again.

If it never starts again, its data is what is broken: just below.

### If Postgres itself no longer starts

Once only, set its volume aside: Postgres starts on a new, empty one, and the one before stays where it is.

```sh
docker compose down
volume="postgres-$(date -u +%Y%m%dT%H%M%SZ)"
{ grep -v '^SOUFFLE_POSTGRES_VOLUME=' .env; echo "SOUFFLE_POSTGRES_VOLUME=$volume"; } >.env.new && mv .env.new .env
./data-volume.sh && docker compose up -d --wait postgres
```

Nothing is copied nor removed: `.env` names another volume, which `data-volume.sh` makes on Souffle's own disk. Then
restore into it, as many times as it takes (wrong file name, bad dump); the server opens only after a restore that
worked:

```sh
./restore.sh /var/backups/souffle/<file>.dump && docker compose up -d --wait
```

Once the service is checked, remove the volume of before, which holds personal data and shares the 10 GB of Souffle's
disk with the new one: `docker volume rm souffle_postgres-data && rm -rf /var/lib/souffle/postgres/postgres-data` (the
name it had: `postgres-data` the first time, or the one `.env` named before).

### On a new VPS

The accounts come back **before** anyone can reach the server and **before** any backup runs: an empty database must
never be served, nor copied over the real dumps. You need the storage's access and the `crypt` passwords kept off the
VPS.

1. Steps 4 to 7 of the [first install](README.md), with new secrets, except one: `trial-history.key` comes back from the
   password manager, or every deleted account may start a new trial. If payments were open, the two Stripe files and
   `compose.payments.yaml` too (« Payments », steps 3 and 4). In step 7, leave `SOUFFLE_BACKUP_REMOTE` out. If Brevo restricts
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
   docker compose build souffle-api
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
   `docker compose up -d --wait souffle-api`.
4. Release an app whose `releaseBaseURL` is the new name.
5. Keep the old name in `SOUFFLE_DOMAIN` as long as app versions call it: raise `SOUFFLE_MIN_APP_VERSION` to the
   first version on the new name, wait until the old versions have updated, then remove the old name and its
   records.

## Logs

`docker compose logs -f souffle-api`: one line per request (method, route, status, duration, account id), never an
address, a token or a text. Caddy keeps no access log on purpose (sign-in links carry their token). It still logs the
requests it could not pass to the api, with their path but neither query nor headers, and everything about certificates.
