---
validated: yes (Mathis, 2026-12-12)
branch: feature/server
services: server, macos
track: full
---

# server: Souffle works without any API key, with an account and a 15-day trial

## Context
Today every user pastes their own ElevenLabs and Anthropic keys in the onboarding. Most people have neither, so
nobody outside Mathis can try Souffle (Mathis, 2026-12-12: « on demande une clé API, et la personne n'en a pas
forcément »). This chantier creates Souffle's own API in `server/` (reserved in AGENTS.md): accounts by e-mail link,
transcription and formatting paid with Souffle's keys, a 15-day trial with fair-use quotas, and the onboarding rebuilt
around signing in (it also fills its three gaps: no guided start without keys, no choice of the dictation key, no end
screen). Ground: `tasks/server/explore.md`.

Cost per user and month, from Mathis's real day (111 dictations, 17.6 min of speech) and official prices
(ElevenLabs realtime 0.22 $/h; Haiku 5.5 0.10/0.50 $ per MTok; Opus 5.5 4/20 $): about 1 $ for normal dictation, 3 $
for heavy use, about 5 $ more for 10 h of Notetaker. A 15-day trial costs us under 1.50 $ per person.

## Decisions
- A Souffle server relays transcription and formatting with Souffle's keys; the app needs no key by default
  (Mathis, 2026-12-12).
- Written in Rust (Mathis, 2026-12-12): axum 0.8, sqlx 0.9 on PostgreSQL, tokio; Rust pinned by `rust-toolchain.toml`
  (sqlx 0.9 needs 1.94; the Mac has 1.84).
- Hosted on Mathis's personal OVH VPS, not Clever Cloud (Mathis, 2026-12-12): Docker Compose (api, postgres, Caddy for
  automatic TLS), nightly `pg_dump -Fc`.
- PostgreSQL; Brevo sends the e-mails, its data is hosted in the EU (Mathis, 2026-12-12, « reco »).
- Sign-in by e-mail link, complete (Mathis, 2026-12-12). Written by hand: no mature Rust crate exists (explore.md).
  OWASP rules: 256-bit random tokens, stored only as SHA-256, single use, 15 min, same answer whether the e-mail is
  known or not, rate-limited per e-mail and per IP. Sessions are opaque tokens in the database (revoking = deleting a
  row), not JWT.
- 15-day trial, then a subscription; after the trial the user may bring their own keys instead, in advanced settings
  (Mathis, 2026-12-12). Payment (Stripe) is the next chantier, `billing`: this one ends with « essai terminé ».
- Phase order: server and sign-in, keyless dictation, onboarding, trial and quotas, deployment (Mathis, 2026-12-12).
- Admin statistics for us (Mathis, 2026-12-12): aggregate numbers in this chantier (phase 5); the back office screen
  is a later chantier.
- No Apple Developer account until there are real users (Mathis, 2026-12-12).
- Where data lives: the table below, as is; no card at the start of the trial; text relayed with the prompts kept in
  the app; Mathis's own account on plan `friend` (no limit, keys kept as long as he wants); phase 1 starts now,
  phase 2 after the live-correction and notetaker PRs are merged (Mathis, 2026-12-12, « reco »).
- Trial limits per day and per person: 60 min of dictation audio, 3 h of meetings, as configuration (Mathis,
  2026-12-12).
- The ten architect findings are applied (Mathis, 2026-12-12), written in the phases below:
  - Rollback is fix-forward; the dump is for disaster recovery only.
  - Quotas count audio seconds reported by the app after each socket, capped by what the token allowed; a token never
    reported counts in full after 15 min. Trust boundary: the app reports, the server caps. Also at most N active
    tokens per account and per day.
  - The session has its own accessor in the keychain bundle, outside `Credentials.Key`: `isComplete` keeps meaning
    « two own keys » until phase 3.
  - One `SouffleAPIRequest` / `SouffleAPIError` in Core for every call to our server; the server never passes an
    upstream 401, 403 or 429 through as is; our codes: `signed_out`, `trial_over`, `daily_limit_reached`,
    `upgrade_required`, `rate_limited`, `upstream_unavailable`, `invalid_request`.
  - Every call carries `X-Souffle-Version`; the server answers `upgrade_required` below a minimum version kept in
    configuration (no auto-update exists, so `/v1` must stay readable by old builds).
  - `DELETE /v1/me` deletes the account and its sessions; `usage_events.account_id` is `ON DELETE SET NULL` so admin
    totals survive (RGPD).
  - The notetaker adopts the shared `AnthropicClient` before phase 2 (already asked, 2026-12-12).
