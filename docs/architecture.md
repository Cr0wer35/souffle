# Architecture (V1)

## Decisions

1. **One native process.** Swift 6, AppKit + SwiftUI, menu-bar app (`LSUIElement`). Accessibility, event tap, audio and UI live in the same binary: one TCC entry, no IPC.
2. **SwiftPM, no Xcode project.** `swift build` plus `apps/macos/scripts/bundle.sh`, which writes the `.app` (Info.plist, binary, ad-hoc signature). Not sandboxed: the Accessibility API and `CGEventPost` need it.
3. **Cloud transcription, through a Souffle account.** `ServiceAccess` is the one place that says what may leave: the account's session, or nothing. Each socket opens with a single-use token minted by `server/`, which also gives its settings (model, format, cutting on silences, language), so that changing them needs no new app; the host is written in the app (`ElevenLabsRequest`) and the audio goes straight to ElevenLabs. The seconds used are reported once the socket closes (`TranscriptionTokens`). Claude calls go through the server's relay. Streaming over WebSocket while the user speaks. Default provider: ElevenLabs Scribe Realtime, the best multilingual accuracy and latency in public 2026 comparisons. To be confirmed on real French audio before the provider is locked. The provider sits behind a protocol so another one can be swapped in.
4. **Formatting with Claude.** One streaming request once the transcript is final: punctuation, tone per app category, personal dictionary. Deterministic fixes (spacing and capitalisation against the text around the cursor) are done locally in Swift, not by the model.
5. **Context through Accessibility.** On key press: frontmost app, focused element, up to 500 characters before and after the cursor. Secure text fields and secure input mode are never read.
6. **Insertion by paste.** Snapshot the pasteboard, write the text marked `org.nspasteboard.TransientType`, post `Cmd+V` with the key code resolved for the current keyboard layout, restore the pasteboard after about 500 ms.
7. **Input safety.** Souffle never intercepts the keyboard on the main thread, and dictation never intercepts it at all: passive `NSEvent` monitors only, removed when Accessibility is revoked or the app quits. An active tap on the main run loop, always enabled and re-enabled without limit, froze all keyboard input on 2026-12-11 (see `tasks/v1-hardening/plan.md`). One exception, live correction's accept key (Mathis, 2026-12-12, `tasks/live-correction/plan.md`): an active `keyDown` tap that may swallow plain Tab and nothing else, only if all five hold. (1) Its own thread and run loop; the main thread is never in a key's path. (2) Created at the first suggestion and enabled only while one is shown, under a 0.5 s lease the main thread renews; its own thread disables it when the lease ends, so a stuck main leaves no active tap. (3) On `keyDown`, a callback that reads one deadline and returns: no log, no Accessibility, no allocation besides the one dispatch to main when it swallows Tab. The disable notifications, which no key waits on, may allocate. (4) Never re-enabled after a timeout, nor when found disabled without having disabled it ourselves (a timeout whose notification is late or lost): given up at once and remembered (`liveCorrectionKeyTapDisabled`), written from the tap's own thread so a stuck or killed main cannot lose it. (5) Kill switches: `liveCorrectionEnabled`, off by default, creates nothing; `liveCorrectionKeyTapDisabled` or the menu-bar item leaves right ⌥ as the only accept gesture. It ships only after the Phase 1 stress test passes; if that test fails, live correction accepts with right ⌥ alone and intercepts nothing.
8. **Privacy.** The session is in the Keychain. Sent online: audio straight to the transcription provider, text plus context to Anthropic, through our server (never stored nor logged there, except a dictation the person reports as wrong: kept until settled, 30 days at most). Never the user's name, e-mail or app list to the providers. Our server keeps the account's e-mail, the Mac's name, the app version and usage records (date, seconds, model, token counts, cost); a deleted account leaves a keyed fingerprint of its address with the end of its trial, so that coming back brings no second one (`docs/privacy-notice.md`). The app reads the account (`GET /v1/me`) at each launch and each time the main window opens. Until 2026-12-17 someone could use their own ElevenLabs and Anthropic keys, and nothing they dictated reached our server: as long as both keys are in the Keychain and they have not accepted the change (`KeysRetired`), signed in or not, `ServiceAccess` gives nothing: no dictation, correction or meeting leaves, and the account is not read either. Their keys stay in the Keychain, unused, unless they erase them on that screen. Meetings (Notetaker, off by default, turned on in Réglages › Réunions): only during a recording the user started, the microphone and all the Mac's sound except Souffle go to ElevenLabs; at the end, the transcript goes to Anthropic for the notes. Transcripts and notes stay in `souffle.db` until deleted or for the chosen retention (30, 90 or 365 days), purged even with the Notetaker turned off, which also never hides « Supprimer toutes les réunions » while meetings remain; no audio is ever kept. What is dictated during a recording is part of the meeting too, even with the cursor in a password field. The system-audio permission is asked by macOS at the first recording, never before.

## Modules

Two targets, one-way dependency: `Souffle` (the app) depends on `SouffleCore`, never the reverse.

