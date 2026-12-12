# Architecture (V1)

## Decisions

1. **One native process.** Swift 6, AppKit + SwiftUI, menu-bar app (`LSUIElement`). Accessibility, event tap, audio and UI live in the same binary: one TCC entry, no IPC.
2. **SwiftPM, no Xcode project.** `swift build` plus `apps/macos/scripts/bundle.sh`, which writes the `.app` (Info.plist, binary, ad-hoc signature). Not sandboxed: the Accessibility API and `CGEventPost` need it.
3. **Cloud transcription, bring-your-own-key.** Streaming over WebSocket while the user speaks. Default provider: ElevenLabs Scribe Realtime, the best multilingual accuracy and latency in public 2026 comparisons. To be confirmed on real French audio before the provider is locked. The provider sits behind a protocol so another one can be swapped in.
4. **Formatting with Claude.** One streaming request once the transcript is final: punctuation, tone per app category, personal dictionary. Deterministic fixes (spacing and capitalisation against the text around the cursor) are done locally in Swift, not by the model.
5. **Context through Accessibility.** On key press: frontmost app, focused element, up to 500 characters before and after the cursor. Secure text fields and secure input mode are never read.
6. **Insertion by paste.** Snapshot the pasteboard, write the text marked `org.nspasteboard.TransientType`, post `Cmd+V` with the key code resolved for the current keyboard layout, restore the pasteboard after about 500 ms.
7. **Input safety.** Souffle never intercepts the keyboard: no active event tap, only passive `NSEvent` monitors on `flagsChanged`, removed when Accessibility is revoked or the app quits. An active tap froze all keyboard input on 2026-12-11 (see `tasks/v1-hardening/plan.md`).
8. **Privacy.** Keys in the Keychain. Sent online: audio to the transcription provider, text plus context to Anthropic. Never the user's name, e-mail or app list. No telemetry by default. Meetings (Notetaker, off by default, turned on in Réglages › Réunions): only during a recording the user started, the microphone and all the Mac's sound except Souffle go to ElevenLabs; at the end, the transcript goes to Anthropic for the notes. Transcripts and notes stay in `souffle.db` until deleted or for the chosen retention (30, 90 or 365 days), purged even with the Notetaker turned off, which also never hides « Supprimer toutes les réunions » while meetings remain; no audio is ever kept. The system-audio permission is asked by macOS at the first recording, never before.

## Modules

Two targets, one-way dependency: `Souffle` (the app) depends on `SouffleCore`, never the reverse.

| Folder | Responsibility |
|---|---|
| `SouffleCore/` | Pure logic, no AppKit, tested (`make test`): fn state machine, API key recognition, text fitting, audio level; `Notetaker/` for meetings (call detection and offer policy, recorder machine, transcript assembly, notes format and decision, store protocol, retention) |
| `Souffle/App/` | Launch, menus, window plumbing |
| `Souffle/Brand/` | Logo, app icon, colours, font |
| `Souffle/System/` | Permissions, Keychain, preferences, logs |
| `Souffle/DesignSystem/` | Shared UI pieces: buttons, cards, key field, decoration |
| `Souffle/Dictation/` | The dictation pipeline: `DictationController` and its stages `Hotkey/`, `Audio/`, `Context/`, `Transcription/`, `Formatting/`, `Insertion/` |
| `Souffle/Pill/` | Non-activating panel at the bottom of the active screen |
| `Souffle/Onboarding/` | Guided setup: model, window, `Steps/`, `Components/` |
| `Souffle/Home/` | Main window: Accueil (week stats, recent dictations), Historique, Réunions (`Meetings/`, Notetaker on), Plume, Réglages, Confidentialité |
| `Souffle/Meetings/` | `StoredMeetings` (count, delete all, retention purge, flag on or off); the Notetaker, built when the flag is on (`Notetaker`): `Capture/` (microphone, system-audio tap, call signals), `Transcription/`, `Detection/` (`CallWatcher`), `Notes/` (`MeetingNotesWriter`), `UI/` (right-edge cards and recording tab), `MeetingRecorder`, `MeetingsModel` |
| `Souffle/History/` | Local dictation history: metadata only (date, app, words, latency), never the text |
| `Souffle/Keys/` | API key entry shared by onboarding and settings |
| `Souffle/App/ScreenRenderer` | Dev tool: `Souffle --render-screens <dir>` renders the screens to PNG with sample data |

Rule of thumb: a stage of the pipeline never imports the UI; the UI reads state from models, never from a stage directly.
