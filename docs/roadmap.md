# Souffle roadmap

Where Souffle goes, step by step. One step = one chantier = one plan in `tasks/<name>/plan.md` = one PR on `main`.
A step starts only when the one before it is merged and checked live.

Validated as a whole by Mathis on 2026-12-12 (each chantier's plan is still validated on its own).

Decided with Mathis on 2026-12-11:
- **Made for France.** A simple tool that knows French better than the American ones: correct typography,
  vouvoiement, French names. "Conçu en France" is said; sovereignty (European models, French hosting) will be
  claimed only the day it is true.
- **One brand.** Everything is Souffle. The mascot is the cursor itself (a lime capsule with eyes); the logo,
  the app icon and the menu bar icon follow it.
- **Local first.** Native Swift on macOS. Everything (history, snippets, meeting notes) is stored on the Mac.
- **Ready to scale, not built for it yet.** The repo is laid out as a monorepo so that a server (accounts, roles,
  billing, sync) and a Windows app can be added later without moving the Mac app again.
- **One way in: a Souffle account** (`ServiceAccess`). Own ElevenLabs and Anthropic keys are no longer used (Mathis, 2026-12-17,
  `tasks/thin-app/plan.md`).

## How we work

1. **Plan.** `tasks/<name>/plan.md`: goal, decisions, phases, and for each phase the command that proves it works.
2. **Build.** One branch `feature/<name>` from `main`, one commit per subject, tests where a mistake costs.
3. **Review.** An independent code review on the diff; every finding fixed or answered.
4. **Live check.** Mathis runs the short checklist in the PR; Claude reads the logs (`log stream --predicate 'subsystem == "com.cr0wer35.souffle"'`).
5. **Merge.** Mathis merges. Plans go to `validated: yes` only with his agreement.

Rules that never bend: Souffle never intercepts the keyboard on the main thread (an active event tap froze the Mac
on 2026-12-11), and the only key it may ever swallow is plain Tab for live correction, through the isolated tap of
`docs/architecture.md` decision 7, once its stress test has passed; nothing is read from or dictated into a password field; no content in logs.

## The beta (validated by Mathis on 2026-12-12)

What friends get first: dictation, complete and polished, on the Mac. One Keychain prompt; a calm guided setup; a
resizable window with a folding sidebar and the whole history; the mascot alive in the pill; Progression with an
activity calendar, the longest streak and usage by kind of app; our wordmark and heading typeface; « Conçu en France »
in an About page; formatting under 0.4 s measured on 10 dictations; a DMG built from `main`. Notetaker and live
correction ship in the code behind flags that stay off, and come as the next versions.

## Step 0 — Ship V1.1 — done (2026-12-12, #7 and #8)

| | |
|---|---|
| Goal | What is built works on Mathis's Mac and is merged. |
| Content | PR #7 (V1 hardening) then PR #8 (styles, command mode, snippets, dictionary, insights, scratchpad, Inter). |
| Done when | Live checklist in #8 passes; CI green on #8; both merged in order #7 → #8; DMG rebuilt from `main`. |
| Size | Half a day, mostly Mathis's checks. |

## Step 1 — Souffle feels alive and instant — alive done (#10); one Keychain prompt in `keychain-single-item`; Haiku speed to measure

| | |
|---|---|
| Goal | The app feels fast and delightful, like a product, not a prototype. |
| Content | **Living icons**: sidebar icons bounce on selection, the pill's check draws itself, Insights numbers count up, onboarding steps animate in (SF Symbols effects, `PhaseAnimator`, reduced-motion respected). **Speed**: formatting with Haiku without extended thinking (measure: `format=` under 400 ms). **One Keychain prompt**: both keys in one Keychain item (migration from the two current items). |
| Done when | Screens rendered and reviewed; `format=` median measured on 10 dictations; one Keychain prompt after a rebuild. |
| Size | 1 to 2 days. Lands in PR #8 too, since #8 is not merged yet. |

## Step 2 — Monorepo layout and design package — done (2026-12-12, #9)

| | |
|---|---|
| Goal | The structure that lets Souffle grow without rework. |
| Layout | `apps/macos/` (the Swift package moved as is), `packages/design/` (colours, type scale, radii, motion durations as `tokens.json`, generated into Swift `Theme`; the Lottie generator), `docs/`, `tasks/`, root `Makefile`. Reserved, created by the chantier that needs them: `apps/web/` (public site, Astro), `apps/windows/`, `apps/api/`. |
| Content | Move without behaviour change; token generator script; storage behind small protocols (`HistoryStore`, `SnippetStore`, later `MeetingStore`) so a sync backend can replace local files later; CI paths updated; `docs/architecture.md` rewritten for the monorepo. |
| Done when | `./scripts/test.sh`, release build and DMG work from the new layout; the app looks identical (screens compared). |
| Size | 1 day. Only after #7 and #8 are merged (otherwise every file conflicts). |

## Step 3 — Correction en direct (live correction while typing) — built, to check live (`tasks/complet/tests.md` part 3); web fields such as Slack wait for `web-fields`

| | |
|---|---|
| Goal | While Mathis types anywhere, Souffle suggests corrections next to the cursor (ghost text), accepted with Tab. The original idea, which Wispr does not have. |
| Source | Port the engine of the `caret` repo (block correction, ghost text window, accept by paste), already built over 8 milestones. |
| Hard part | Accepting with Tab needs to swallow the Tab key, which needs an active event tap. The old `caret` prototype runs it on the main run loop, the exact pattern that froze the Mac. Design: tap on its own thread, callback that only reads a flag and returns in microseconds, automatic disable on timeout, kill switch; or a different accept gesture that needs no interception. Decided in the plan, proven by a stress test before anything else. |
| Phases | 1. Safe key capture (stress-tested). 2. Typed-text buffer from Accessibility. 3. Correction requests (Haiku, debounced, cancelled on keystroke). 4. Ghost text overlay. 5. Accept and dismiss. 6. Per-app on/off, pause, settings tab. |
| Done when | Typing 10 minutes in Notes, Slack, Mail and Orca with live correction on: no lag, no lost key, corrections accepted with Tab; `CGGetEventTapList` shows the tap healthy. |
| Size | 1 to 2 weeks. |

## Step 4 — Notetaker, local — built and tried on a bench of fake meetings, no real call yet (`tests.md` part 5)

| | |
|---|---|
| Goal | Record and transcribe meetings (Meet, Zoom, Teams, Slack Huddle), then get notes and actions. Stored on the Mac. |
| Content | **Capture**: microphone + system audio (Core Audio process tap, macOS 14.4+), permission asked in Réglages when the Notetaker is turned on, not in the onboarding. **Detection**: a call starts (app and browser tab via Accessibility) → a small clickable panel next to the pill offers "Prendre des notes". **Transcription**: streaming, speaker turns where the provider gives them. **Notes**: summary, decisions, actions by Claude at the end of the meeting. **Storage**: local database (SQLite) behind `MeetingStore`; a "Réunions" tab to read, search, copy and delete. **Consent**: a clear indicator while recording; nothing recorded without a click. |
| Done when | A 30-minute call recorded, transcribed and summarised; audio and notes stay on the Mac; deleting a meeting deletes its files. |
| Size | 2 to 3 weeks. |

## Step 5 — Scale: Rust API, Windows app, sovereign models — accounts, keyless dictation, trial and deployment built, never deployed; billing, Windows and sovereign models are plans not validated

Decided with Mathis on 2026-12-12: Souffle is shown publicly only once these three exist, so that the public
version is the multi-platform, sovereign one.

| Piece | Stack | Role |
|---|---|---|
| `apps/api/` | Rust (Axum), PostgreSQL | Accounts, roles, billing, key relay (Souffle pays the APIs), sync of dictionary, snippets, history and meetings. |
| `apps/windows/` | Tauri (Rust core, web UI using `packages/design`) | The same features on Windows, with native Windows hooks for hotkey, context and paste. |
| Sovereign models | European or on-device models for transcription and formatting, behind the existing transcriber and formatter seams | What makes "souverain" true: candidates (Mistral's models, on-device transcription) to be measured against today's quality and speed before any claim. |
| `packages/design/` | Tokens shared by every app | One art direction everywhere. |

The Mac app stays native Swift: the hard parts of dictation (fn key, Accessibility, paste, audio) are native on every
platform anyway; Wispr Flow itself ships a native Swift helper inside its Electron app.

## Step 6 — Share it publicly

| | |
|---|---|
| Goal | Anyone installs and updates Souffle without friction, on Mac and Windows. |
| Content | Apple Developer ID (99 $/year) and notarisation: no Gatekeeper warning, no Keychain prompt after updates. Sparkle: the app updates itself from a feed per app. The public site in `apps/web` (Astro). |
| Done when | A friend installs from the DMG in under 2 minutes, and gets the next version without downloading it. |
| Size | A few days, plus Apple's account approval. |

## Order and rough calendar

| Step | Depends on | Estimate |
|---|---|---|
| 0. Ship V1.1 | — | ½ day |
| 1. Alive and instant | 0 | 1–2 days |
| 2. Monorepo and design package | 0 | 1 day |
| 3. Correction en direct | 2 | 1–2 weeks |
| 4. Notetaker | 2 | 2–3 weeks |
| 5. Rust API, Windows app, sovereign models | 3, 4 | to plan, chantier by chantier |
| 6. Share it publicly | 5 | a few days + Apple |