- Split (proposed by Claude, 2026-12-12): Stripe → chantier `billing`; back office → chantier `admin`; synchronisation
  between devices → chantier `sync`. This keeps this chantier at 5 phases that each ship.
- Account created on the first successful `POST /v1/auth/session`; `login_tokens` keyed by normalised e-mail, no FK;
  `DELETE /v1/me` also deletes that e-mail's pending tokens; the 202 of `POST /v1/auth/link` is identical and takes the
  same path in every case (Claude for Mathis, 2026-12-12).
- `invalid_code` and `internal` complete the closed list of error codes (Claude for Mathis, 2026-12-12).
- `X-Souffle-Version` is checked on `/v1/*` only: `/health` and `/auth/open` take no version; a missing or unreadable
  header answers `upgrade_required` (Claude for Mathis, 2026-12-12).
- Relay, as built in phase 2: an Anthropic 400, 404, 413 or 422 answers `invalid_request` (anything else
  `upstream_unavailable`); `fallbacks` accepts only `"default"`, so no other model can be reached through it; Caddy
  waits 155 s so the relay's 150 s time-out answers first with our code (Claude for Mathis, 2026-12-12).
- An Anthropic answer already paid for is returned even if its usage row cannot be written; the failure is logged as
  an error, without content (Claude for Mathis, 2026-12-12).
- Quotas, as built in phase 4 (Claude for Mathis, 2026-12-12):
  - Text is counted in micro-dollars at Anthropic's price (Haiku 0.10/0.50 $, Opus 4/20 $ per million tokens), 0.50 $
    a day by default; 60 min of dictation, 3 h per meeting stream (microphone and system audio each), 300 tokens and 3
    active meeting tokens a day. Worst case of one trial: 15 days × (0.22 $ of dictation + 2 × 0.66 $ of meetings +
    0.50 $ of text) = 15 × 2.04 $ ≈ 30 $.
  - `GET /v1/me` adds `trial_days_left` (null outside a trial), `today: {dictation_seconds, meeting_seconds,
    text_microdollars, resets_at}` and `limits: {dictation_seconds, meeting_seconds, text_microdollars}` (null for
    `friend`).
  - A token counts in full from the moment it is minted until its seconds are reported: tokens minted in parallel
    cannot exceed the day (decided under a lock on the account).
  - `trial_over` is 402; `daily_limit_reached` is 429 with `resets_at`; a 4th active meeting token is `rate_limited`.
    The French texts belong to the App task.
  - The allowances come from the configuration: changing them takes a restart of the API, no new app version.
- At most 2 `/v1/messages` calls in flight per account (in memory), a 3rd is `rate_limited`. Text is checked against
  the day's budget before a call, not reserved, so what remains past the budget is 2 calls at their maximum cost: Opus
  with 16 000 output tokens is 0.32 $, plus its input, bounded by the body limit of `/v1/messages`, 512 KB (lead for
  Mathis, 2026-12-12; the notes of a 3-hour meeting, about 30 000 words with the schema, weigh about 220 KB, tested).
  At about 4 bytes per token that is 130 000 tokens, 0.52 $: about 1.70 $ per account and day past the budget, 25 $
  over an abusive trial. Text crafted to cost one token per byte could reach 4.85 $ a day, 73 $ a trial
  (Claude for Mathis, 2026-12-12).
- Admin access is a signed-in session whose e-mail is in `SOUFFLE_ADMIN_EMAILS` (comma-separated, configuration),
  not a shared admin token: nothing new to leak or rotate, and an admin signs out like anyone (lead for Mathis,
  2026-12-12). A signed-in account that is not an admin gets `forbidden` (403), a code only this route uses: the
  app never calls it, and `signed_out` would wrongly tell it to sign in again (confirmed by the lead for Mathis, 2026-12-12).
