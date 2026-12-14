# Souffle API (`souffle-api`)

Rust (pinned by `/rust-toolchain.toml`), axum 0.8, sqlx 0.9 on PostgreSQL 17, tokio. Accounts, sign-in by e-mail
link, sessions, the relay to ElevenLabs and Anthropic paid with Souffle's keys, and usage counts.

## Layout

| Path | What |
|---|---|
| `src/main.rs` | Wiring only: config, pool, migrations, mailer, router, serve |
| `src/config.rs` | Environment; secrets from `NAME` or the file named by `NAME_FILE` |
| `src/http/` | Router, `/health`, the `{code, message}` error with its closed list of codes, `X-Souffle-Version` gate, client IP, `request_log.rs` |
| `src/auth/` | `magic_link.rs` (sign-in rules), `session.rs` (opaque sessions, `SignedIn` extractor), `account.rs`, `rate_limit.rs`, `routes.rs`, `open_page.rs` (`/auth/open`) |
| `src/relay/` | `elevenlabs.rs` (single-use transcription tokens), `allowlist.rs` and `anthropic.rs` (`/v1/messages`), `streaming.rs` (an answer passed on as it is written, read to its end even when the app leaves), `answer_usage.rs` (its tokens, the cache counted at its price), `routes.rs` |
| `src/usage/` | `record.rs` (one `usage_events` row per relayed call, numbers only), `today.rs` (today's usage, Europe/Paris day), `quota.rs` (pure: trial and daily allowances) |
| `src/email/` | `Mailer` trait, `brevo.rs`, `console.rs`, `sign_in.rs` and `templates/` (the French e-mail) |
| `src/db/` | Pool and migrator |
| `migrations/` | sqlx migrations, append-only |
| `.sqlx/` | Offline query data, committed: the Docker image builds without a database |
| `deploy/` | `Dockerfile` (cargo-chef), `compose.yaml` (api + postgres, local), `compose.vps.yaml` (adds Caddy and secrets as files), `Caddyfile`, `backup.sh`, `restore-check.sh`, `restore.sh`, `test.sh`, `README.md` (runbook) |

Dependencies go `http → relay → auth → db`, `relay → usage`, `auth → email` through the trait. Nothing points back
to `http`: `auth` returns `AuthError` and `relay` returns `RelayError`; `http::error` maps them to a code.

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
- After changing anything in `deploy/*.sh` or the compose files: `deploy/test.sh` (backup, retention, off-VPS copy,
  restore, on a throwaway stack).

## Rules

- One log line per request: method, route, status, duration, account id (`http::request_log`). Never a body, a query
  string (`/auth/open?token=…`), an e-mail, a token, a code or relayed text; provider errors keep their status only.
  `http::tests::logs` asserts it at TRACE level.
- Only SHA-256 hashes of tokens and codes are stored. Sign-in answers are the same whether the address has an account.
- Migrations are additive and fixed forward: never edit a released one. The migrator ignores migrations it does not
  know, so the previous image starts on a newer schema (`db::tests`). A Rust type reading a column added later must
  accept values it does not know (`plan` is text, not an enum).
- `/v1` stays readable by old builds: a new field is optional, a removed one keeps being sent until
  `SOUFFLE_MIN_APP_VERSION` moves past the builds that need it.
- No secret in the repo: Brevo key, database URL and passwords come from the environment or `_FILE`.
- `SOUFFLE_MAILER=console` is for local runs only: it prints live sign-in links on stdout.
- The relay never passes a provider's 401, 403 or 429 through: an upstream 400, 404, 413 or 422 is `invalid_request`,
  anything else `upstream_unavailable`, without the provider's body. Tests point `ELEVENLABS_BASE_URL` and `ANTHROPIC_BASE_URL` at a
  local fake (`http::tests::upstream`) that checks what leaves.
- Quotas count only `usage_events` rows with status `ok`; a token not reported yet counts in full. The day is the
  Europe/Paris calendar day, computed by Postgres. Plans: `trial` (daily allowances until `trial_ends_at`), `paid` and
  unknown plans (daily allowances), `expired` (`trial_over`), `friend` (no limit, set by hand:
  `UPDATE accounts SET plan = 'friend' WHERE email = '…'`).
- Sessions end after 90 days without use; `last_seen_at` is written at most once an hour.
- `GET /v1/admin/stats?from&to` answers a signed-in account listed in `SOUFFLE_ADMIN_EMAILS` (`forbidden`
  otherwise): numbers only, never an e-mail. Expired sign-in tokens are purged daily, a day after they expire.
- `SOUFFLE_TRUST_FORWARDED_FOR=true` only behind Caddy, which sets `X-Forwarded-For` to the real client IP and drops a
  forged one.

## Configuration

`DATABASE_URL`, `SOUFFLE_MAILER` (`console` or `brevo`) are required. `brevo` also needs `BREVO_API_KEY` (or
`_FILE`) and `SOUFFLE_MAIL_FROM`; `SOUFFLE_MAIL_FROM_NAME` defaults to Souffle. Defaults: `SOUFFLE_BIND`
`0.0.0.0:8080`, `SOUFFLE_PUBLIC_URL` `http://localhost:8080`, `SOUFFLE_MIN_APP_VERSION` `0.1.0`,
`SOUFFLE_LINKS_PER_EMAIL_PER_HOUR` 5, `SOUFFLE_LINKS_PER_IP_PER_HOUR` 20. Providers: `ELEVENLABS_API_KEY` and
`ANTHROPIC_API_KEY` (or `_FILE`), optional: without one the server starts and its relay routes answer
`upstream_unavailable`; `ELEVENLABS_BASE_URL` and `ANTHROPIC_BASE_URL` default to the real APIs. Daily allowances (trial and `paid`):
`SOUFFLE_DAILY_DICTATION_MINUTES` 60, `SOUFFLE_DAILY_MEETING_MINUTES` 180 (per meeting stream),
`SOUFFLE_DAILY_TEXT_MICRODOLLARS` 500000 (text at Anthropic's price), `SOUFFLE_DAILY_TRANSCRIPTION_TOKENS` 300,
`SOUFFLE_ACTIVE_MEETING_TOKENS` 3; a restart applies them, `GET /v1/me` shows them to the app. Admin:
`SOUFFLE_ADMIN_EMAILS` (comma-separated; empty, nobody is an admin), `SOUFFLE_EUR_PER_USD` 0.86 for the estimated
cost of `/v1/admin/stats`.

## Sensitive paths (tests mandatory, see `.claude/socle.json`)

`src/auth/**`, `src/relay/**`, `src/usage/**`, `migrations/**`.
