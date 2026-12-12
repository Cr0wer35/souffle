---
validated: no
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
- Split (proposed by Claude, 2026-12-12): Stripe → chantier `billing`; back office → chantier `admin`; synchronisation
  between devices → chantier `sync`. This keeps this chantier at 5 phases that each ship.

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
- ElevenLabs realtime transcription can be opened with a single-use token minted by our server, so audio goes straight
  to ElevenLabs: `POST /v1/single-use-token/realtime_scribe`, passed as `token` query parameter, 15 min, single use
  (https://elevenlabs.io/docs/api-reference/tokens/create, read 2026-12-12) — validated by documentation (Claude,
  2026-12-12); proven live in phase 2.
- Scribe realtime costs 0.22 $ per hour, billed per second (https://elevenlabs.io/pricing/api, read 2026-12-12) —
  validated by documentation (Claude, 2026-12-12).
- Whether ElevenLabs bills a realtime session on connection time or audio sent is not documented — to validate
  (phase 2: one 60 s session with 10 s of speech, read the usage the next hour).
- A `souffle://` URL scheme declared in Info.plist opens the app signed « Souffle Dev » from Mail and Safari, without
  notarisation — to validate (phase 1, on Mathis's Mac).
- The OVH VPS can host Docker Compose with ports 80 and 443 free — to validate (Mathis, phase 5).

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
  Session token stored as a third field of `APIKeyBundle` (same keychain item, no new prompt).
Interfaces:
- `POST /v1/auth/link` `{email, device_name}` → 202 always (same body whether the e-mail is known or not).
- The e-mail holds an https link `https://<api>/auth/open?token=…` (a page with « Ouvrir Souffle » that goes to
  `souffle://signin?token=…`) and the same sign-in as a 6-digit code, for a mail read on another device.
- `POST /v1/auth/session` `{token | email+code, device_name, app_version}` → `{session, account}`;
  `GET /v1/me` → `{email, trial_ends_at, plan}`; `DELETE /v1/session` signs out; all with `Authorization: Bearer`.
- Errors: `{code, message}` with `code` in a closed list (`invalid_link`, `expired_link`, `rate_limited`,
  `unauthorized`, …), mapped once in `SouffleCore/Account/AccountError.swift` to French strings.
- Info.plist gains `CFBundleURLTypes` `souffle`; `AppDelegate` handles the open-URL event.
- [ ] Add the `server` service to `.claude/socle.json` (test, ci, sensitive: `src/auth/**`, `src/relay/**`,
      `src/usage/**`, `migrations/**`), `rust-toolchain.toml`, and a `server` job in `.github/workflows/ci.yml`
      (fmt, clippy, `cargo sqlx prepare --check`, tests against a Postgres service).
- [ ] Migrations: `accounts`, `login_tokens` (hash, purpose, expires, used_at), `sessions` (hash, device, last_seen).
- [ ] Sign-in rules with tests first: expired, reused, wrong code, 5 wrong codes lock the token, rate limits.
- [ ] Brevo mailer and the French e-mail (vouvoiement, typography), with a console mailer for local runs.
- [ ] App: URL scheme, `AccountClient`, Réglages › Compte (e-mail field, « Recevoir le lien », code field, signed-in
      state, « Se déconnecter »).
States: sending: button busy; sent: « Un lien vient de partir vers … » and the code field; error: the French message
under the field; signed in: the e-mail and « Se déconnecter ».
Verification: `cd server && cargo test` passes (sign-in rules included); `docker compose -f server/deploy/compose.yaml
up` then, in the app built against `http://localhost:8080`, enter an e-mail, open the link printed by the console
mailer: Réglages › Compte shows the e-mail; signing out removes it, and the old session gets 401 on `GET /v1/me`.
Out of scope: dictation still uses the keys; no trial logic yet (`trial_ends_at` is set at creation and only shown).

### Phase 2: signed in, you dictate without any API key
Services: server, macos
Sensitive: yes
Structure: `server/src/relay/` (`elevenlabs.rs` token minting, `anthropic.rs` forwarding with the allowlist,
`routes.rs`); `server/src/usage/` (`record.rs`: one row per call, numbers only). macos: a `ServiceAccess` choice in
Core (own keys or session), consumed by the transcriber and by the shared Anthropic client of the live-correction
branch (`AnthropicClient`), which gains a server mode; no second HTTP client.
Interfaces:
- `POST /v1/transcription/token` `{purpose: dictation|meeting_mic|meeting_system}` → `{token, expires_at,
  max_seconds}`; the app opens `wss://api.elevenlabs.io/v1/speech-to-text/realtime?token=…` with today's query items.
- `POST /v1/messages` with a Messages API body → Anthropic's answer unchanged, or `{code}` (`model_not_allowed`,
  `too_large`, `quota_reached`, `upstream_error`).
- `usage_events` table: account, kind, model, audio_seconds_allowed, input_tokens, output_tokens, status, at.
- `TranscriptionError` and the Anthropic errors gain `signedOut` and `quotaReached` with French strings.
- [ ] Tests first: allowlist (model, max_tokens, tools refused), token minting refused without session, usage rows
      written without any text.
- [ ] Server log policy: method, route, status, duration, account id; never a body (a test asserts it).
- [ ] App: every call site (dictation, command mode, live correction, meetings, notes) asks `ServiceAccess`; own keys
      win when present.
- [ ] Measure: latency added by the relay on formatting (log `relay_ms`), target under 80 ms from France.
Verification: on a Mac with no keys and a signed-in account, 10 dictations paste formatted text; `usage_events` has
10 transcription and 10 formatting rows with tokens and no text; `grep` of the server logs finds none of the dictated
words; with the server stopped, the pill says « Serveur Souffle injoignable » in under 3 s.
Out of scope: quotas (counted, not enforced), the onboarding.

### Phase 3: the onboarding asks for an e-mail instead of keys, then shows what Souffle can do
Services: macos
Sensitive: yes
Structure: `Sources/Souffle/Onboarding/Steps/` gains `SignInStep`, `KeyChoiceStep`, `DoneStep`; `KeysStep` moves to
Réglages › Avancé › « Utiliser mes propres clés ». `OnboardingModel.isNeeded` reads « signed in or own keys » through
one `ServiceAccess.isReady`, replacing the two meanings of `isComplete`.
Interfaces: `OnboardingModel.Step`: `signIn, microphone, accessibility, dictationKey, tryIt, done`; `Credentials`
unchanged except the session field from phase 1.
- [ ] Sign-in step reusing the phase 1 view; key choice (fn or ⌥ droite) with the fn/emoji conflict warning; end
      screen (⌘K, Plume, the daily goal) built from existing components.
- [ ] Existing users with keys are never sent back to the onboarding.
- [ ] Copy rewritten: what goes where (the table above), vouvoiement, no « hébergé en France ».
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
relay before minting or forwarding. macos: trial banner in Accueil, trial state in Réglages › Compte, an « Essai
terminé » sheet.
Interfaces: `GET /v1/me` gains `{trial_days_left, today: {audio_seconds, tokens}, limits}`; relay answers
`{code: trial_over}` or `{code: quota_reached, resets_at}`; plans in the database: `trial`, `expired`, `paid` (set by
`billing` later), `friend` (set by hand, no limit).
- [ ] Tests first: day boundaries in Europe/Paris, trial end exactly at 15 days, minted `max_seconds` never above the
      remaining allowance, Opus counted at its price.
- [ ] Limits as configuration, not code (recommended values in Open questions).
- [ ] App: « Il vous reste N jours d'essai », quota message in the pill, « Essai terminé » with two exits: « Être
      prévenu de l'abonnement » (records the wish) and « Utiliser mes propres clés ».
Verification: `cargo test` covers the rules; with an account whose `trial_ends_at` is set to yesterday by SQL, a
dictation shows « Essai terminé » and nothing reaches ElevenLabs or Anthropic (usage_events shows the refusal); with
own keys added, dictation works again.
Out of scope: taking payment (chantier `billing`).

### Phase 5: the server runs on the VPS, backed up every night, with numbers for us
Services: server
Sensitive: yes
Structure: `server/deploy/` (compose with Caddy, `backup.sh`, `README.md` runbook), `server/src/admin/` (`stats.rs`
read-only aggregates, behind an admin token in the environment).
Interfaces: `GET /v1/admin/stats?from&to` → accounts created, active per day, trials started and ended, audio hours
and tokens per day, estimated cost in €, errors by code; no e-mail in the answer except a count.
- [ ] Runbook: first deploy, update (pull, `compose up -d`, migrations at start), restore from a dump (tested once).
- [ ] Backups: nightly `pg_dump -Fc` kept 14 days on the VPS and copied off the VPS (target chosen by Mathis).
- [ ] Spend caps set at the providers: Anthropic workspace limit, ElevenLabs alert; documented in the runbook.
- [ ] The app's server URL becomes `https://<domain>` in release builds.
Verification: `curl https://<domain>/health` answers 200 with a valid certificate; a dictation from Mathis's Mac with
no keys works through the VPS; a restore of last night's dump into a scratch database gives the same account count;
`/v1/admin/stats` refuses without the admin token and answers with it.
Out of scope: the back office screen (chantier `admin`), alerts and monitoring beyond the logs.

## Out of scope
- Payment and invoices: chantier `billing` (Stripe Checkout with `trial_period_days`, webhooks, customer portal, EU VAT).
- Back office screen: chantier `admin`.
- Sync of dictionary, shortcuts, progress between devices: chantier `sync`.
- Windows app, public site: later, on this API.
- Developer ID, notarisation, Sign in with Apple: with real users.

## Rollback
Each phase keeps own keys working: removing the server URL or a failing server sends users back to « Utiliser mes
propres clés ». Server migrations are additive; a bad deploy is rolled back by `compose up` on the previous image tag;
the database is restored from the nightly dump. Signing out deletes only the session row.

## Open questions
- Where data lives: the table above — recommended: as is (Mathis).
- Card at the start of the trial — recommended: no card (Stripe allows it with `payment_method_collection=if_required`);
  fewer people drop out, and the trial costs us under 1.50 $ (Mathis).
- Fair-use limits during the trial — recommended: 60 min of dictation audio a day, 3 h of meetings a day, Opus notes
  only for meetings; about 3 × Mathis's heaviest day, under 10 $ worst case per trial (Mathis).
- Text relay shape: generic `/v1/messages` with an allowlist, prompts in the app — recommended: yes; the alternative
  (prompts on the server) protects our key better but couples every prompt change to a server release (Mathis).
- Mathis's own account — recommended: plan `friend`, no limit; you keep your keys as long as you want (Mathis).
- Domain for the API and the e-mails, VPS details (OS, RAM, what already runs), off-VPS backup target — needed at
  phase 5, not before (Mathis).
- Start the code after the live-correction and notetaker PRs are merged — recommended: yes, phase 1 can start now
  (server side and Réglages › Compte touch neither), phase 2 waits for both (it changes their network code) (Mathis).
