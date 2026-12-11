---
validated: no
branch: feature/caret-foundations
services: app
track: full
---

# caret: Souffle suggests corrections while Mathis types, accepted in one key, without ever slowing the keyboard

## Context
Roadmap step 3 (`docs/roadmap.md:51-60`, written as "Caret mode"). While Mathis types anywhere, Souffle shows a corrected version
of the paragraph next to the cursor and applies it with one key. The engine exists in `~/perso/caret`
(8 milestones), but its key capture is the pattern that froze Mathis's Mac on 2026-12-11: an active
event tap on the main run loop, re-enabled without limit (`caret:Pipeline/InputCoordinator.swift:54-96`).
Its "ghost text" is a floating panel above the caret, not text drawn inside the other app
(`caret:UI/SuggestionPanel.swift`). The ground is in `tasks/caret/explore.md`: what ports, what is
redone, the 17 traps. Souffle's architecture decision 7 (`docs/architecture.md:15`) currently forbids
any active event tap; the roadmap only forbids one on the main thread (`docs/roadmap.md:20`).
Paths are relative to the Swift package; they move under `apps/macos/` with the monorepo step.

## Decisions
- Everything ships under the Souffle brand: the feature is "live correction", « Correction en direct » in the interface. No type, flag, folder, log category or UI text is named Caret; `~/perso/caret` (prefix `caret:` below) is only the source of the engine. The chantier folder stays `tasks/caret/` until the monorepo move (Mathis, 2026-12-11).
- Live correction is behind `liveCorrectionEnabled`, off by default. Off means no live-correction object is created: no monitor, no tap, no request (Claude, 2026-12-11).
- The pure core (`SouffleCore/LiveCorrection/`) may be written and tested before Phase 1's live stress test passes: it makes no system call, is not wired into the app, so it cannot touch input. Nothing that reads AX, posts or intercepts events, calls the network or shows UI starts before Phase 1 passes (Claude, 2026-12-11; the lead asked for the core tonight, the stress test needs Mathis live).
- Keystrokes are observed passively (`NSEvent` monitors, as `FnKeyMonitor.swift:42-54`); the field is read through AX only when the debounce fires, never per keystroke (Claude, 2026-12-11; explore traps 5 and 8).
- An accept gesture that needs no interception (right ⌥ tapped alone) is built in every case: it is the only gesture if the tap is refused, and the fallback when the tap is turned off or given up (Claude, 2026-12-11).
- Accept re-reads the field, checks the paragraph is unchanged, selects only the span from the first to the last change, and pastes through `PasteInserter` (marker, transient type, guarded restore). Never the whole paragraph, never caret's `replaceSelection` (Claude, 2026-12-11; explore traps 10 to 12).
- The Claude request is shared, not duplicated: its body moves into a pure, tested `SouffleCore/AnthropicRequest` first (no test covers it today: `Tests/SouffleCoreTests/FormattingModelTests.swift` tests the model choice only), then the HTTP part moves from `ClaudeFormatter` into `System/AnthropicClient`; caret's providers, SSE parser and error type are not ported (Claude, 2026-12-11).
- A key Souffle replays or pastes is posted at the annotated-session level with `syntheticEventMarker`, after session taps, so the live-correction tap never sees it; the stress probe posts at the HID level so its keys go through the tap like real ones (Claude, 2026-12-11).
- The passive observer ignores plain Tab entirely: when Tab is swallowed, the only path into the machine is the tap's accept signal, so a monitor copy of the same Tab can never dismiss the suggestion it is accepting (Claude, 2026-12-11; self-critique).
- One clock for the whole chantier: nanoseconds from `clock_gettime_nsec_np(CLOCK_UPTIME_RAW)` in the tap, seconds since boot (`ProcessInfo.systemUptime`, the clock of `NSEvent.timestamp`) in the machine; never raw `mach_absolute_time`, whose ticks are not nanoseconds on Apple silicon; `systemUptime` and `CLOCK_UPTIME_RAW` read side by side differ by under 1 µs on macOS 27.0.1 (Claude, 2026-12-11; self-critique).
- Live correction's per-app defaults have their own list (terminals, code editors, password managers), not `AppStyle.technical`: formatting asks "which tone", live correction asks "is prose typed here"; AI chat apps are `technical` for formatting but are where Mathis writes prose prompts (Claude, 2026-12-11; self-critique).
- No streaming, no response cache, no rate limiter at first: a short JSON reply, the debounce and "never resend a dismissed paragraph" bound the cost (Claude, 2026-12-11).
- Logs carry counts, durations, outcomes and the app's bundle ID only: no text, no key codes (Claude, 2026-12-11; `Log.swift:3`; history already stores the app).
- What is never sent: secure fields and secure input, search fields (`AXSearchField`), blocks under 4 words or without letters (codes, card numbers, IBANs typed in plain fields), blocks cut by the read window (Claude, 2026-12-11; self-critique).
- Four phases instead of the roadmap's six: "typed-text buffer", "correction requests" and "ghost text overlay" are layers of one user result (a suggestion appears) and merge into Phase 2 (Claude, 2026-12-11).
- Lock-protected flags use `OSAllocatedUnfairLock`: `Synchronization.Atomic` needs macOS 15 (SDK interface, `@available(macOS 15.0)`), the package targets macOS 14 (Claude, 2026-12-11).