| Folder | Responsibility |
|---|---|
| `SouffleCore/` | Pure logic, no AppKit, tested (`make test`): fn state machine, text fitting, audio level; `Notetaker/` for meetings (call detection and offer policy, recorder machine, transcript assembly, notes format and decision, store protocol, retention) |
| `Souffle/App/` | Launch, menus, window plumbing |
| `Souffle/Brand/` | Logo, app icon, colours, font |
| `Souffle/System/` | Permissions, Keychain, preferences, logs, HTTP clients (`AnthropicClient`, `SouffleAPIClient`) |
| `Souffle/Account/` | The Souffle account: sign-in by e-mail, its state, the server's address |
| `Souffle/DesignSystem/` | Shared UI pieces: buttons, cards, decoration |
| `Souffle/Dictation/` | The dictation pipeline: `DictationController` and its stages `Hotkey/`, `Audio/`, `Context/`, `Transcription/`, `Formatting/`, `Insertion/`. `Audio/OutputMuter` cuts the Mac's sound while you speak and gives it back before the paste |
| `Souffle/Pill/` | Non-activating panel at the bottom of the active screen |
| `Souffle/Onboarding/` | Guided setup: model, window, `Steps/`, `Components/`; when it opens and where is decided by `SouffleCore/OnboardingProgress` |
| `Souffle/Home/` | Main window: Accueil (week stats, recent dictations), Historique, Réunions (`Meetings/`, Notetaker on), Plume (words, shortcuts, tone), Réglages (`Settings/`: one tab per module, then Compte and Avancé), Confidentialité |
| `Souffle/Meetings/` | `StoredMeetings` (count, delete all, retention purge, flag on or off); the Notetaker, built when the flag is on (`Notetaker`): `Capture/` (microphone, system-audio tap, call signals), `Transcription/`, `Detection/` (`CallWatcher`), `Notes/` (`MeetingNotesWriter`), `UI/` (right-edge cards and recording tab), `MeetingRecorder`, `MeetingsModel` |
| `Souffle/History/` | Local dictation history: date, app, words, latency and, unless turned off, what was heard and what was written |
| `Souffle/Keys/` | `KeysRetired`: the screen shown once to whoever dictated with their own keys |
| `Souffle/App/ScreenRenderer` | Dev tool: `Souffle --render-screens <dir>` renders the screens to PNG with sample data |
| `Souffle/LiveCorrection/` | Live correction (below); `SouffleCore/LiveCorrection/` holds its pure rules |

Rule of thumb: a stage of the pipeline never imports the UI; the UI reads state from models, never from a stage directly.

## Live correction

Off by default (`liveCorrectionEnabled`): off, no live-correction object exists. Réglages › Correction turns it on or off
at once. Plan and decisions: `tasks/live-correction/plan.md`.

| Piece | Where | Role |
|---|---|---|
| State machine | `SouffleCore/LiveCorrection/LiveCorrectionMachine` | Typing, pause, read, request, show, accept, apply; one table-tested machine per mode |
| Modes and app rules | `CorrectionMode`, `LiveCorrectionAppRules` | « Sur demande », « Discrète », « Suggestion » (default), « Automatique » (coded, `CorrectionAutomatic`, not offered until its live checks pass; a stored value reads as « Discrète »), or « Jamais », per app; password managers never, terminals and code editors only by choice |
| What is shown | `CorrectionDiff`, `CorrectionSpan`, `CorrectionReply` | Word diff, the spans to underline with their French category, the model's JSON reply |
| What is learnt | `CorrectionMemory`, `CorrectionFilter`, `CorrectionStepBack` | A word refused twice with Esc is no longer proposed; dictionary words are never touched; an app where everything is refused for 10 minutes goes « Sur demande », once |
| Controller | `Souffle/LiveCorrection/LiveCorrectionController` | Feeds the machine (keys, focus, dictation, time, app changes, pause) and runs its actions |
| Key gate | `LiveCorrection/KeyGate/` | Passive key observer; the isolated Tab tap of decision 7; the correction key (`CorrectionGesture`): right ⌥, or right ⌘ when right ⌥ dictates |
| Reading the field | `Dictation/Context/FocusedTextContext` | `readField`, `readEditableField`, `underlineRects`: off the main thread, budgeted, never a secure field, a search field or another app's field |
| Overlay and card | `LiveCorrection/Underline/`, `LiveCorrection/Suggestion/` | Click-through, never-key panels above the field: dotted underlines, the one-second flash, the light card; only the hover card takes the mouse, for its right click |
| Applying | `LiveCorrection/CorrectionInserter`, `Insertion/PasteInserter` | Re-read, check the line is unchanged, select the span from the first to the last change, paste, put the cursor back |

Privacy: the line around the cursor (between two line breaks, never more) goes to Anthropic once something is typed in it and typing pauses, or when the correction key asks for it (« Sur demande »), through the app's `AnthropicClient`.
Logs carry counts, durations, outcomes and bundle IDs, never text. The words learnt stay in this Mac's preferences.

