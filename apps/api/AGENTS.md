# Souffle API (`souffle-api`)

Rust (pinned by `/rust-toolchain.toml`), axum 0.8, sqlx 0.9 on PostgreSQL 17, tokio. Accounts, sign-in by e-mail
link, sessions, the relay to ElevenLabs and Anthropic paid with Souffle's keys, and usage counts.

## Layout

| Path | What |
|---|---|
| `src/main.rs` | Wiring only: config, pool, mailer, router, serve; `souffle-api migrate` applies the migrations and ends, for local runs; the server never migrates |
| `src/config.rs` | Environment; secrets from `NAME` or the file named by `NAME_FILE` |
| `src/http/` | Router, `/health` (with the database), `/live` (without, for Docker), the `{code, message}` error with its closed list of codes, `X-Souffle-Version` gate, client IP, `request_log.rs` |
| `src/auth/` | `address.rs` (an address and the mailbox behind it), `magic_link.rs` (sign-in rules), `limits.rs` (who may ask how often), `session.rs` (opaque sessions, `SignedIn` extractor), `account.rs`, `source.rs` (« Comment avez-vous connu Souffle ? », kept with the account), `trial_history.rs` (what outlives a deleted account), `routes.rs`, `open_page.rs` (`/auth/open`), `site_form.rs` (what the site's forms share: limits, robots, 303), `invitation.rs` (three months from an admin: make, accept, apply at sign-in, the word a week before the end, purge) and `invitation_form.rs` (`POST /v1/invitations`, the site's form) |
| `src/relay/` | `caller.rs` (the signed-in account, at most 120 calls a minute), `standing.rs` (may it make one more call), `transcription.rs` and `elevenlabs.rs` (single-use tokens), `scribe_session.rs` (pure: how ElevenLabs transcribes each socket, given with its token), `messages.rs`, `allowlist.rs` and `anthropic.rs` (`/v1/messages`), `text_call.rs` (one text call, in its own task, read and counted to its end even when the app leaves), `answer_usage.rs` (what it cost), `server_timing.rs` (the `Server-Timing` of the answers), `routes.rs` |
| `src/usage/` | `record.rs` (one `usage_events` row per relayed call, numbers only), `access.rs` (pure: what an account may use, the only place that decides), `quota.rs` (pure: the allowances, over a day or a week), `budget.rs` (the day's budget shared by the accounts that do not pay), `price.rs` (the providers' prices), `used.rs` (what an account used over its span), `free_week.rs` (what `/v1/me` shows of the free part) |
| `src/billing/` | Paying through Stripe: `offer.rs` (what is for sale), `stripe.rs` (the calls), `signature.rs` (proof of an event), `paid.rs` (pure: what Stripe's lists give), `sync.rs` (reads Stripe, writes `customers`, the only writer of a paid access), `customer.rs` (that table), `checkout.rs`, `webhook.rs`, `leaving.rs` (`DELETE /v1/me`), `return_page.rs`, `shown.rs` (what `GET /v1/billing` says), `routes.rs`. Leaving: `request.rs` (what an account asks, one at a time, to its end), `stopping.rs` (stop, take back, void what a refused card left unpaid), `staying.rs` (two months at half price), `withdrawal.rs` (the 14 days: each request on its own, its access, Stripe's end of it, its money) and `deadline.rs` (pure: until when), `departure.rs` (the `departures` table: stops, withdrawal requests, their e-mails), `owed.rs` (`payments_owed`: each payment owed back, and where it stands), `refund.rs` (the only place that asks Stripe for money back, and follows it), `acknowledgement.rs` (the e-mails that say it is received, then done), `reason.rs` (why, counted by month), `renewal.rs` (the notice before a yearly renewal), `leaving_site.rs`, `leaving_link.rs` and `leaving_page.rs` (the same from the site, without the app), `night.rs` (all that is daily) |
| `src/admin/` | The back office: `sign_in.rs` (a code by e-mail, for `SOUFFLE_ADMIN_EMAILS`), `web_session.rs` (its cookie, where a write may come from), `access.rs` (who is an admin), `feedback.rs`, `reply.rs` (an answer to a feedback, by e-mail, kept once sent), `stats.rs`, `newcomers.rs` (activation, and where the new accounts came from), `income.rs` (who pays, what each access costs), `invitations.rs` (make a friend's link, see where each stands), `routes.rs` |
| `src/feedback/` | `record.rs` (what people write to us: ten a day each, gone with the account and after 12 months), `routes.rs` (`POST /v1/feedback`) |
| `src/progress/` | The progress of the Mac's game, one total per account: `shape.rs` (pure: what a batch may hold), `record.rs` (the tables, a batch counted once under the account's lock, the total, the reset by its id (the same id again erases nothing more), batch ids forgotten after 90 days), `routes.rs` (`/v1/me/progress`, `/v1/me/progress/batches`) |
| `src/windows/` | « Souffle sur Windows », the site's form (`POST /v1/windows`, outside the version gate): `phone.rs` (pure), `waitlist.rs` (the table, double opt-in, purge), `routes.rs` (every answer a 303 to the site; each link of the e-mail opens a page whose button posts) |
| `src/email/` | `Mailer` trait, `brevo.rs`, `console.rs`, `sign_in.rs` and `templates/` (the French e-mail), `alert.rs`, `reply.rs` (our answer to a feedback, theirs quoted, escaped), `windows.rs` (confirm, or leave), `billing.rs` (stop, withdrawal, renewal, link to leave), `invitation.rs` (three months offered, their end) on `letter.rs` (their common look) and `french.rs` (dates, amounts) |
| `src/alert.rs` | One e-mail a day at most to the admins for each limit reached by everyone, and for the feedback of the day, never with its text |
| `src/rate_limit.rs` | The in-memory limiter behind every « so many per minute, hour or day » |
| `src/db/` | Pool and migrator |
| `migrations/` | sqlx migrations, append-only from the first deployment on |
| `fixtures/` | What the Mac app's own code wrote before its job moved here, read by the tests: the server must find the same |
| `bench/` | `load.mjs` (what the api adds, how much it holds, an old server and a new one in turn), `README.md` |
| `.sqlx/` | Offline query data, committed: the Docker image builds without a database |
| `deploy/` | `Dockerfile` (cargo-chef), `compose.yaml` (`souffle-api` + `postgres`, local), `souffle-migrate` (the migrations, before the api: `migrate.sh` applies the SQL files of `migrations/` with the psql of `postgres:17`, recorded as sqlx records them), `postgres-init.sh` (the two roles: `souffle_owner`, which owns the schema and runs the migrations, and `souffle`, the api's; made when a volume is first started, put back at each deploy), `compose.vps.yaml` (adds Caddy and secrets as files), `compose.payments.yaml` (Stripe's two secrets, once they exist), `Caddyfile`, `data-volume.sh` (Postgres's volume as a folder of Souffle's own disk, where the VPS has one), `backup.sh` (a dump only if there is room for it), `alert.sh` (tells the admins it failed), `restore-check.sh`, `restore.sh`, `rebuild.sh` (a new volume, the schema from the migrations and only the rows of a dump: after a bad build), `support.sh` (the only way to extend, free or block an account by hand), `stripe-setup.sh` (product, prices and webhook, in test mode), `test.sh`, `README.md` (first install, what it can cost) and `RUNNING.md` (the rest of its life) |

