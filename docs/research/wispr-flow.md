# Research: how Wispr Flow works (v1.6.1785)

Clean-room summary of a static study of the shipped app, December 2026. It records observed **behaviour and architecture only**: no code, prompts, schemas or assets were copied, and none may be. Use it as background, not as a spec to clone.

## Architecture

- Electron app for UI, audio capture and networking, plus a Swift helper process for everything system-level: Accessibility, the `fn` event tap, pasting, CoreAudio, media pause.
- The helper exists because the UI is Electron. A native app does not need it.

## Dictation pipeline

- `fn` held = push-to-talk, `fn` + `space` = hands-free. Captured by a CGEventTap in the native helper.
- Audio: 16 kHz mono PCM in 40 ms chunks, no echo cancellation, noise suppression or auto-gain. No end-of-speech detection: the key release ends the utterance. Silent-microphone detection warns the user.
- The connection to the server opens **on key press**, in parallel with the microphone and the context read, and is kept warm. Chunks stream while the user speaks; a final commit closes the request.
- Transcription and formatting run server-side. Several ASR models produce candidates; the client receives partial states, then a final formatted result.
- Client-side only deterministic rules: replacements, spacing and capitalisation against the surrounding text, `@` mentions in Slack.
- Edits the user makes after a dictation are compared word by word with what was pasted; confirmed substitutions are added to the personal dictionary.

## Context

- Read through Accessibility at key press, on focus change and at key release: focused element (system-wide, falling back to the frontmost app and its window), text before / selected / after the cursor (up to 500 characters each), visible words.
- Electron apps need `AXManualAccessibility` set per process to expose their tree.
- Context is sent with every dictation, including in its privacy mode, which only governs history retention.

## Insertion

- Default: pasteboard + synthetic `Cmd+V` from the native helper. The pasteboard is snapshotted and restored after about 500 ms; writes are marked transient; the `V` key code is resolved for the current keyboard layout.
- A private input method (InputMethodKit) exists as a fallback, behind a remote flag, macOS 27.3 and later only.
- It never targets a precise text range through Accessibility.

## Onboarding

- Only Microphone and Accessibility are requested. Status is polled every second and on window focus; no relaunch after granting Accessibility.
- Accessibility guide: a small panel attached to System Settings with a draggable app icon to drop into the list.

## Anti-patterns to avoid

- User identified by e-mail, name and IP in crash reporting; info logs forwarded to it.
- Login item enabled by default.
- A privacy mode that does not cover processing, without saying so clearly.