- `/v1/admin/stats` reads only what exists: errors by code are the relay's statuses in `usage_events` (sign-in
  errors are stored nowhere); audio counts `seconds_reported`, or `seconds_allowed` while unreported, as the quotas
  do, so it is an upper bound; a deleted account leaves `accounts`, so "accounts created" can drop afterwards while
  its usage stays, without account. Cost: ElevenLabs 0.22 $/h, Anthropic at the quota prices, converted at
  `SOUFFLE_EUR_PER_USD` (Claude, 2026-12-12).
- Quota values validated: 60 min of dictation, 3 h of meetings per stream, 0.50 $ of text a day, 300 tokens a day, 3
  active meeting tokens; about 30 $ per trial in the worst case (Mathis, 2026-12-12).
- Brevo sends the e-mails to start. Sending stays behind the `Mailer` trait: moving later to a purely transactional
  service (Scaleway TEM, for instance) is one new file next to `email/brevo.rs` and its choice in the configuration
  (Mathis, 2026-12-12).
- Domain, free to start: the API on `api.souffle.mathis-fumel.fr`, the e-mails from `souffle.mathis-fumel.fr`; a
  dedicated domain is bought later. The app's base URL stays a single setting (`SouffleAPIRequest.releaseBaseURL`) and
  the old name stays served by Caddy while app versions call it (Mathis, 2026-12-12).
- Onboarding, as built in phase 3 (Claude, 2026-12-13): with both own keys and the two permissions it never opens,
  whether it was once finished or not. Once finished, it reopens only on what is missing (permission, access) and closes
  when that is repaired, without going through the new steps.
- Until phase 5 sets the real release address, `SouffleServer.isAvailable` is false in a published build: no Compte
  section, and the onboarding's first step asks for own keys. A `serverURL` default or the real address turns accounts on
  (merge review, 2026-12-13).
- The trial days are computed in the app from `trial_ends_at` with the server's rule: a menu-bar app stays open for
  days. `GET /v1/me` answers `{dictation_seconds, meeting_seconds, text_microdollars, resets_at}` under `today`, not the
  `{audio_seconds, tokens}` of phase 4's Interfaces line (Claude, 2026-12-13).
- App side of the relay, as built in phase 2 (Claude, 2026-12-13):
  - Own keys are used only when both are there; one key alone never mixes with the session.
  - Through the server, a dictation asks for its token once the press is confirmed and the field checked, not at the
    key press: every Globe tap or fn+arrow would use one of the day's 300 tokens and hold 600 s. Own keys still
    connect at the press.
  - The seconds reported are those of the audio sent, not of the connection, until the billing basis is measured.
  - A token is noted in the app's preferences as soon as it exists (its id and its seconds, never the token), updated
    every 30 s; unsent reports go before the next token and at launch, so a crash does not cost the day's allowance.
  - A dictation ends by itself 5 s before its token does, and what was said is pasted.
- Expired sign-in tokens are purged once a day when they expired more than a day ago: a link clicked a few hours
  late still answers `expired_link`, not `invalid_link` (Claude, 2026-12-12).

### Where data lives (analysis asked by Mathis, 2026-12-12)

| Data | Where | Why |
|---|---|---|
| Dictated texts, history, search index, recent searches | **Mac only** | The core of the privacy promise; no liability for storing what people say; works offline; free |
| Meetings: transcripts, notes, voice names | **Mac only** | Conversations of third parties (art. 226-1): we never want them on our disk |
| Dictionary, shortcuts, tones per app, live-correction word lists | **Mac** now, **server later** (chantier `sync`, opt-in) | Small and useful across devices (Windows app); not needed for a first beta |
| Progress (words, streak, badges) | **Mac** now, server later with `sync` | Counters only |
| Account: e-mail, creation date, trial end, plan | **Server** | Needed to sign in and to bill |
| Sessions and devices: device name, app version, last seen | **Server** | Revoke a lost Mac; know which versions are in use |
| Usage per user and per day: audio seconds, tokens in and out, request counts, errors by kind | **Server**, numbers only | Quotas, costs, admin statistics |
| Text sent for formatting and correction | **Transits** through the server to Anthropic, **never stored nor logged** | Our key must stay on the server |
| Audio | **Never** through the server: app → ElevenLabs with a single-use token | Latency, bandwidth, privacy |

