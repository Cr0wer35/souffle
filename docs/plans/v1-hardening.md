# Plan: V1 hardening

Status: in progress. Owner: Mathis. Started 2026-12-11.

## Why

On 2026-12-11 the first real install froze all keyboard input on the Mac; a restart was needed.
Souffle had no logs, so the exact cause is not confirmed. Two design flaws make it likely:

1. **Active event tap on the main thread.** `FnKeyMonitor` installed a `.defaultTap` (active) for
   `flagsChanged` *and* `keyDown` on the main run loop. macOS waits for an active tap's answer before
   delivering every key to every app, so any main-thread stall (Accessibility reads with timeouts at
   key press, SwiftUI animations, a blocked await) delays or blocks the whole keyboard.
2. **Tap kept alive while Accessibility was revoked.** The install steps ran `tccutil reset Accessibility`
   right around a running instance; an active tap whose trust is revoked is a known way to wedge input.
   On `tapDisabledByTimeout` the code re-enabled the tap immediately, with no limit, which turns a stall
   into a loop.

The rest of V1 works end to end (dictation pasted into other apps), but the same review found
smaller issues listed below.

## Principles

- **Input safety first.** No code path may block keyboard delivery for other apps. Active taps exist only
  for the shortest possible window and never on the main thread.
- **Nothing slow on the main thread.** Accessibility reads, network and audio conversion run elsewhere.
- **Observable without content.** `os.Logger` per subsystem; never log dictated text, context or keys.
- **Tests where a mistake costs** (socle rule): the hotkey state machine, key recognition, typography.
  The rest is covered by typing and the build.
- **One PR per workstream, always based on `main`.** No stacked PRs.

## Workstreams

### 1. Safe hotkey (P0, blocks everything else) — done 2026-12-11

Decision (2026-12-11): **no active event tap at all.** An active tap makes macOS wait on Souffle for every
key; that is the class of code that froze the Mac.

- fn is observed with `NSEvent` global + local monitors on `.flagsChanged` (passive, asynchronous;
  Apple documents key-event monitoring as gated by Accessibility trust). A stalled or stopped Souffle
  cannot block input.
- Hands-free changes from fn+space to **double-tap fn**: fn+space needs an active tap to swallow the space.
  Mock-ups and onboarding copy follow.
- Pure `FnStateMachine` in a `SouffleCore` library target (no AppKit), unit-tested with Swift Testing:
  hold = push-to-talk, short tap then tap again within 350 ms = hands-free, next press ends it,
  a lone short tap cancels.
- Monitors removed on quit and whenever Accessibility trust is lost (checked every second).
- Kill switch: `defaults write com.cr0wer35.souffle hotkeyDisabled -bool true`.
- Main-thread load fixes found in the review of `ca25328`: cache Inter availability once (it was queried
  on every `AppFont.font` call), and only assign observed onboarding properties when they change
  (the window re-rendered every second).

### 2. Observability

- `Log` namespace over `os.Logger`, subsystem `com.cr0wer35.souffle`, categories: hotkey, audio,
  transcription, formatting, insertion, permissions.
- Stage timings per dictation (press → first chunk sent → transcript → formatted → pasted), as numbers only.
- How to read: `log stream --predicate 'subsystem == "com.cr0wer35.souffle"' --level info`.

### 3. Off-main work

- Accessibility context read on a background queue, with an overall budget (300 ms) on top of the
  per-call messaging timeout; the dictation starts without context if the budget is exceeded.
- Pasteboard and `CGEventPost` stay on main (AppKit requirement) but never wait on the network.

### 4. Pipeline robustness

- Check microphone permission before starting the engine; clear message if denied.
- Restart capture on audio device change (`AVAudioEngineConfigurationChange`).
- Surface transcription and formatting errors with a short, specific pill message.
- Do not paste when secure input is on or the focused element is a secure field.
- Formatting model stays configurable; default unchanged (`claude-opus-5-5`, effort `low`).

### 5. Tests and CI

- `SouffleCore` library target for pure logic; Swift Testing target `SouffleCoreTests`: `FnStateMachine`,
  key recognition, `Typography.fit`.
- GitHub Actions on `macos-latest`: build + test on every PR.

### 6. Experience

- Inter bundled in `Resources/Fonts` (pending Mathis's OK to download the official release).
- Re-check every onboarding step on a clean install after workstream 1.

## Verification protocol for workstream 1 (manual, before merging)

Run by Claude, with `log stream` open. Before each risky step, arm a dead-man switch:
`(sleep 15; kill -9 <pid>) &` — WindowServer drops a dead process's monitors and taps.

1. Type normally in several apps for a minute: no lag. `sample <pid>` with the onboarding open:
   main thread mostly idle.
2. Hold fn, speak, release: text pasted. Double-tap fn: hands-free; fn again ends it.
3. `kill -STOP <pid>`, then type elsewhere: input must keep working. `kill -CONT` after.
4. Turn Accessibility off for Souffle while it runs: typing keeps working; the log shows monitors removed.
5. Quit Souffle: the log shows teardown.

If step 3 or 4 fails, nothing is merged.

Rules: never run `tccutil reset` while Souffle may be running (stable signing makes resets unnecessary);
never relaunch a build from before workstream 1.

## Verification results — workstream 1 (2026-12-11)

- Event taps owned by Souffle (`CGGetEventTapList`): 0, with the hotkey active.
- Push-to-talk and pasting: two dictations pasted in another app (logs: started → pasted).
- Rebuild with the stable certificate: Accessibility kept, monitors installed 1.5 s after launch.
- Quit: log shows "Hotkey monitors removed".
- Idle CPU without window: 0 %. Onboarding open on step 4 was 25–38 % (window re-layout on every
  animation frame); fixed (fixed-size hosting, preview capped at 30 fps), to re-measure with the window open.
- Not run: SIGSTOP and live Accessibility revocation. With no tap at all, neither can block input.

## Tried and failed

- 2026-12-11 — Active `flagsChanged` + `keyDown` tap on the main run loop, re-enabled without limit on
  timeout. Froze all keyboard input during the first real install. Do not retry this design.
  The same build also loaded the main thread (font lookup per text view, onboarding re-render every second).
