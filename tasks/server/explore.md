# Exploration: server

Date: 2026-12-12 · Services: macos (code), server (does not exist yet: ecosystem and providers) · Files read: 38 in
the app, plus official docs of ElevenLabs, Anthropic, Brevo, Stripe and the Rust crates (links below)

## Where it lives

macos (paths under `apps/macos/`, state of `main` at 7bd41f2):
- ElevenLabs, one call site: `Sources/Souffle/Dictation/Transcription/ElevenLabsTranscriber.swift:77-96` builds
  `wss://api.elevenlabs.io/v1/speech-to-text/realtime` (model `scribe_v3_live`, `pcm_16000`, `keyterms`), key in the
  `xi-api-key` header (`:94`). Built in `Dictation/DictationSession.swift:65-70`. One socket per dictation, no retry.
- On the notetaker branch, the request moves to `SouffleCore/Notetaker/ElevenLabsRequest.swift` and meetings open two
  sockets (mic, system) with up to 5 reconnections each (`Meetings/Transcription/ScribeLiveSession.swift:15,103`).
- Anthropic, one sender on main: `Dictation/Formatting/ClaudeFormatter.swift:54-87`, request pieces in
  `SouffleCore/AnthropicRequest.swift` (URL, `x-api-key`, version, body). Models `claude-haiku-5-5` and
  `claude-opus-5-5` (`SouffleCore/FormattingModel.swift:4-6`). Non-streaming, 30 s timeout.
- On the live-correction branch, a shared `Sources/Souffle/System/AnthropicClient.swift` replaces `send`, with
  `AnthropicError` in Core; live correction calls it with a 5 s timeout (`LiveCorrection/LiveCorrector.swift`).
- Keys: `Sources/Souffle/System/Credentials.swift`, one keychain item `com.cr0wer35.souffle` / `api-keys` holding the
  JSON `APIKeyBundle`. `Credentials.isComplete` = both keys present (`:26`).
- Onboarding: `Sources/Souffle/Onboarding/`, steps `microphone, accessibility, keys, tryIt`
  (`OnboardingModel.swift:11-12`); `isNeeded` at `:60-65`; the keys step is `Steps/KeysStep.swift`.
- Local data: `~/Library/Application Support/Souffle/souffle.db` (dictations with text, meetings with segments and
  notes, FTS indexes, `deleted_*` tables and `updated_at_ms` prepared for sync, `SouffleStorage/Schema.swift`),
  `progress.json` (counters and app names, no text), UserDefaults (dictionary, snippets, tones, recent searches,
  live-correction lists).

server: nothing yet. `server/` is reserved in `AGENTS.md`; `docs/roadmap.md:93` plans "Rust (Axum), PostgreSQL,
accounts, roles, billing, key relay, sync of dictionary, snippets, history and meetings".

## What depends on it

- `Credentials.isComplete` gates three things at once: dictation start (`DictationSession.swift:43`), the onboarding
  (`OnboardingModel.isNeeded`, which reopens the onboarding whenever a key or a permission is missing), and the menu
  item « Terminer la configuration… » (`AppDelegate.swift:141`). Signing in instead of keys changes all three.
- Errors reach the pill through `error.localizedDescription` (`DictationController.swift:212`): any new failure
  (signed out, trial over, quota) must be a typed French error, or the pill shows raw system text.
- `ElevenLabsTranscriber` is created directly in `DictationSession` (the `StreamingTranscriber` protocol exists but
  is not injected); `ClaudeFormatter` is created inside `DictationPipeline.formatter` (`:101`): no formatter seam.
- Three branches touch the same network code: main (`ClaudeFormatter.send`), live correction (`AnthropicClient`),
  notetaker (`ElevenLabsRequest`, and its own Anthropic client, now asked to adopt `AnthropicClient`). The server
  chantier must start after both are merged, or rebase on them.
- The privacy copy states the data flow (`KeysStep.swift:10`, `docs/architecture.md:12`, Confidentialité pane):
  routing text through our server changes what it must say.

## Constraints

- AGENTS.md rules: no keyboard interception on the main thread, nothing from password fields, no dictated content in
  logs, nothing between paste and check mark, claims stay true (never « hébergé en France » while ElevenLabs and
  Anthropic are used).
- Latency: dictation formatting targets under 0.4 s after release; a relay adds one hop. Audio must not go through
  the VPS.
- Signing: no Developer ID for now. No App Sandbox, no `network.client` entitlement needed today.
- Keychain: one item, one macOS prompt per build (`Credentials.swift:7-9`); a session token must not add a prompt.
- `souffle.db` migrations are append-only (`Schema.swift:8`).
- `docs/architecture.md:12`: "Never the user's name, e-mail or app list. No telemetry by default." An account
  necessarily holds an e-mail: that sentence changes.

## Known traps