Recommended: this table as is. Consequence: `docs/architecture.md` and the Confidentialité pane say « votre e-mail et
des compteurs d'usage sont sur nos serveurs ; vos dictées et vos réunions restent sur votre Mac ; le texte à mettre en
forme transite par notre serveur sans y être gardé ».

### Relay shape (Claude, 2026-12-12, for the architect to challenge)
- Transcription: `POST /v1/transcription/token` returns an ElevenLabs single-use token (`realtime_scribe`, expires in
  15 min, consumed on connection) with `max_session_duration_seconds` set to what the quota still allows (600 s at most
  for a dictation). One token per socket: meetings ask for one per reconnection.
- Text: `POST /v1/messages` forwards a Messages API body to Anthropic with our key, after an allowlist: model in
  {`claude-haiku-5-5`, `claude-opus-5-5`}, `max_tokens` capped, no tools, no images, `metadata.user_id` set to an
  opaque id. The prompts stay in the app (no coupling of server releases to prompt changes). The server reads `usage`
  from the answer for the quota. Abuse is bounded by the quota, not by the prompt.
- The app chooses per call: own keys if the user set them (advanced settings), otherwise the server with the session.

## Hypotheses
Accepted by Mathis as risks checked during the phases, each with its fallback (2026-12-12).
- ElevenLabs realtime transcription opens with a single-use token minted by our server (`POST
  /v1/single-use-token/realtime_scribe`, `token` query parameter, 15 min, single use; docs read 2026-12-12); proven
  live in phase 2 — validated (Mathis, 2026-12-12)
- The current query items (`keyterms`, `no_verbatim`, `diarize`, `commit_strategy`, `include_timestamps`) work with
  `?token=`; proven in phase 2; fallback: the token route returns the query items the server allows — validated
  (Mathis, 2026-12-12)
- `max_session_duration_seconds` closes the session at the given length; proven in phase 2 with a 20 s token;
  fallback: the quota relies on reported seconds and token counts only — validated (Mathis, 2026-12-12)
- Scribe realtime costs 0.22 $ per hour, billed per second (elevenlabs.io/pricing/api, read 2026-12-12) — validated
  (Mathis, 2026-12-12)
- The billing basis of a realtime session (connection time or audio sent) is measured in phase 2 (a 60 s socket with
  10 s of speech); fallback: dictation sockets close right after the commit, as today — validated (Mathis, 2026-12-12)
- Minting a token before each socket adds under 150 ms to the start of a dictation (`mint_ms` logged in phase 2);
  fallback: the app keeps one fresh token ahead, renewed before its 15 min — validated (Mathis, 2026-12-12)
- One ElevenLabs plan and one Anthropic tier hold the concurrent sockets and requests of the first testers (a meeting
  holds 2 sockets for hours); limits read and written in the runbook in phase 2; fallback: active tokens per account
  capped in phase 4 — validated (Mathis, 2026-12-12)
- A `souffle://` URL scheme in Info.plist opens the app signed « Souffle Dev » from Mail and Safari; proven in phase
  1; fallback: the 6-digit code — validated (Mathis, 2026-12-12)
- The OVH VPS hosts Docker Compose with ports 80 and 443 free; checked by Mathis at phase 5 — validated (Mathis,
  2026-12-12)

## Tried and failed

- **Waiting once for the old socket, then taking the second refusal as final** (d0ec915, 2026-12-13). Two restarts of a
  meeting within 4 s: the second request was refused because of the token the first had just received, and the meeting
  stopped on « Limite du jour atteinte ». Replaced by one rule: the requests of a meeting stream are served in order, and
  the limit is final only if none of our tokens counted when the request left nor when the refusal came back.

