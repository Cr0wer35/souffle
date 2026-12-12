# Souffle API (`souffle-api`)

Rust (pinned by `/rust-toolchain.toml`), axum 0.8, sqlx 0.9 on PostgreSQL 17, tokio. Accounts, sign-in by e-mail
link, sessions; later the relay to ElevenLabs and Anthropic, and usage.

## Layout

| Path | What |
|---|---|
| `src/main.rs` | Wiring only: config, pool, migrations, mailer, router, serve |
| `src/config.rs` | Environment; secrets from `NAME` or the file named by `NAME_FILE` |
| `src/http/` | Router, the `{code, message}` error with its closed list of codes, `X-Souffle-Version` gate, client IP |
| `src/auth/` | `magic_link.rs` (sign-in rules), `session.rs` (opaque sessions, `SignedIn` extractor), `account.rs`, `rate_limit.rs`, `routes.rs`, `open_page.rs` (`/auth/open`) |
| `src/email/` | `Mailer` trait, `brevo.rs`, `console.rs`, `sign_in.rs` and `templates/` (the French e-mail) |
| `src/db/` | Pool and migrator |
| `migrations/` | sqlx migrations, append-only |
| `.sqlx/` | Offline query data, committed: the Docker image builds without a database |
| `deploy/` | `Dockerfile` (cargo-chef), `compose.yaml` (api + postgres), `Caddyfile` |

Dependencies go `http → auth → db`, `auth → email` through the trait. Nothing points back to `http`: `auth` returns
`AuthError`, and `http::error` maps it to a code.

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

## Rules

- Logs never hold an e-mail body, a token, a code or text relayed for formatting. The request span records method and
  path only, never the query (`/auth/open?token=…`). Brevo errors keep the status only.
- Only SHA-256 hashes of tokens and codes are stored. Sign-in answers are the same whether the address has an account.
- Migrations are additive and fixed forward: never edit a released one. The migrator ignores migrations it does not
  know, so the previous image starts on a newer schema (`db::tests`). A Rust type reading a column added later must
  accept values it does not know (`plan` is text, not an enum).
- `/v1` stays readable by old builds: a new field is optional, a removed one keeps being sent until
  `SOUFFLE_MIN_APP_VERSION` moves past the builds that need it.
- No secret in the repo: Brevo key, database URL and passwords come from the environment or `_FILE`.
- `SOUFFLE_MAILER=console` is for local runs only: it prints live sign-in links on stdout.
- `SOUFFLE_TRUST_FORWARDED_FOR=true` only behind Caddy, which appends the client IP to `X-Forwarded-For`.

## Configuration

`DATABASE_URL`, `SOUFFLE_MAILER` (`console` or `brevo`) are required. `brevo` also needs `BREVO_API_KEY` (or
`_FILE`) and `SOUFFLE_MAIL_FROM`; `SOUFFLE_MAIL_FROM_NAME` defaults to Souffle. Defaults: `SOUFFLE_BIND`
`0.0.0.0:8080`, `SOUFFLE_PUBLIC_URL` `http://localhost:8080`, `SOUFFLE_MIN_APP_VERSION` `0.1.0`,
`SOUFFLE_LINKS_PER_EMAIL_PER_HOUR` 5, `SOUFFLE_LINKS_PER_IP_PER_HOUR` 20.

## Sensitive paths (tests mandatory, see `.claude/socle.json`)

`src/auth/**`, `src/relay/**`, `src/usage/**`, `migrations/**`.