## Hypotheses
Only what the design rests on before any code. What a phase measures, with a fallback written in that
phase, is not assumed here: the tap's latency and permissions (Phase 1, S0 to S2), Haiku's latency
(Phase 2), AX select-then-paste and formatting kept (Phase 3), Slack through `AXManualAccessibility`
(Phase 4, only if kept).
- A right ⌥ tap alone triggers nothing in Mathis's apps and is not a key he taps by habit (AZERTY ⌥ chords are excluded by the "alone" rule): Mathis's answer at the gate, then S7 and a day of use — to validate

## Tried and failed
- Active `flagsChanged` + `keyDown` tap on the main run loop, always enabled, re-enabled without limit on timeout (Souffle V1, and caret's `InputCoordinator.swift:54-96`) — showed: system-wide keyboard freeze, restart needed, 2026-12-11 (`tasks/v1-hardening/plan.md:36`) — retry only if: never. The tap proposed in Phase 1 differs on five points and needs Mathis's yes (open question 1): own thread and run loop; enabled only while a suggestion is shown (seconds, not the app's life); `keyDown` only, callback reads one deadline and returns; never re-enabled after a timeout (removed for the session at the first one); kill switch by user default and by menu. If it fails the Phase 1 stress test once, it is not retried: live correction ships with the passive gesture only.

## Pure core (SouffleCore/LiveCorrection), coded ahead of Phase 1

Everything below is pure (Foundation only, no AppKit, no AX, no clock read: instants are passed in, as
in `FnStateMachine`), tested with Swift Testing under `Tests/SouffleCoreTests/LiveCorrection/`. Offsets are
UTF-16, the unit AX uses.

| Type | File | Interface | Used by |
|---|---|---|---|
| `TextBlock` | `TextBlock.swift` | `struct TextBlock { text: String; utf16Range: Range<Int> }` (range in the field, not in the window); `static func around(_ field: FieldSnapshot, maxWords: Int = 200, minWords: Int = 4) -> TextBlock?` (port of `BlockExtractor`, `\n\n`-delimited; nil if empty, under `minWords`, without letters, over `maxWords`, or touching a window edge that is not the field's edge) | state machine, glue |
| `FieldSnapshot` | `FieldSnapshot.swift` | `struct FieldSnapshot { bundleID: String?; text: String; windowStartUTF16: Int; startsAtFieldStart: Bool; endsAtFieldEnd: Bool; cursorUTF16: Int }` (`text` is the window read around the cursor; offsets are in the field) | reader, state machine |
| `AnthropicRequest` | `AnthropicRequest.swift` (core root, not `LiveCorrection/`) | `static func body(system: String, userMessage: String, model: FormattingModel, maxTokens: Int, disablesThinking: Bool) -> [String: Any]`; `static func headers(apiKey: String, model: FormattingModel) -> [String: String]` (moved from `ClaudeFormatter.swift:56-102`, behaviour unchanged, now tested) | `AnthropicClient` |
| `CorrectionReply` | `CorrectionReply.swift` | `struct CorrectionReply { shouldCorrect: Bool; corrected: String }`; `static func parse(_ modelText: String) -> CorrectionReply?` (tolerates code fences and text around the JSON; nil otherwise) | corrector |
| `CorrectionPrompt` | `CorrectionPrompt.swift` | `static let version: String`, `static let system: String`, `static func userMessage(block: String) -> String` (caret prompt v3 adapted: Souffle's voice, same JSON contract, French examples) | corrector |
| `CorrectionDiff` | `CorrectionDiff.swift` | `struct TextEdit { utf16Range: Range<Int>; replacement: String }`; `init(original: String, corrected: String)` (word-level LCS); `changes: [TextEdit]` (in `original`); `highlights: [Range<Int>]` (in `corrected`, for display); `covering: TextEdit?` (one edit from the first to the last change: what accept pastes); `changedWordRatio: Double`; `isEmpty: Bool` | state machine, panel |
| `LiveCorrectionMachine` | `LiveCorrectionMachine.swift` | see below | `LiveCorrectionController` |
| `GhostPlacement` | `GhostPlacement.swift` | `struct ScreenFrame { frame: CGRect; visibleFrame: CGRect }` (AppKit coordinates); `static func origin(panelSize: CGSize, caret: CGRect?, element: CGRect?, screens: [ScreenFrame]) -> CGPoint` (inputs in AX top-left coordinates; flips against the screen whose frame origin is zero; above the caret, below if no room, clamped 8 pt inside the visible frame; element frame if no caret; top-right corner of the first screen if neither) | panel glue |
| `LiveCorrectionAppRules` | `LiveCorrectionAppRules.swift` | `init(overrides: [String: Bool])`; `func isEnabled(bundleID: String?) -> Bool`; `static let alwaysBlocked: [String]` (password managers from `caret:Shell/Denylist.swift:31-37`, never overridable); `static let offByDefault: [String]` (bundle-ID prefixes of terminals and code editors; its own list, not `AppStyle`); on otherwise; nil bundle → off | controller, Caret tab |
| `AcceptKeyRule` | `AcceptKeyRule.swift` | `enum Decision { case swallow, pass }`; `static func decide(keyCode: Int64, flags: UInt64, isAutorepeat: Bool, sourceUserData: Int64, nowNanos: UInt64, armedUntilNanos: UInt64) -> Decision` (swallow only plain Tab, key code 48, no ⌘⌥⌃⇧ and no fn bit, not autorepeat, not carrying `syntheticEventMarker`, `nowNanos < armedUntilNanos`; raw integers so the C callback calls it without AppKit; both instants from `CLOCK_UPTIME_RAW`) | tap callback |
| `TapHealth` | `TapHealth.swift` | `enum Reason { case timeout, userInput }`; `init(maxUserInputDisables: Int = 3, window: Double = 60)`; `mutating func disabled(_: Reason, at: Double) -> Verdict` (`.reenableAtNextArm` / `.giveUp`; a timeout gives up at once); `var hasGivenUp: Bool` | tap thread |
| `ModifierTap` | `ModifierTap.swift` | `init(keyCode: UInt16 = 61, maxDuration: Double = 0.3)` (61 = right ⌥); `mutating func modifier(keyCode: UInt16, isDown: Bool, at: Double) -> Bool` (true = gesture); `mutating func otherKey(at: Double)` (cancels a pending tap: chords never count) | passive key observer |

`LiveCorrectionMachine` (one machine for debounce, request, suggestion and accept, so the states cannot
disagree):
- `struct Timing { idle = 0.8; requestTimeout = 5; suggestionLifetime = 15; armLease = 0.5; maxRewriteRatio = 0.5 }`. All instants are seconds since boot.
- States: `idle`, `typing(since)`, `reading(token)`, `requesting(token, block)`, `showing(suggestion, shownAt)`, `applying(token, swallowedAt: Double?)`.
- `struct Suggestion { token: UInt64; block: TextBlock; corrected: String; diff: CorrectionDiff }`.
- Events, each `-> [Action]`: `keystroke(at:)` (any key but plain Tab), `focusChanged(at:)`, `tick(at:)`, `fieldRead(_: FieldSnapshot?, token:, at:)` (nil: no field, secure, search field or timeout), `replyArrived(token:, reply: CorrectionReply?, at:)`, `requestFailed(token:, at:)`, `acceptGesture(swallowedAt: Double?, at:)` (nil when the gesture was the passive one), `dismissGesture(at:)`, `applyFinished(token:, outcome: ApplyOutcome, at:)`, `suspend()` (dictation, pause, flag off), `resume(at:)` (the next field read is a new baseline: dictated text is never counted as typed).
- `enum Action { readField(token), request(token, TextBlock), cancelRequest(token), show(Suggestion), hide, arm(untilSeconds: Double), disarm, apply(token, edit: TextEdit, expected: TextBlock), replayAcceptKey }`; `edit.utf16Range` is in the block, the glue adds `expected.utf16Range.lowerBound`.
- `enum ApplyOutcome { applied, stale, refused }`.
- Inside it, a small `TypingDebounce` value (own tests): idle reached and at least 3 new words, or a sentence end just before the cursor; counted per field; reset on focus change and on `resume`.
- Rules it owns: one request in flight, cancelled by a keystroke; a reply for an old token is dropped; cursor at 0 in a non-empty field is treated as an unreliable read (Electron) and skipped; nothing shown when `!shouldCorrect`, diff empty or ratio over `maxRewriteRatio`; a dismissed or ignored paragraph is remembered (bounded set of its text) and not re-requested until its text changes; `arm` refreshed on `tick` while showing; a swallowed Tab with nothing valid to apply, or ending `stale` or `refused`, yields `replayAcceptKey` only if no keystroke was observed after `swallowedAt` (otherwise the Tab is dropped and logged: replaying it would put it after keys typed later).
- `var needsTick: Bool`.
- Tests are written as a transition table (state × event → state, actions), one test per row, as in `FnStateMachineTests`.

## Phases

### Phase 1: typing is never slowed by live correction, and its accept key is captured safely (stress-tested)
Services: app
Sensitive: yes (keyboard capture)
Structure: `SouffleCore/LiveCorrection/{AcceptKeyRule,TapHealth,ModifierTap}.swift` (pure, from the core above); `Souffle/LiveCorrection/KeyGate/AcceptKeyTap.swift` (thread, run loop, tap, lease, stats); `Souffle/LiveCorrection/KeyGate/LiveCorrectionKeyObserver.swift` (passive monitors: keystroke, right-⌥ tap, Esc); `Souffle/LiveCorrection/Probe/LiveCorrectionProbe.swift` (dev menu, only with `liveCorrectionProbe`); `scripts/live-correction/taplist.swift`; `Preferences.liveCorrectionEnabled`, `.liveCorrectionKeyTapDisabled`, `.liveCorrectionProbe`; `Log.liveCorrection`. `KeyGate` depends on `SouffleCore` and `PasteInserter.syntheticEventMarker` only; nothing in `Dictation/` imports `LiveCorrection/`.
Interfaces: `AcceptKeyTap(onAccept: @MainActor (_ swallowedAtSeconds: Double) -> Void, onGiveUp: @MainActor () -> Void)`; `.arm(untilNanos: UInt64)` (`CLOCK_UPTIME_RAW`), `.disarm()`, `.stop()`, `.stats() -> TapStats` (`events, swallowed, passed, disables, buckets[6], maxNanos`), `static func replayTab()` (posts a Tab at the annotated-session level with `syntheticEventMarker`); `LiveCorrectionKeyObserver(onKeystroke: (Double) -> Void, onAcceptGesture: (Double) -> Void, onDismiss: (Double) -> Void)` with `start()`, `stop()`.
- [ ] If open question 1 is answered no: skip the three `AcceptKeyTap` tasks, the stress steps S1b to S5 and S8; keep the rest.
- [ ] `LiveCorrectionKeyObserver`: global + local `NSEvent` monitors on `.keyDown` and `.flagsChanged`, ignoring events carrying `syntheticEventMarker` and plain Tab; right-⌥ tap through `ModifierTap`; Esc → dismiss; any other keyDown → keystroke, with `NSEvent.timestamp`.
- [ ] `AcceptKeyTap` thread: a dedicated `Thread` (QoS user-interactive) running its own `CFRunLoop`; the tap (`.cgSessionEventTap`, `.headInsertEventTap`, `.defaultTap`, mask `keyDown` only) is created on that thread at the first `arm`, its source added to that run loop only, and enabled only while armed. The callback's `refcon` points to a state box retained by `AcceptKeyTap` until the run loop has exited.
- [ ] Callback: reads `armedUntil` (unfair lock), calls `AcceptKeyRule.decide`, updates counters and the latency bucket; on swallow sets `armedUntil = 0` and `DispatchQueue.main.async { onAccept(t) }`; no log, no AX, no other allocation. On `tapDisabledByUserInput`: `TapHealth`, re-enabled at the next arm, or given up. On `tapDisabledByTimeout`: given up at once (disable, invalidate the port, remove the source, stop the run loop, `onGiveUp` on main), never re-enabled this session.
- [ ] Lease: while armed, main refreshes `armedUntil = now + 500 ms` every 200 ms; a stuck main lets it expire and Tab passes.
- [ ] Kill switches: `liveCorrectionEnabled` false → nothing created; `liveCorrectionKeyTapDisabled` true → no tap ever, right ⌥ only; menu item "Couper la touche Tab de la correction en direct" stops the tap at runtime; give-up lasts until relaunch.
- [ ] Stats logged every 10 s while the tap exists, counts only: `correction tap events= swallowed= passed= disables= b10us= b50us= b100us= b500us= b1ms= bOver= maxUs=`.
- [ ] `LiveCorrectionProbe` menu (with `liveCorrectionProbe` only): "Armer en continu" (re-arms 100 ms after each swallow), "Rafale" (after a 3 s countdown, posts at the HID level 2,940 `a` and 60 Tabs, one every 50 keys, at about 500 per second, with a probe marker that `AcceptKeyRule` treats as a user key; aborts at once if the frontmost app is not TextEdit, checked before each batch of 50), "Bloquer le thread principal 3 s" (armed first), "Callback lent" (only if `liveCorrectionProbeAllowSlow`: recreates the tap with a separate probe callback that sleeps 1.5 s on the next Tab; the production callback contains no sleep and no probe branch), live counters.
- [ ] `scripts/live-correction/taplist.swift`: prints every tap: pid, process name, enabled, listen or filter, mask, min/avg/max µs.
- [ ] `.claude/socle.json`: add `Sources/Souffle/LiveCorrection/KeyGate/**`, `Sources/Souffle/LiveCorrection/CorrectionInserter.swift`, `Sources/SouffleCore/LiveCorrection/AcceptKeyRule.swift`, `Sources/SouffleCore/LiveCorrection/TapHealth.swift` to the sensitive globs (paths under `apps/macos/` after the monorepo move).
- [ ] If open question 1 is answered yes: rewrite `docs/architecture.md` decision 7 and the rule in `docs/roadmap.md:20` to state exactly what is allowed (the five points of "Tried and failed").
Verification: `./scripts/test.sh --filter 'AcceptKeyRule|TapHealth|ModifierTap'` passes; then the stress protocol below, every pass condition met, results written under it with the date. Phase 2 does not start otherwise.

#### Stress protocol (Mathis runs it live; Claude reads the log)
Setup, before anything:
1. Dead-man in a Terminal: `( sleep 900; pkill -9 -x Souffle ) & disown`. Whatever happens, Souffle dies in 15 minutes, and its tap with it. Re-arm it before each step if the session runs long.
2. Second Terminal: `log stream --predicate 'subsystem == "com.cr0wer35.souffle" AND category == "live-correction"' --level info | tee ~/Desktop/live-correction-stress.log`.
3. `defaults write com.cr0wer35.souffle liveCorrectionEnabled -bool true; defaults write com.cr0wer35.souffle liveCorrectionProbe -bool true`, then launch the bundled app.

| Step | What Mathis does | Pass when |
|---|---|---|
| S0 baseline | `swift scripts/live-correction/taplist.swift` before launching | The script runs with no prompt and lists the taps of other apps; no row for Souffle's pid. If it prompts or prints no latency, stop: the thresholds below then rest on Souffle's own buckets only, which Mathis must accept before going on. |
| S1 idle | Live correction on, nothing armed; types 2 min in TextEdit | `taplist`: no Souffle tap; stats lines absent. |
| S1b disabled tap | "Armer en continu" for 5 s, stop it; `taplist`; types 1 min; `taplist` again | Souffle's tap listed with `enabled` false both times; its `events` counter unchanged by the minute of typing (a disabled tap is out of the event path). |
| S2 armed typing | "Armer en continu", then types prose for 3 min in TextEdit, Tab now and then, plus ⇧Tab, ⌥Tab, ⌘Tab | No permission prompt at arm (if one appears: stop, the tap needs an onboarding step, back to Mathis); no felt lag; plain Tab never reaches the document (probe counter rises), the other combos act normally; `disables=0`; at least 99.9 % of callbacks in `b10us`+`b50us`+`b100us`; `maxUs` under 1,000; `taplist`: Souffle's tap `avg` ≤ 250 µs, `max` ≤ 10,000 µs. |
| S3 burst, lost keys | Empty TextEdit document focused, armed continuously, "Rafale"; then saves and runs `wc -m` and `tr -cd '\t' < file \| wc -c` | Exactly 2,940 `a` in the file; tabs in the file + `swallowed` delta = 60; `disables=0`. |
| S4 held keys | Holds `e` 5 s, then holds Tab 3 s while armed | Every repeat of `e` appears; at most one Tab swallowed, the repeats appear. |
| S5 stuck main | "Bloquer le thread principal 3 s" (armed), types letters and Tab during the 3 s | Letters appear at once; the Tab appears in the document (lease expired, ≤ 500 ms after the block starts); `disables=0`. |
| S6 dictation | Two dictations in Notes (fn held, then double-tap) with live correction on | Both pasted as usual; `swallowed` unchanged. |
| S7 lifecycle | Menu "Couper la touche Tab", then `taplist`; quit, `taplist`; relaunch, arm, `kill -9 $(pgrep -x Souffle)`, `taplist`; `defaults write com.cr0wer35.souffle liveCorrectionKeyTapDisabled -bool true`, relaunch, arm, right ⌥ tap | No Souffle tap after each of the three stops (within 1 s); typing normal after `kill -9`; with the tap disabled, no tap is created and the right-⌥ tap logs `correction accept gesture=option`. |
| S8 forced timeout (optional, last, only with Mathis's go that day) | Dead-man re-armed to 60 s; `defaults write com.cr0wer35.souffle liveCorrectionProbeAllowSlow -bool true`; "Callback lent", then presses Tab once in TextEdit, then types for 30 s | Keyboard back to normal within 2 s of the Tab, and stays normal; log shows `correction tap given up reason=timeout` and no re-enable; `taplist`: no Souffle tap; right ⌥ still accepts. Afterwards `defaults delete com.cr0wer35.souffle liveCorrectionProbeAllowSlow`. |

Failing any step stops the protocol. `liveCorrectionEnabled` goes back to false, the log goes into "Tried and failed",
and the plan continues with the right-⌥ gesture only.

### Phase 2: a corrected version of the paragraph appears next to the cursor (no accept yet)
Services: app
Sensitive: yes (Accessibility read of the focused field; shared Claude request used by dictation)
Structure: core types `FieldSnapshot`, `TextBlock`, `CorrectionReply`, `CorrectionPrompt`, `CorrectionDiff`, `LiveCorrectionMachine`, `GhostPlacement`, `AnthropicRequest` wired; `System/AnthropicClient.swift` (HTTP, thinking fallback, error mapping, extracted from `ClaudeFormatter.swift:42-90`, body and headers from `AnthropicRequest`); `Souffle/LiveCorrection/LiveCorrectionController.swift` (owns the machine, the tick, executes actions); `Souffle/LiveCorrection/LiveCorrector.swift` (prompt + client + parse); `Souffle/LiveCorrection/Suggestion/{SuggestionPanel,SuggestionView}.swift` (Souffle's design system). `LiveCorrection/` depends on `Dictation/Context`, `System`, `SouffleCore`; `AppDelegate` wires dictation start and end to `LiveCorrectionController.suspend/resume` through a closure, so `Dictation/` never imports `LiveCorrection/`.
Interfaces: `FocusedTextReader.readField(window: Int = 2000, budget: Duration = .milliseconds(300)) async -> CorrectionField?` with `struct CorrectionField { snapshot: FieldSnapshot; caretRect: CGRect?; elementFrame: CGRect? }` (nil for no field, secure field, secure input, search field, timeout); `AnthropicClient.send(system: String, userMessage: String, model: FormattingModel, maxTokens: Int) async throws -> String?`, called by `ClaudeFormatter` and `LiveCorrector`; `LiveCorrector.correct(_ block: TextBlock) async throws -> CorrectionReply?`; `SuggestionPanel.show(_: Suggestion, at: CGPoint)`, `.hide()`.
- [ ] `AnthropicRequest` tests first, pinning today's body and headers for Haiku and Opus (thinking, fallbacks, beta header, version); then extract `AnthropicClient`; `ClaudeFormatter` keeps its prompts and calls it; dictation behaviour unchanged.
- [ ] `FocusedTextReader.readField` on the existing budgeted, off-main read (secure checks first, messaging timeout kept), with caret bounds from `kAXBoundsForRangeParameterizedAttribute` (caret's fallbacks: selection, next char, previous char).
- [ ] `LiveCorrectionController`: observer events into the machine; tick every 100 ms only while `needsTick`; actions executed (read, request with cancellation, show, hide); suspended during dictation, on pause and when the flag goes off.
- [ ] Request: Haiku 5.5, effort low, thinking off, `max_tokens` from the block length, timeout 5 s.
- [ ] Panel: the corrected paragraph with the changed words highlighted, the accept gesture hint, never key or main, placed by `GhostPlacement`; reduced motion respected.
- [ ] Log per request: `correction request ms= words= outcome=shown|clean|rewrite|stale|timeout|error`.
States: loading: nothing near the caret (no spinner while typing); empty (nothing to correct): nothing; error: nothing near the caret, one log line, and after three errors in a row the menu bar item shows "Correction en direct : clé refusée" or "Correction en direct : hors ligne"; success: the panel, gone at the next key, at Esc, on focus change or after 15 s.
If Haiku's median `ms=` over 20 requests is above 800: raise `idle` to 1.2 s and tell Mathis before Phase 3; no model change without him.
Verification: `./scripts/test.sh` passes (core suites, `AnthropicRequest` included); `Souffle --render-screens <dir>` writes the suggestion panel image, reviewed; live: three paragraphs with typos in Notes and in Mail → the panel appears within 1.5 s of stopping and disappears at the next key; `log show --last 10m --predicate 'category == "live-correction"' | grep 'correction request'` gives the `ms=` values and no text; one dictation still formats as before.
Out of scope: applying the correction (Phase 3).

### Phase 3: one key applies the correction, only where it changed; ignoring it leaves no trace
Services: app
Sensitive: yes (insertion into other apps, keyboard capture)
Structure: `Souffle/LiveCorrection/CorrectionInserter.swift` (re-read, verify, select range through AX, paste through `PasteInserter`); `LiveCorrectionController` wires `AcceptKeyTap` (or the right-⌥ gesture) to the machine's `arm`, `disarm`, `acceptGesture`, `apply`, `replayAcceptKey`.
Interfaces: `CorrectionInserter.apply(_ edit: TextEdit, expected: TextBlock) async -> ApplyOutcome`; `PasteInserter.insert(_:keepingInClipboard:)` unchanged, called with `false`.
- [ ] Arm while shown (lease), disarm on hide.
- [ ] Accept: re-read the field, require the same paragraph text at the same place, select `expected.utf16Range.lowerBound + edit.utf16Range`, paste `edit.replacement` (transient, previous clipboard restored).
- [ ] `stale` → nothing changed, swallowed Tab replayed; `refused` (selection rejected) → corrected paragraph copied, panel says "Copié — collez avec ⌘V" for 2 s, Tab replayed.
- [ ] Dismissed or ignored paragraph never suggested again until its text changes.
- [ ] Log: `correction accept gesture=tab|option outcome=applied|stale|refused|tab-dropped ms=`.
If select-then-paste misbehaves in an app of the matrix (wrong span, two undo steps, formatting lost outside the span): that app falls back to `refused` (copy + message) through a list in `LiveCorrectionAppRules`, and the result is written here.
Verification: `./scripts/test.sh --filter 'LiveCorrectionMachine|CorrectionDiff'` passes; live matrix in TextEdit, Notes, Mail, Safari (textarea) and Messages: a typo in a paragraph with bold text elsewhere → accept → only the typo changed, bold kept, one ⌘Z restores the original, the clipboard holds what it held before; a letter then Tab typed within 100 ms of each other while the panel is shown → no replacement, the Tab is in the text; `swift scripts/live-correction/taplist.swift` run while a panel is shown and after it hides → Souffle's tap enabled, then disabled.
Out of scope: inline text drawn inside the other app.

### Phase 4: Mathis chooses where live correction runs and pauses it, and it holds a 10-minute session
Services: app
Sensitive: yes (gesture and tap settings)
Structure: `SouffleCore/LiveCorrection/LiveCorrectionAppRules.swift` wired; `Home/Panes/LiveCorrectionPane.swift`; menu bar items; `Preferences.liveCorrectionAcceptGesture` (`tab` | `rightOption`), `.liveCorrectionAppOverrides: [String: Bool]`.
Interfaces: `LiveCorrectionAppRules(overrides:).isEnabled(bundleID:)` checked before every field read; `Preferences.liveCorrectionEnabled` bound to the « Correction en direct » tab toggle.
- [ ] « Correction en direct » tab: on/off, accept gesture, apps seen recently with an on/off each, what is sent and where (paragraph text to Anthropic after a pause; never password fields).
- [ ] Defaults: password managers always off, terminals and code editors off (`LiveCorrectionAppRules.offByDefault`), other apps on, AI chat apps included.
- [ ] "Mettre la correction en direct en pause" in the menu bar.
- [ ] Only if Mathis keeps Slack (open question 2): per-app opt-in that sets `AXManualAccessibility` on that app.
- [ ] `docs/architecture.md`: a live correction section (modules, the key gate, privacy).
States: loading: none (local preferences); empty app list: "Les apps où vous tapez apparaîtront ici."; error: none; success: a toggle takes effect at the next keystroke.
Verification: `./scripts/test.sh --filter LiveCorrectionAppRules` passes; `Souffle --render-screens <dir>` writes the « Correction en direct » tab, reviewed; live, the roadmap's done-when: 10 minutes of typing in Notes, Mail, Safari and Messages (plus the apps kept in open question 2) with live correction on → no felt lag, S3 burst rerun passes, at least 5 corrections accepted, `taplist` shows Souffle's tap `avg` ≤ 250 µs and `max` ≤ 10,000 µs, no `given up` in the log; `log show --last 15m --predicate 'category == "live-correction"' | grep 'correction request' | grep -c -e com.apple.Terminal -e com.1password` prints 0.

## Out of scope
- Text drawn inside the other app's field (true inline ghost text): no cross-app API; the panel next to the caret is the product.
- Autocomplete, rewrite or translate while typing: command mode (fn + ctrl) already rewrites a selection.
- Browser extension for Google Docs and other canvas or contenteditable editors.
- Local model, response cache, rate limiter, Insights counter for corrections: later, if use or bills ask.
- Windows.

## Rollback
`defaults write com.cr0wer35.souffle liveCorrectionEnabled -bool false` (or the « Correction en direct » tab toggle): nothing is created at the next launch, and the toggle tears everything down at once. `liveCorrectionKeyTapDisabled` keeps live correction without any tap. Then revert the PR. No data migration: the new preference keys stay unused.

## Open questions
- Accept with Tab through the isolated tap of Phase 1, which reopens architecture decision 7, or the right-⌥ tap only, with no interception at all? — recommended: the isolated tap. Tab is the gesture the product promises. The five differences remove what froze the Mac: off except while a suggestion shows, main thread never in the path, and Tab passes when main is stuck. It only ships if the stress test passes, and the passive gesture exists anyway. (Mathis)
- The roadmap's done-when names Slack and Orca. Slack gives AX no text today (caret's matrix), and Orca (an agent terminal) is in live correction's off-by-default list. — recommended: judge done-when on Notes, Mail, Safari and Messages. Slack becomes a Phase 4 opt-in experiment (`AXManualAccessibility`, unproven). Orca stays off by default, and you can turn it on in the « Correction en direct » tab. (Mathis)
- Which gesture needs no interception? — recommended: right ⌥ tapped alone. It types nothing, chords are excluded, dictation doesn't use it, and the "alone" rule spares AZERTY ⌥ characters. Click on the panel: no, since the panel would have to accept mouse events. (Mathis)
- Every paragraph typed in an enabled app goes to Anthropic after a 0.8 s pause. — recommended: yes. Password managers and secure fields are never read, terminals and code editors are off by default, apps can be turned off one by one, and the « Correction en direct » tab says so in plain words. (Mathis)
- One PR for the chantier, or Phase 1 alone first? — recommended: Phase 1 in its own PR, merged only after the stress test, so the risky part is reviewed, measured and revertable on its own. Phases 2 to 4 go in a second PR. (Mathis)