Dependencies go `http → relay → auth → usage → db`, `billing → auth`, `billing → usage::access` (the free part, to say it), `admin → billing::offer` and `billing::reason` (prices, counts), `relay`, `feedback`, `windows`, `billing` and `auth → alert → email` through the trait, `windows → auth` (address, secrets, the day's e-mails), `progress → auth` (who is signed in, a random salt, `HistoryKey` for the apps), `admin → windows` (a count). Nothing points back
to `http`: `auth` returns `AuthError` and `relay` returns `RelayError`, `billing` returns `BillingError`; `http::error` maps them to a code.

## Commands (from this folder)

- Test database: `docker run -d --name souffle-pg-test -e POSTGRES_PASSWORD=postgres -p 55432:5432 postgres:17`,
  then `export DATABASE_URL=postgres://postgres:postgres@localhost:55432/souffle`,
  `cargo sqlx database create && cargo sqlx migrate run` (sqlx-cli 0.9.1:
  `cargo install sqlx-cli --version 0.9.1 --locked --no-default-features --features postgres,rustls`).
- `cargo test` (each `#[sqlx::test]` gets its own database), `cargo fmt`, `cargo clippy --all-targets -- -D warnings`.
- After changing a `query!`: `cargo sqlx prepare` and commit `.sqlx/` (CI runs `cargo sqlx prepare --check`).
- Local stack: `docker compose -f deploy/compose.yaml up --build`, API on `http://localhost:8080`
  (`SOUFFLE_API_PORT` and `SOUFFLE_PUBLIC_URL` to move it). The console mailer prints the link and the code in the
  api logs.
- After changing anything in `deploy/*.sh` or the compose files: `deploy/test.sh` (what the api's role may do to the
  database, backup, alert, retention, off-VPS copy, restore, rebuild, support, on a throwaway stack with the real api) and `deploy/test-coolify.sh` (the addresses behind Coolify's Traefik; build
  `apps/admin` first).

## Rules

- One log line per request: method, route, status, duration, account id (`http::request_log`). Never a body, a query
  string (`/auth/open?token=…`), an e-mail, a token, a code or relayed text; provider errors keep their status only.
  `http::tests::logs` asserts it at TRACE level.
- `/v1/messages` and `/v1/transcription/token` say in `Server-Timing` what we took (`server`) and what the provider took
  (`provider`, absent when it was not called): milliseconds, nothing else, kept nowhere. A streamed answer says what is known
  before its first byte; how long all of it took is `usage_events.duration_ms`.
- Only SHA-256 hashes of tokens and codes are stored. Sign-in answers are the same whether the address has an account.
- A migration is plain SQL that psql sends as it is (`migrate.sh`): named `<version>_<lowercase words>.sql`, in a
  transaction, never `-- no-transaction`; `deploy/test.sh` checks that what it records is what sqlx records.
- Migrations are additive and fixed forward: never edit a released one. The migrator ignores migrations it does not
  know, so the previous image starts on a newer schema (`db::tests`). A Rust type reading a column added later must
  accept values it does not know.
- Every column of any length has a limit in the schema (`CHECK (octet_length(…) <= …)`; a list, what it holds too), twice
  what the api accepts: `pg_dump` holds a value whole in memory, and one that is too long ends every backup, so every
  deploy. `db::tests` lists the columns without one; a limit raised in the api is raised there first.
- `/v1` stays readable by old builds: a new field is optional, a removed one keeps being sent until
  `SOUFFLE_MIN_APP_VERSION` moves past the builds that need it.
- No secret in the repo: Brevo key, database URL and passwords come from the environment or `_FILE`.
- Two roles in Postgres (`deploy/postgres-init.sh`), neither a superuser. `souffle_owner` owns the database and every
  table; only the migrations connect as it (the service `souffle-migrate`, before the api starts: git's SQL files
  through psql, never the build's binary; `souffle-api migrate` does the same for local runs). `souffle`, the
  api's, reads and writes rows (`SELECT`, `INSERT`, `UPDATE`, `DELETE`, sequences) through default privileges and owns
  nothing, so the server cannot run migrations and never does. Migrations use nothing that asks for a superuser (no
  untrusted extension, no `COPY … PROGRAM`) and nothing the api's role must own; a table they make is the api's to
  read and write without a `GRANT`. The superuser never connects to the database `souffle`: it makes and renames
  databases from `postgres`, and the scripts of `deploy/` act as `souffle`. The api's container is read-only: the api
  writes no file.
- `SOUFFLE_MAILER=console` is for local runs only: it prints live sign-in links on stdout.
- A token comes with the settings of its socket, never with a host: where the voice goes is written in the app alone.
- The relay never passes a provider's 401, 403 or 429 through: an upstream 400, 404, 413 or 422 is `invalid_request`,
  anything else `upstream_unavailable`, without the provider's body. Tests point `ELEVENLABS_BASE_URL` and `ANTHROPIC_BASE_URL` at a
  local fake (`http::tests::upstream`) that checks what leaves.
- What an account may use is computed by `Access::of` from six dates, never stored, and the first rule wins: blocked, lifetime,
  subscriber, friend (`free_until`: friends and testers, wide limits, never unlimited), trial, then the free part. Who pays
  shares no budget with others. One
  `Limits` per kind of access, over a day, or over a week for the free part: the seven days that follow its first call
  (`accounts.free_week_started_at`, written with that call by `Standing::allowed`).
- A dictation started under the limit gets a full socket: it is never cut in the middle of a sentence.
- The app's word is not proof: the number of meeting tokens is capped per stream, and the shared budgets count a token
  no lower than its floor (`usage::budget`). A token not reported yet counts in full.
- A paid access is what Stripe says when asked. A webhook is believed for one thing, the name of the customer, once its
  signature is checked on the raw body; the app and the pages people come back to are believed for nothing.
- Test keys only: the server does not start with a live one (`billing::stripe::SecretKey`). Opening real payments is a
  change of this code, decided as such.
- Money taken for nothing is given back by `sync`: a lifetime payment past the last place, or a second one, or a second
  subscription; owed in `payments_owed` and followed as a withdrawal's. An account is deleted once its subscription is
  cancelled at Stripe, or not at all; what it is owed back is still followed after.
- Stopping and resuming act at Stripe first, then read it again (`sync`), never compute. A stop is written before Stripe is
  asked; the night confirms or drops one whose answer was lost. A resume whose answer was lost, or one made at the portal,
  undoes the earlier stop. A subscription ended at once after a refused card has its unpaid invoices voided before its
  acknowledgement (« vous ne devez rien ») leaves. A subscription `sync` finds ending at Stripe by somebody's request, with
  no stop written here (Stripe's portal, which is set without its cancel button), is written and acknowledged all the same;
  not one Stripe ended by itself (a dispute, a refused card), nor for who once bought for life (that end may be ours). A
  subscription already withdrawn is nothing to stop. One living stop for a customer and an end (a unique index): two
  events at once write one row and one e-mail; a reading that began before a resume writes none; the end of a withdrawn
  subscription undoes its own stops only.
- A withdrawal is a request of its own: written when asked, with its own time and the payments it owes (`payments_owed`, one
  row per payment for ever, so none joins two requests), it never joins one asked before. What it covers gives nothing from
  that moment, Stripe away or not (`customer::withdrawn`, and `sync` leaves it out). Then three things apart, each tried every
  turn, none waiting on another: Stripe stops what it ends (`ended_at`), each payment goes back on its own (`done_at` once all
  are settled), and what the subscription billed since the request joins it. The request, Stripe's events and the night take
  every request under way further, the oldest first.
- What is owed of a payment is all that was paid: it is settled once Stripe has nothing left of it, beyond what the bank
  took back and what was settled by hand, whoever asked for its refunds and whenever one fails. Each turn reads the payment
  first, in one answer of Stripe (`Stripe::payment`): what was paid, what is left of it, its refunds
  (`expand[]=latest_charge.refunds`, their list when there are more than it says at once) and whether the bank holds it;
  it keeps every one of those refunds in `refunds` as it stands now (ours, one whose answer was lost too, those made by
  hand in the dashboard, those made before the payment was owed), then what was paid (`payments_owed.paid_cents`). Stripe
  counts a waiting refund in the charge's `amount_refunded` at once and takes a failed one out of it (read in test mode,
  2026-12-17), so the refunds table and the charge say the same; where it stands is read from `payments_owed_standing`,
  which the api and `deploy/support.sh` share between two turns. A refund is followed for 60 days from the turn that first
  kept it (`refund::follow`: Stripe's events, the night): one that fails is owed again and told, the request under way
  again. Until a turn has read the payment (a request written while Stripe is away, a row of the image before),
  `paid_cents` is absent and what is owed is what the reading it was written from had left (`cents`).
- `refunds_before` (`payments_owed`; `withdrawable` for a request written while Stripe is away) names the refunds Stripe
  said in the answer the amount shown to the person came from. It takes nothing out of what is owed for good; it only
  tells what Stripe had given back before the request from what the request gives back itself, so that the app, « parti »
  and `support.sh refunds` say the second (`cents` and `given_cents` of the view; `before_cents` is the first, while it
  holds). Absent (rows written before it was kept), every refund is said given back for the request.
- A payment goes back for an amount that is said, never « what is left »: the smaller of what is still owed (`left_cents`)
  and what Stripe still has of it. A new idempotency key after an error or a failed refund, the try kept on the payment,
  and for another amount; the same key always carries the same request (our name in `metadata[souffle_owed]` included,
  which nothing reads here), Stripe refuses another one. Settled when what went back reaches what is owed, each part for
  its amount only: refunds that succeeded, what was paid by hand (`deploy/support.sh settle`, which adds), what the bank
  gave back after disputes it won. So a refund that comes back after a settlement by hand is owed again. A dispute open
  holds the payment (a question of the bank, `warning_…`, does not: a full refund may answer it) and never closes the 14
  days: the request is written and held; won, the money goes back. A turn that read the payment keeps what it found on
  it: disputed or not, and blocked when Stripe cannot give it back (two refunds of it failed, whoever made them, nothing
  left there, or the refund refused); only a blocked payment may be settled by hand, never while the bank holds it. A turn
  that could not read the payment writes nothing, no block either, even when Stripe refuses for good to show it
  (`StripeFailure::PaymentHidden`, told as such): one that was not blocked before is not settled by hand, and it leaves by
  itself once it is read again; one blocked before can still be settled, and the alert says to look at Stripe first.
- A block lasts. Once a payment is blocked, or a part of it was settled by hand, the api never asks Stripe for it again by
  itself, whatever the turn (request, event, night): it goes on reading what Stripe did and telling the admins. The only
  ways on are by hand, in `deploy/support.sh`: `settle` (first, then the transfer), or `retry`, which lifts the block for
  one more ask of what is left and is refused once a part was settled by hand; after a retry one failure blocks again.
- What was given back outside Stripe is remembered for good (`payments_settled_by_hand`: the payment's id and the day,
  nothing else): nothing at Stripe says it, and without it a lifetime payment would give its access again once its request
  is forgotten, or a payment made for nothing would be refunded by card a second time.
- Nothing owed waits in silence: a refund that comes back, a refusal, a dispute, and at night a refund waiting more than three
  days or a request more than ten days old, are told to the admins once a day for each request, by its id, never an address.
  The alert gives the command to settle by hand only for a blocked payment, and says never to pay a disputed one.
- The 14 days run from the payment of a purchase, end with the last day in Paris, go on to the next working day, and are judged
  at the time asked (`billing::deadline`). A change of plan is a purchase and opens its own; a plain renewal of the same plan
  opens nothing.
- The half-price offer is an amount (4,50 € off), not a percentage. Its coupon, `souffle_stay_two_months`, is made by the
  server the first time and checked each time; its trace is on the subscription, then in `customers.stay_taken_at`, for ever.
- A reason for leaving is counted by month when it is asked (`leaving_reasons`), never kept on a request, tied to nobody, sent
  to nobody; its rows are written again every night, so that no row's version (`xmin`) points to the request that counted it.
  A stop Stripe then refuses is counted too. `departures` and `payments_owed` carry no address and go after three years.
- An e-mail the law wants (stop, withdrawal received, withdrawal done, yearly renewal) is claimed, then sent, and marked sent
  only once it left; a failure frees it for the next night, undoes nothing, and is told to the admins once a day. It counts
  among those of the day and is never refused for it. « parti » says « en entier » only when no part came from the bank,
  and says that no payment will be taken any more only once Stripe
  stopped what the withdrawal ends. A withdrawal gets « reçue » when asked, then « parti » from whatever settles it (the request, Stripe's
  event, the night); money owed again after it writes « parti » again once settled, never « reçue » again. A « parti » that
  was leaving while its money came back is not marked sent.
- A link to leave from the site lasts an hour, does one thing, opens no session; its page acts on a button, never on the GET.
- Every call is written before it leaves, at the most it can cost, under one lock for all decisions (`Standing::read`);
  a cap shared by many accounts is proved with many of them calling at once on a slow provider.
- The cost is kept on each `usage_events` row, at the prices of the day of the call. Text counts whatever its status: an
  answer cut on the way may be billed, so it counts as long as it was allowed to be. The day is the Europe/Paris
  calendar day, computed by Postgres.
- One account per mailbox (`Address`): no `+tag`, no Gmail dots. Deleting an account removes everything that names the
  person; its keyed hash stays with the end of the trial and the block, and the calls of the last seven days keep its random
  id, so that coming back brings nothing new.
- An account is extended, freed or blocked by `deploy/support.sh` alone, with a reason kept in `admin_actions`: no HTTP
  route writes to someone else's account, but for one thing. An invitation made in the back office gives three months
  (`free_until`, never shortened) to the account of the address its friend gave, at once or at its first sign-in, with
  its line in `admin_actions` in the name of the admin who made it.
- An invitation keeps the digest of its code and the friend's mailbox as a keyed hash only (`HistoryKey`, prefix
  `invitation:`), gone once used or expired; its first name and its account go twelve months after use or expiry. One
  use; 30 days to accept, 30 more to sign in.
- What a person writes to us is in the `feedback` table only: never in a log, nor in the e-mail that announces it. Our
  answers are in `feedback_replies`, gone with their feedback, never in a log; a reported dictation is never quoted in one.
  The words of « Autre » (« Comment avez-vous connu Souffle ? ») live on the account alone (`accounts.source_detail`): never
  in a log, never in the stats.
- Who wants Souffle on Windows is in `windows_waitlist` only: an address, maybe a phone, never in a log. Kept once its link
  is confirmed (a page's button, never the GET a mail scanner makes), within 48 hours otherwise, 24 months at most; leaving
  deletes the row. The same answer whether the address was there or not; the back office sees a count, never a list.
- Sessions end after 90 days without use; `last_seen_at` is written at most once an hour.
- `/v1/admin/*` is for the addresses of `SOUFFLE_ADMIN_EMAILS`, read again at every request. The back office has its own
  sessions (12 hours, a `__Host-` cookie, `admin_sessions`): its cookie opens nothing else, a session of the app opens only
  the numbers (`GET /v1/admin/stats`, for the command line). A write must come from `SOUFFLE_ADMIN_URL`. These routes ask
  for no app version. Expired sign-in tokens are purged daily, a day after they expire.
- The client's address is the peer's, unless the request carries `SOUFFLE_PROXY_SECRET` in `X-Souffle-Proxy`: then it
  is the last `X-Forwarded-For` entry. Only a proxy of ours holds that secret (Caddy, or Coolify's Traefik once
  `deploy/COOLIFY.md` step 2 has passed), sets `X-Forwarded-For` to the real client IP and writes the header in place
  of a client's own. `http::client_ip` compares it in constant time and takes it off the request: no handler sees it.
  Without the secret (a local run), nothing a request says about its address is believed.

## Configuration

Required: `DATABASE_URL`, `SOUFFLE_MAILER` (`console` or `brevo`), and `SOUFFLE_TRIAL_HISTORY_KEY` (at least 32
characters; changed or lost, every deleted account gets a new trial). `brevo` also needs `BREVO_API_KEY` and
`SOUFFLE_MAIL_FROM`; `SOUFFLE_MAIL_FROM_NAME` defaults to Souffle. Every secret can be a file: `<NAME>_FILE`.

| Setting | Default |
|---|---|
| `SOUFFLE_BIND`, `SOUFFLE_PUBLIC_URL`, `SOUFFLE_MIN_APP_VERSION` | `0.0.0.0:8080`, `http://localhost:8080`, `0.1.0` |
| `SOUFFLE_SITE_URL` (where the site's forms send people back, and where an e-mail says how to stop) | `https://trysouffle.com` |
| `SOUFFLE_PROXY_SECRET` (or `_FILE`; at least 32 characters: what the proxy in front says in `X-Souffle-Proxy`) | none: the peer is the client |
| `SOUFFLE_LINKS_PER_EMAIL_PER_HOUR`, `SOUFFLE_LINKS_PER_IP_PER_HOUR`, `SOUFFLE_LINKS_PER_IP_PER_DAY` | 5, 20, 40 |
| `SOUFFLE_MAILS_PER_DAY` (everyone together, under Brevo's own limit) | 280 |
| `SOUFFLE_SIGN_INS_PER_IP_PER_HOUR`, `SOUFFLE_NEW_ACCOUNTS_PER_IP_PER_DAY` | 60, 10 |
| `SOUFFLE_DAILY_DICTATION_MINUTES`, `SOUFFLE_DAILY_MEETING_MINUTES` (per meeting stream) | 60, 180 |
| `SOUFFLE_DAILY_TEXT_MICRODOLLARS` | 500000 |
| `SOUFFLE_DAILY_TRANSCRIPTION_TOKENS`, `SOUFFLE_DAILY_MEETING_TOKENS` (per meeting stream), `SOUFFLE_ACTIVE_MEETING_TOKENS` | 300, 30, 3 |
| `SOUFFLE_TRIALS_DAILY_BUDGET_DOLLARS` (all the trials), `SOUFFLE_TESTERS_DAILY_BUDGET_DOLLARS` (all the friends), `SOUFFLE_FREE_DAILY_BUDGET_DOLLARS` (all those past their trial) | 10, 10, 10 |
| `SOUFFLE_ADMIN_EMAILS` (comma-separated: `/v1/admin/stats` and the alerts) | nobody |
| `SOUFFLE_ADMIN_URL` (where the back office is, `https://…`) | none: nobody signs in to it |
| `SOUFFLE_REPLY_TO` (the Reply-To of an answer to a feedback sent from the back office) | none: answers go to the sender |
| `SOUFFLE_EUR_PER_USD` (the estimated cost of `/v1/admin/stats`) | 0.86 |

The daily allowances are those of a trial; a friend's account has its own (`usage::access::FRIEND`),
the free week too (`usage::access::FREE`). A restart applies a change. Providers: `ELEVENLABS_API_KEY` and `ANTHROPIC_API_KEY`, optional: without
one the server starts and its relay routes answer `upstream_unavailable`; `ELEVENLABS_BASE_URL` and
`ANTHROPIC_BASE_URL` default to the real APIs. Payments: `STRIPE_API_KEY` and `STRIPE_WEBHOOK_SECRET`, optional too
(without them the app shows no offer), prepared by `deploy/stripe-setup.sh`; with them the server does not start while
`SOUFFLE_ADMIN_EMAILS` names nobody, since every alert about money owed would be lost; prices are found by lookup key (`souffle_month`,
`souffle_year`, `souffle_lifetime`). Stripe's own settings (portal without its cancel button, retries, disputes) are made by hand: « Payments » in `deploy/RUNNING.md`.

## Sensitive paths (tests mandatory, see `.claude/socle.json`)

`src/auth/**`, `src/relay/**`, `src/usage/**`, `src/admin/**`, `src/billing/**`, `migrations/**`.
