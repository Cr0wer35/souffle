---
validated: no
branch: feature/v1-hardening
services: app
track: full
---

# v1-hardening: a V1 that never gets in the way, then that a friend can install

## Context
The first real install (2026-12-11) froze all keyboard input on Mathis's Mac; a restart was needed.
fn was read through an active event tap on the main run loop, re-enabled without limit on timeout.
Around it, the install was a fight: window behind other apps, ⌘V dead, Accessibility lost on every
rebuild, Keychain prompts during dictation, raw system errors in the pill. Dictation itself works
(dictations pasted in Notes and Slack). Goal: Souffle is smooth, simple and never frustrating, then
shareable as a DMG.

## Decisions
- Souffle never intercepts the keyboard: no active event tap, only passive `NSEvent` monitors (Claude, 2026-12-11; incident).
- Pure logic lives in the `SouffleCore` library and is tested with Swift Testing; `scripts/test.sh` runs it with the Command Line Tools only (Claude, 2026-12-11).
- Builds are signed with the local "Souffle Dev" certificate so Accessibility and Keychain grants survive rebuilds (Mathis, 2026-12-11).
- One PR per phase, always on `main`; no stacked PRs (Claude, 2026-12-11, after #4 landed outside main).
- API keys are read from the Keychain once at launch and kept in memory (Claude, 2026-12-11).
- The whole chantier ships as one PR (#7), one commit per subject; Claude works autonomously while Mathis is away and leaves runtime checks for his return (Mathis, 2026-12-11).
- Nothing is dictated into a secure field: no audio is sent, nothing is formatted or pasted (Claude, 2026-12-11).
- Nothing is shown and no audio is sent before a press is confirmed as a dictation (fn held past a tap, or hands-free). The microphone and the connection still start at the press for speed, so the macOS mic indicator flashes briefly on a Globe tap or fn+arrow (Claude, 2026-12-11, review of #7).
- The main window shows only what exists: Accueil, Réglages, Confidentialité; history stores metadata only until Mathis decides otherwise (Claude, 2026-12-11).

## Hypotheses
- `NSEvent` global monitors on `.flagsChanged` need Accessibility only, not Input Monitoring: hotkey installed and dictations pasted with Accessibility alone — validated (Claude, 2026-12-11)
- The ElevenLabs key restricted to "Transcription" covers the realtime WebSocket: dictations at 16:49 succeeded — validated (Claude, 2026-12-11)
- The "Socket is not connected" failures at 16:55 came from the Keychain prompt shown at fn press, not from the key: the new HTTP status logging will tell — to validate
- After "Always Allow" once, Keychain no longer prompts across rebuilds signed with "Souffle Dev" — to validate

## Tried and failed
- Active `flagsChanged` + `keyDown` event tap on the main run loop, re-enabled without limit on timeout — showed: system-wide keyboard freeze on the first real install, restart needed — retry only if: never.
- Stacked PRs (#3 → #4) — showed: #4 merged into its base branch, three commits missed `main` — retry only if: never; one PR per phase on `main`.

## Phases

### Phase 1: typing anywhere is never affected by Souffle
Services: app
Sensitive: yes
Structure: `SouffleCore/FnStateMachine` (pure decisions), `Hotkey/FnKeyMonitor` (passive monitors only, depends on the core), `App/Log` (os.Logger, no content).
Interfaces: `FnStateMachine.fnDown/fnUp/tick/reset -> [Action]`; `DictationController.stop()` on quit.
- [x] Passive fn detection, double-tap hands-free, monitors removed on quit and when Accessibility is revoked.
- [x] `SouffleCore` + Swift Testing suite; capitalisation bug found and fixed.
- [x] Onboarding: repair button; main-thread load fixed.
Verification: `./scripts/test.sh` → 16 tests pass; with Souffle running, `CGGetEventTapList` shows 0 taps owned by its pid; the log shows "Hotkey monitors removed" on quit. Ran 2026-12-11, PR #6; fresh-context review pending before merge.

### Phase 2: dictating feels instant and every failure says why
Services: app
Sensitive: yes (Credentials)
Structure: `SouffleCore/AudioLevel` (perceptual level, envelope; pure); `Pill/PillView` draws bars in one `Canvas`; error enums map HTTP status to short messages.
Interfaces: `PillModel.push(level:)`, `displayLevel(at:)`, `peakLevel`; `Credentials.preload()`; `TranscriptionError.connection(status:)`; `FormattingError(status:message:)`.
Coded on the branch, not verified yet (boxes ticked only once the Verification line has run):
- [ ] Voice bars at display rate with attack/release smoothing, bell shape; morph into a loading wave on release; check mark on paste.
- [ ] Keys read once at launch and cached; a refused or cancelled Keychain prompt is never cached; every write checked.
- [ ] Short French error messages; HTTP status and full error in the logs.
- [ ] Measure CPU while listening and while processing; keep under 15 % on an M-series Mac.
States: listening: bars follow the voice, breathing when silent; processing: travelling wave, no text; success: check, 1.2 s; error: orange mark + short message, 3 s.
Verification: `./scripts/test.sh` passes; three dictations in Notes show bars → wave → check; with a revoked ElevenLabs key the pill says "Clé ElevenLabs refusée" and the log shows the `auth_error` server message; `ps -o %cpu` during listening < 15 %.

### Phase 3: the stages of a dictation are measured, and nothing slow blocks the pill
Coded in PR #7, runtime verification pending (Mathis away). Boxes stay unticked until it runs.
Services: app
Sensitive: yes (Context, Insertion)
Structure: `Dictation/StageTimer` (timestamps per stage, logged as numbers); Accessibility read moved off the main thread with a 300 ms budget.
Interfaces: `FocusedTextReader.read() async -> FocusedTextContext` (was synchronous).
- [ ] Log per dictation: hold, transcript, format, paste and total after release, in ms (`DictationTimeline`).
- [ ] Context read off main, budget 300 ms, dictation starts without context when exceeded.
- [ ] Restart capture on audio device change; clear message when the microphone permission is missing.
- [ ] Never dictate into a secure field: refused at fn press under secure input, cancelled as soon as the context reports a secure field, never formatted or pasted.
Verification: `log stream --predicate 'subsystem == "com.cr0wer35.souffle"' --level info` shows the stage timings for 5 dictations; switching AirPods ↔ built-in mic mid-dictation keeps working; dictating into a password field pastes nothing and says why.

### Phase 4: every PR is built and tested automatically
Services: app
Sensitive: no
Structure: `.github/workflows/ci.yml`.
Interfaces: none
- [ ] GitHub Actions on `macos-latest`: `./scripts/test.sh` and a release build.
Verification: PR shows a green check; a deliberately failing test turns it red.

### Phase 4b: the code is organised by domain, with a shared design system
Services: app
Sensitive: no (moves only; sensitive files moved, not changed)
Structure: `App/`, `Brand/`, `System/`, `DesignSystem/`, `Dictation/` (+ its stages), `Pill/`, `Onboarding/{Steps,Components}`; see `docs/architecture.md`.
Interfaces: none (`surfaceCard()` modifier added to the design system)
- [x] Domain folders; pipeline stages grouped under `Dictation/`.
- [x] `OnboardingView.swift` (~450 lines) split into steps and components; shared pieces in `DesignSystem/`.
- [x] One `surfaceCard` modifier instead of three copies.
Verification: `swift build` and `./scripts/test.sh` pass with no change of behaviour (22 tests); the commit contains moves and the split only. Ran 2026-12-11.

### Phase 4c: Souffle has a real main window
Services: app
Sensitive: no
Structure: `Home/` (model, window, `Panes/`, `Components/`), `History/HistoryStore`, `Keys/APIKeysForm` (shared with onboarding), `SouffleCore/DictationStats` + `DictationRecord`.
Interfaces: `HistoryStore.append(_:)`, `.records`, `.clear()`, `.isEnabled`; `DictationStats(records:now:calendar:)`; `HomeWindowController.show(_ tab:)`; dev tool `Souffle --render-screens <dir>`.
- [x] Accueil: week words and dictations, per-day bars, median release-to-paste delay, last six dictations, empty state.
- [x] Réglages (replaces the bare settings window) and Confidentialité (what goes where, history toggle and clear).
- [x] History as metadata only, local JSON, last 500.
- [ ] Checked live: open from the menu bar and the Dock, keys saved from Réglages, history filled by real dictations.
States: empty history: explanation of fn; Keychain refusal: message under the buttons; history off: nothing recorded, list cleared.
Verification: `./scripts/test.sh` (stats tests) and `Souffle --render-screens` images reviewed — ran 2026-12-11; live check pending Mathis.

### Phase 5: a friend installs Souffle from a DMG in under two minutes
Services: app
Sensitive: yes (bundle and DMG scripts)
Structure: `Resources/Fonts` (Inter), README "Install" section for friends.
Interfaces: none
- [ ] Inter bundled (official `rsms/inter` release, OFL) — needs Mathis's OK to download.
- [ ] Onboarding run end to end on a fresh macOS user account, timed, frictions fixed.
- [ ] `make-dmg.sh` output tested on that account, "Open Anyway" steps written for friends.
States: onboarding steps as in the mock-ups; every permission step shows its state live.
Verification: on a new macOS user account, from the DMG to a first pasted dictation in under 2 minutes, without help.

## Out of scope
- Dictionary, styles per app, history, correction mode (ghost text) and polish: next chantiers, once this one is shipped.
- Developer ID signing and notarisation: when Souffle is shared beyond a few friends (99 $/year).

## Rollback
Each phase is one PR: revert it. Phase 1 must not be reverted (it removes the keyboard freeze).
`defaults write com.cr0wer35.souffle hotkeyDisabled -bool true` turns fn detection off without a rebuild.

## Open questions
- Hands-free: keep double-tap fn? — recommended: yes, fn+space needs an active tap, the exact thing that froze the Mac (Mathis)
- Microphone at fn press: keep it (fast start, mic indicator flashes on fn+arrow and Globe taps), open only the connection at confirm, or also start the mic at confirm (no flash, risks clipping the first ~250 ms)? — recommended: open the connection at confirm, keep the mic at press; decide after the live check (Mathis)
- History in the main window: keep the dictated text on this Mac, or only metadata (date, app, words, timings)? — recommended: metadata only by default, text as an opt-in, because it is personal data (Mathis)
- Formatting model: `claude-opus-5-5` at effort low, or `claude-haiku-5-5` for speed? — recommended: decide after phase 3 measures the formatting stage (Mathis)
- Download Inter from the official `rsms/inter` GitHub release (≈ 10 MB zip, OFL)? — recommended: yes, the mock-ups are drawn with it (Mathis)
