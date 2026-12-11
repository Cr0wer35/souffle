# Architecture (V1)

## Decisions

1. **One native process.** Swift 6, AppKit + SwiftUI, menu-bar app (`LSUIElement`). Accessibility, event tap, audio and UI live in the same binary: one TCC entry, no IPC.
2. **SwiftPM, no Xcode project.** `swift build` plus `scripts/bundle.sh`, which writes the `.app` (Info.plist, binary, ad-hoc signature). Not sandboxed: the Accessibility API and `CGEventPost` need it.
3. **Cloud transcription, bring-your-own-key.** Streaming over WebSocket while the user speaks. Default provider: ElevenLabs Scribe Realtime, the best multilingual accuracy and latency in public 2026 comparisons. To be confirmed on real French audio before the provider is locked. The provider sits behind a protocol so another one can be swapped in.
4. **Formatting with Claude.** One streaming request once the transcript is final: punctuation, tone per app category, personal dictionary. Deterministic fixes (spacing and capitalisation against the text around the cursor) are done locally in Swift, not by the model.
5. **Context through Accessibility.** On key press: frontmost app, focused element, up to 500 characters before and after the cursor. Secure text fields and secure input mode are never read.
6. **Insertion by paste.** Snapshot the pasteboard, write the text marked `org.nspasteboard.TransientType`, post `Cmd+V` with the key code resolved for the current keyboard layout, restore the pasteboard after about 500 ms.
7. **Input safety.** Souffle never intercepts the keyboard: no active event tap, only passive `NSEvent` monitors on `flagsChanged`, removed when Accessibility is revoked or the app quits. An active tap froze all keyboard input on 2026-12-11 (see `docs/plans/v1-hardening.md`).
8. **Privacy.** Keys in the Keychain. Sent online: audio to the transcription provider, text plus context to Anthropic. Never the user's name, e-mail or app list. No telemetry by default.

## Modules

| Module | Responsibility |
|---|---|
| `Hotkey` | `fn` observed with passive `NSEvent` monitors (never an active event tap); decisions in `SouffleCore.FnStateMachine` |
| `Audio` | Microphone capture, 40 ms PCM chunks, silent-mic detection |
| `Transcription` | Provider protocol + streaming client |
| `Formatting` | Claude request, local typography rules |
| `Context` | Accessibility reads around the cursor |
| `Insertion` | Pasteboard snapshot, paste, restore |
| `Pill` | Non-activating panel at the bottom of the active screen |
| `Settings` | Main window, keys, dictionary, styles, correction options |