## Phases

### Phase 1: you create a Souffle account and sign in from the app with a link received by e-mail
Services: server, macos
Sensitive: yes
Structure:
- `server/` Cargo crate `souffle-api`: `src/main.rs` (wiring only), `config.rs` (env, `_FILE` secrets), `http/`
  (router, error type → JSON with a stable `code`, middleware), `auth/` (`magic_link.rs` tokens and rules, `session.rs`
  opaque sessions, `routes.rs`), `email/` (`brevo.rs` client behind a `Mailer` trait, `templates/`), `db/` (pool),
  `migrations/` (sqlx, append-only). Dependencies go `http → auth → db`, `auth → email` through the trait; nothing
  points back to `http`.
- `server/deploy/` (Dockerfile with cargo-chef, `compose.yaml` with api + postgres, `Caddyfile`), `server/AGENTS.md`.
- macos: `SouffleCore/Account/` (pure: request and response types, errors, sign-in URL parsing),
  `Sources/Souffle/Account/` (`AccountClient` HTTP, `AccountModel` observable state, sign-in view in Réglages).
  Session token stored in `APIKeyBundle` (same keychain item, no new prompt) with its own accessor, outside
  `Credentials.Key`: `Credentials.isComplete` and the legacy migration still loop over the two keys only.
  `SouffleCore/API/`: `SouffleAPIRequest` (base URL, `Authorization: Bearer`, `X-Souffle-Version`) and
  `SouffleAPIError` (decodes `{code}` once), used by every call to our server in this and later phases.
Interfaces:
- `POST /v1/auth/link` `{email, device_name}` → 202 always (same body whether the e-mail is known or not).
- The e-mail holds an https link `https://<api>/auth/open?token=…` (a page with « Ouvrir Souffle » that goes to
  `souffle://signin?token=…`) and the same sign-in as a 6-digit code, for a mail read on another device.
- `POST /v1/auth/session` `{token | email+code, device_name, app_version}` → `{session, account}`;
  `GET /v1/me` → `{email, trial_ends_at, plan}`; `DELETE /v1/session` signs out; all with `Authorization: Bearer`.
- `DELETE /v1/me` deletes the account and its sessions (RGPD).
- Every request carries `X-Souffle-Version`; below the configured minimum the answer is `upgrade_required`.
- Errors: `{code, message}` with `code` in a closed list (`invalid_link`, `expired_link`, `rate_limited`,
  `signed_out`, `upgrade_required`, `invalid_request`, …), mapped once in `SouffleAPIError` to French strings.
- Info.plist gains `CFBundleURLTypes` `souffle`; `AppDelegate` handles the open-URL event.
- [x] Add the `server` service to `.claude/socle.json` (test, ci, sensitive: `src/auth/**`, `src/relay/**`,
      `src/usage/**`, `migrations/**`), `rust-toolchain.toml`, and a `server` job in `.github/workflows/ci.yml`
      (fmt, clippy, `cargo sqlx prepare --check`, tests against a Postgres service).
- [x] Migrations: `accounts`, `login_tokens` (hash, purpose, expires, used_at), `sessions` (hash, device, last_seen),
      all `ON DELETE CASCADE` from `accounts`. The migrator ignores migrations it does not know, and a test proves
      the previous image starts on the newer schema (fix-forward rollback).
- [x] CI: a Linux job with a Postgres service and `DATABASE_URL`, apart from the macOS job.
- [x] Sign-in rules with tests first: expired, reused, wrong code, 5 wrong codes lock the token, rate limits.
- [x] Brevo mailer and the French e-mail (vouvoiement, typography), with a console mailer for local runs.
- [x] App: URL scheme, `AccountClient` on `SouffleAPIRequest`, Réglages › Compte (e-mail field, « Recevoir le lien »,
      code field, signed-in state, « Se déconnecter », « Supprimer mon compte » with confirmation).