- No custom URL scheme exists (`Resources/Info.plist`, no `CFBundleURLTypes`, no `application(_:open:)`): a magic
  link cannot reopen the app until one is added.
- An ElevenLabs single-use token is consumed on use and expires 15 min after issue
  ([docs](https://elevenlabs.io/docs/api-reference/tokens/create)): one token per socket, so a meeting that
  reconnects 5 times needs 5 tokens, and a token cannot be minted ahead and kept.
- ElevenLabs tokens carry no user id, and usage per user is not readable from ElevenLabs: attribution must be kept by
  our server (who received which token).
- Neither ElevenLabs nor Anthropic offers a per-key spend cap: Anthropic caps per workspace (HTTP 400 when reached),
  ElevenLabs' `character_limit` is documented in characters, not hours
  ([rate limits](https://platform.claude.com/docs/en/api/rate-limits)). Quotas are ours to enforce.
- Billing basis for realtime STT (connection time or audio time) is not stated by ElevenLabs.
- The Anthropic response's `usage` is never read today (`ClaudeFormatter.swift:76-85`): token counts are unknown.
- `speakingMs` is press-to-release, not audio sent (audio is held until the field check passes).
- Process-global "thinking disabled" retry state (`ClaudeFormatter.swift:39`).
- The app sends the focused app's name and bundle id to Anthropic (`ClaudeFormatter.swift:92`), which sits uneasily
  with "never the app list".
- sqlx 0.9 needs Rust 1.94; `query*()` only accepts `&'static str` or `AssertSqlSafe`; offline builds need a
  committed `.sqlx` folder and `SQLX_OFFLINE=true` ([changelog](https://github.com/transact-rs/sqlx/blob/main/CHANGELOG.md)).
- `tower_governor` (rate limiting) has had no release since 2025-08; behind Caddy, trust forwarded headers only if
  Caddy overwrites them.
- `async-stripe` stable (0.41) is the old line; the maintained line is still 1.0 release candidates. Stripe has no
  official Rust SDK; webhook signatures are a documented HMAC-SHA256 over the raw body
  ([docs](https://docs.stripe.com/webhooks)).
- A Stripe trial ended by the customer through the portal ends the trial unless
  `trial_update_behavior=continue_trial`.
- Brevo requires an authenticated sender domain (DKIM, DMARC); free plan 300 e-mails a day.

## Patterns

To follow:
- Pure request building in Core, I/O in the app, tested: `SouffleCore/AnthropicRequest.swift` with
  `Tests/SouffleCoreTests/AnthropicRequestTests.swift`.
- Typed errors mapped once from status codes: `SouffleCore/AnthropicError.swift:17-25` (live-correction branch).
- Injected seams: `MeetingTranscriber` through `makeTranscriber` (`AppDelegate.swift:79`, notetaker branch).
- Additive SQLite migrations: `SouffleStorage/Schema.swift:9`.

To avoid:
- A second HTTP client: already caught once between the two open branches.
- Two different meanings of `isComplete` (`Credentials.isComplete` vs `APIKeysForm.isComplete`).

Server side (no code yet), from the ecosystem research:
- axum 0.8.9 + tower-http (trace, cors, timeout, request-id), sqlx 0.9.1 with Postgres and embedded migrations,
  `#[sqlx::test]` per-test databases, `tower::ServiceExt::oneshot` for handler tests.
- No mature magic-link crate (torii, Loco and the others are niche or tied to their framework; Loco stores tokens
  unhashed): the flow is small and is written by hand with `getrandom` tokens hashed with `sha2`, single use, short
  expiry, same answer whether the e-mail exists or not (OWASP).
- Opaque session tokens in the database (revocation = delete a row) rather than JWT.
- Docker multi-stage with cargo-chef, Caddy for automatic TLS, `pg_dump -Fc` for backups.

## Not established

- Whether ElevenLabs bills a realtime session by connection time or by audio sent (decides whether idle sockets cost).
- Whether usage from a single-use token appears under the minting key in ElevenLabs usage analytics.
- Whether a custom URL scheme registered by an app signed with « Souffle Dev » (not Developer ID) opens reliably from
  Mail and browsers. I believe it does (Launch Services does not require notarisation), to verify on Mathis's Mac.
- axum 0.8.9 with tower-http 0.7 (axum itself depends on 0.6): not built.
- Real token counts per dictation (never measured), so the Anthropic cost per user is an estimate.
- The other plans (`onboarding-behaviour`, `privacy-safety`, `live-correction`) were not read for traps.
- VPS facts: OS, RAM, what already runs on it, whether ports 80/443 are free, the domain name.

## Questions for the user

- Where data lives: local only, or also on our server (see the analysis in the plan).
- Card at the start of the trial, or not.
- Domain name for the API and the e-mails, and the VPS (OS, RAM, what already runs there).
- How a magic link opens the app (link that reopens Souffle, or a 6-digit code typed in the app, or both).