States: sending: button busy; sent: « Un lien vient de partir vers … » and the code field; error: the French message
under the field; signed in: the e-mail and « Se déconnecter ».
Verification: `cd server && cargo test` passes (sign-in rules included); `SOUFFLE_API_PORT=18080
SOUFFLE_PUBLIC_URL=http://localhost:18080 docker compose -f server/deploy/compose.yaml up` then, in the app built against
`http://localhost:18080`, enter an e-mail, open the link printed by the console mailer: Réglages › Compte shows the
e-mail; signing out removes it, and the old session gets 401 on `GET /v1/me`. (Port 18080: 8080 is taken on Mathis's
Mac by another project's container; the compose default stays 8080.)
Out of scope: dictation still uses the keys; no trial logic yet (`trial_ends_at` is set at creation and only shown).

### Phase 2: signed in, you dictate without any API key
Services: server, macos
Sensitive: yes
Structure: `server/src/relay/` (`elevenlabs.rs` token minting, `anthropic.rs` forwarding, `allowlist.rs`, `error.rs`,
`routes.rs`, `tests.rs`); `server/src/usage/` (`mod.rs`, `record.rs`: one row per call, numbers only);
`server/src/http/request_log.rs` (the log line); `server/src/http/tests/` (`mod.rs` harness, `auth.rs`, `relay.rs`,
`logs.rs`, `upstream.rs` the fake provider). macos: a `ServiceAccess` choice in
Core (own keys or session), consumed by the transcriber and by the shared `AnthropicClient` (from the live-correction
branch; the notetaker must have adopted it first), which gains a server mode built on `SouffleAPIRequest`; no second
HTTP client.
Interfaces:
- `POST /v1/transcription/token` `{purpose: dictation|meeting_mic|meeting_system, token_id}` → `{token_id, token,
  expires_at, max_seconds}`; the app chooses `token_id` (a UUID) and notes it before the call, so that a token whose
  answer is lost can still be reported (changed after the review of 2026-12-13, to be confirmed by Mathis); an id already
  used → `invalid_request`; dictation: `max_seconds` 600; meetings: longer than a meeting (4 h) so the cap never forces a
  reconnection, and a reconnection after a cap is not counted as a failure by `ScribeLiveSession`. The app opens
  `wss://api.elevenlabs.io/v1/speech-to-text/realtime?token=…` with today's query items.
- `POST /v1/transcription/usage` `{token_id, seconds}` after each socket closes; the server keeps
  `min(seconds, max_seconds)`.
- `POST /v1/messages`: forwarded headers `anthropic-version` (set by the server, `2026-10-21`) and `anthropic-beta`
  (only `server-side-fallback-2026-07-01`); allowed top-level fields `model`, `max_tokens`, `system`, `messages`,
  `output_config` (`effort`, `format` of type `json_schema`), `thinking`, `fallbacks`, `metadata` (overwritten);
  `max_tokens` at most 8 000 for Haiku and 16 000 for Opus; anything else → `invalid_request`. The answer is
  Anthropic's body on success; on failure only our `{code}` (`upstream_unavailable` for an upstream 5xx or 429,
  `invalid_request` for a 400). The quota prices the `model` of the answer (fallbacks may change it). Relay and Caddy
  time-outs: 150 s (meeting notes wait up to 120 s).
- `usage_events` table: account (`ON DELETE SET NULL`), kind, model, seconds_allowed, seconds_reported,
  input_tokens, output_tokens, status, at.
- The app maps `SouffleAPIError` (`signed_out`, `daily_limit_reached`, `trial_over`, `upgrade_required`,
  `upstream_unavailable`) to French strings; the existing `TranscriptionError.quotaReached` stays the ElevenLabs
  account case for own keys.
- [x] Tests first: allowlist (model, max_tokens, tools refused), token minting refused without session, usage rows
      written without any text.
- [x] Server log policy: method, route, status, duration, account id; never a body (a test asserts it).
- [x] App: every call site (dictation, command mode, live correction, meetings, notes) asks `ServiceAccess`; own keys
      win when present. The app reports the seconds of each socket when it closes, before asking for the next token;
      a report that fails is kept on disk and sent again at the next launch (a token reported twice counts once).
- [ ] Measure: `relay_ms` on formatting (target under 80 ms from France) and `mint_ms` at dictation start (target
      under 150 ms); a 20 s token proves `max_session_duration_seconds`; one 60 s socket with 10 s of speech shows the
      billing basis; provider concurrency limits written in the runbook.
Verification: on a Mac with no keys and a signed-in account, 10 dictations paste formatted text; `usage_events` has
10 transcription and 10 formatting rows with tokens and no text; `grep` of the server logs finds none of the dictated
words; with the server stopped, the pill says « Serveur Souffle injoignable » in under 3 s.
Out of scope: quotas (counted, not enforced), the onboarding.
Precondition: the live-correction and notetaker PRs are merged, and the notetaker uses `AnthropicClient`.

### Phase 3: the onboarding asks for an e-mail instead of keys, then shows what Souffle can do
Services: macos
Sensitive: yes
Structure: `Sources/Souffle/Onboarding/Steps/` gains `SignInStep`, `KeyChoiceStep`, `DoneStep`; `KeysStep` moves to
Réglages › Avancé › « Utiliser mes propres clés ». `OnboardingModel.isNeeded` reads « signed in or own keys » through
one `ServiceAccess.isReady`, replacing the two meanings of `isComplete`.
Interfaces: `OnboardingModel.Step`: `signIn, microphone, accessibility, dictationKey, tryIt, done`; `Credentials`
unchanged except the session field from phase 1.
- [x] Sign-in step reusing the phase 1 view; key choice (fn or ⌥ droite) reusing `KeyChoice`, `SettingWarning` and
      `MacKeyboardConflicts`; end screen (⌘K, Plume, the daily goal) built from existing components.
- [x] Existing users with keys are never sent back to the onboarding.
- [x] Copy rewritten: what goes where (the table above), vouvoiement, no « hébergé en France ».
States: each step as today; sign-in step: sending, sent, code, error, done.
Verification: `defaults delete com.cr0wer35.souffle` and a keychain without the item, launch a test build: the
onboarding goes e-mail → link → micro → accessibilité → touche → essai → fin, and the first dictation works without
any key; on Mathis's Mac (keys present), the onboarding does not reopen. Renders `--render-screens` of each step
reviewed.
Out of scope: payment screens.

### Phase 4: 15 days of trial with fair-use limits, then « essai terminé » with your own keys as a way out
Services: server, macos
Sensitive: yes
Structure: `server/src/usage/quota.rs` (pure: allowance from plan, trial end and the day's usage), checked by the
relay before minting or forwarding; `server/src/usage/today.rs` (today's usage, Europe/Paris day, read by Postgres),
`server/src/usage/tests/`, `server/src/auth/tests/sessions.rs`, `server/src/http/tests/quota.rs`. macos: trial banner in Accueil, trial state in Réglages › Compte, an « Essai
terminé » sheet.
Interfaces: `GET /v1/me` gains `{trial_days_left, today: {audio_seconds, tokens}, limits}`; relay answers
`{code: trial_over}` or `{code: daily_limit_reached, resets_at}`; plans in the database: `trial`, `expired`, `paid` (set by
`billing` later), `friend` (set by hand, no limit).
- [x] Tests first: day boundaries in Europe/Paris, trial end exactly at 15 days, minted `max_seconds` never above the
      remaining allowance, reported seconds capped by the allowed ones, an unreported token counted in full after 15
      min, at most 300 tokens a day and 3 active meeting tokens per account, Opus counted at its price.
- [x] Limits as configuration, not code (recommended values in Open questions). Quotas count only `usage_events`
      rows with `status = 'ok'`: refusals and provider failures are recorded, never counted (Claude for Mathis,
      2026-12-12).
- [x] Sessions expire after 90 days without use (sliding), checked on each request; `last_seen` updated at most once
      an hour.
- [ ] App: « Il vous reste N jours d'essai », quota message in the pill, « Essai terminé » with two exits: « Être
      prévenu de l'abonnement » (records the wish) and « Utiliser mes propres clés ». (2026-12-13: done except « Être
      prévenu de l'abonnement », left out because the server has no route to record the wish.)
Verification: `cargo test` covers the rules; with an account whose `trial_ends_at` is set to yesterday by SQL, a
dictation shows « Essai terminé » and nothing reaches ElevenLabs or Anthropic (usage_events shows the refusal); with
own keys added, dictation works again.
Out of scope: taking payment (chantier `billing`).

### Phase 5: the server runs on the VPS, backed up every night, with numbers for us
Services: server
Sensitive: yes
Structure: `server/deploy/` (compose with Caddy, `backup.sh`, `README.md` runbook), `server/src/admin/` (`stats.rs`
read-only aggregates, for a signed-in account whose e-mail is in `SOUFFLE_ADMIN_EMAILS`).
Interfaces: `GET /v1/admin/stats?from&to` (Europe/Paris days, both included) → accounts created, active per day,
trials started and ended, audio hours and tokens per day, estimated cost in €, errors by code; numbers only, never an
e-mail. Without a session `signed_out`; signed in but not an admin `forbidden` (403).
- [x] Runbook: first deploy, update (pull, `compose up -d`, migrations at start), restore from a dump (tested once).
- [ ] Backups: nightly `pg_dump -Fc` kept 14 days on the VPS and copied off the VPS (target chosen by Mathis).
- [ ] Spend caps set at the providers: Anthropic workspace limit, ElevenLabs alert; documented in the runbook.
- [ ] App: `SouffleAPIRequest.releaseBaseURL` goes from `https://api.souffle.invalid` to
      `https://api.souffle.mathis-fumel.fr` in this phase, not before; it stays the app's only base URL setting.
- [ ] DNS: A/AAAA for `api.souffle.mathis-fumel.fr`; SPF, DKIM and DMARC for Brevo on `souffle.mathis-fumel.fr`
      (records listed in the runbook).
- [x] Purge of expired `login_tokens` (daily).
Verification: `curl https://api.souffle.mathis-fumel.fr/health` answers 200 with a valid certificate; a dictation from Mathis's Mac with
no keys works through the VPS; a restore of last night's dump into a scratch database gives the same account count;
`/v1/admin/stats` refuses a session that is not an admin's and answers Mathis's.
Out of scope: the back office screen (chantier `admin`), alerts and monitoring beyond the logs.

## Out of scope
- Payment and invoices: chantier `billing` (Stripe Checkout with `trial_period_days`, webhooks, customer portal, EU VAT).
- Back office screen: chantier `admin`.
- Sync of dictionary, shortcuts, progress between devices: chantier `sync`.
- Windows app, public site: later, on this API.
- Developer ID, notarisation, Sign in with Apple: with real users.

## Rollback
Each phase keeps own keys working: a failing server sends users back to « Utiliser mes propres clés ». Server
migrations are additive and fixed forward: a bad migration is corrected by a new one, and the previous image still
starts on the newer schema (tested in phase 1), so `compose up` on the previous image tag rolls back the code. The
nightly dump is for disaster recovery only (it loses what happened since). Signing out deletes only the session row.

## Open questions
- VPS details (OS, RAM, IPv6, what already runs), off-VPS backup target: needed at phase 5 (Mathis).
- E-mail aliases give endless trials: a per-device limit is left to chantier `billing` (noted by the architect).
- `SOUFFLE_EUR_PER_USD` defaults to 0.86, a rate Claude did not check: Mathis sets the current one in the VPS `.env`.
- Deployment, as prepared before the first install (Claude, 2026-12-13, for Mathis to confirm):
  - The VPS adds `compose.vps.yaml` to `compose.yaml` (through `COMPOSE_FILE` in `.env`), instead of a profile: every
    secret, the database password included, is a file mounted only where it is read, and the api port is not published.
  - The off-VPS copy goes through `rclone`, so the target (`SOUFFLE_BACKUP_REMOTE`) can be any storage; no default, a
    warning at every run until it is set.
  - A restore renames the live database instead of dropping it.
  - The runbook starts with an A record only, where phase 5 says A/AAAA: by default Docker shows every IPv6 visitor
    under one address, so one per-IP sign-in limit for all (known Docker behaviour, not reproduced here).
