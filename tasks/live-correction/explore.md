# Exploration: caret

Date: 2026-12-11 · Services: macos (Souffle, `apps/macos/` since the monorepo move), plus the source repo `~/perso/caret` (read only) · Files read: 38

The feature is named live correction (« Correction en direct » in the interface); "caret" below always means the source repo, or the text cursor.
Paths starting with `Sources/`, `Tests/`, `Package.swift` or `scripts/` are relative to `apps/macos/`; `docs/`, `tasks/` and `AGENTS.md` are at the repository root. `caret:` = `~/perso/caret/Caret/Caret/`.

## Where it lives

### In the caret repo (8 milestones, Xcode project, no tests)
- Key capture and pipeline wiring: `caret:Pipeline/InputCoordinator.swift:54-79` (tap creation), `:251-283` (C callback), `:218-243` (AX capture on every keyUp), `:103-203` (correction request lifecycle).
- Accept flag read by the callback: `caret:Pipeline/AcceptArmedFlag.swift:10-24` (lock-protected Bool, no expiry).
- Paragraph around the cursor: `caret:Pipeline/BlockExtractor.swift:14-77` (pure, `\n\n`-delimited, max 200 words).
- AX read: `caret:Pipeline/TextCaptureActor.swift:23-51` (actor), caret rect fallbacks `:56-78`; AX wrappers `caret:Pipeline/AXHelpers.swift:9-117`.
- Debounce: `caret:Pipeline/TriggerEngine.swift:23-95` (actor, `Task.sleep` timer, idle 1.2 s, 5 new words or sentence end).
- LLM: prompt `caret:LLM/CorrectionPrompt.swift:6-57` (JSON `{should_correct, corrected}`, French examples), reply type `caret:LLM/CorrectionResponse.swift:7-15`, Anthropic streaming client `caret:LLM/AnthropicProvider.swift:6-116`, error taxonomy `caret:LLM/LLMProvider.swift:13-89`, LRU+TTL cache `caret:LLM/CorrectionCache.swift:10-53`, token bucket `caret:LLM/RateLimiter.swift:7-34`, SSE parsing `caret:LLM/SSEParser.swift:28-53`.
- "Ghost text": not inline text. A non-activating floating panel above the caret showing the whole corrected paragraph and a `⇥ Tab` hint: `caret:UI/SuggestionPanel.swift:8-29`, `caret:UI/SuggestionView.swift:7-49`.
- Show / hide / accept: `caret:UI/SuggestionPanelController.swift:65-118` (arms the flag when shown, disarms when hidden), accept `:123-167` (AX `setRange` on the paragraph, then synthetic Cmd+V), placement maths `:219-272`.
- Per-app denylist: `caret:Shell/Denylist.swift:29-45` (password managers, terminals); pause `caret:Shell/PauseState.swift`; pause hotkey through passive `NSEvent` monitors `caret:Shell/GlobalShortcutMonitor.swift:46-61`.
- Known app behaviour: `~/perso/caret/docs/04-dev/m2-app-matrix.md:15-25`, `~/perso/caret/docs/02-architecture/input-pipeline.md:41-53`.

### In Souffle (what live correction can reuse)
- Passive keyboard observation, Accessibility only, no interception: `Sources/Souffle/Dictation/Hotkey/FnKeyMonitor.swift:42-54` (global + local monitors on `.flagsChanged`, `.keyDown`); ignores its own synthetic events `:84`; kill switch by user default `:13`, `:36-39`. Validated in `tasks/v1-hardening/plan.md:30`.
- Clock-injected pure state machine pattern, tested: `Sources/SouffleCore/FnStateMachine.swift:11-151`, tests in `Tests/SouffleCoreTests/FnStateMachineTests.swift`.
- AX read off the main thread within a time budget, with messaging timeout and secure-input check: `Sources/Souffle/Dictation/Context/FocusedTextContext.swift:26-36` (budgeted read), `:51-67` (race helper), `:73-81` (secure input + secure subrole), `:95-106` (focused element with 0.25 s messaging timeout and app fallback). Window fixed at 500 characters each side `:22`; no caret rect, no full value.
- Secure field rule: `Sources/Souffle/Dictation/Context/SecureFieldGuard.swift:5-15` (takes a `FocusedTextContext`, rechecks on timeout).
- Paste insertion: `Sources/Souffle/Dictation/Insertion/PasteInserter.swift:20-47` (transient type, restore only if `changeCount` unchanged), synthetic marker `:10`, waits for modifiers `:97-103`, layout-aware key code `:120-143`. No "select a range then paste" helper.
- Claude client: `Sources/Souffle/Dictation/Formatting/ClaudeFormatter.swift:54-90` (HTTP, `anthropic-version` 2026-10-21 `:62`, effort low, thinking disabled with retry `:42-52`), error mapping `:154-190`. The request code is private to the formatter.
- Per-app table: `Sources/SouffleCore/AppStyle.swift:14-17`, `:44-64` (Orca, `com.stablyai.orca`, is `.technical` `:47`).
- Preferences pattern (UserDefaults, typed): `Sources/Souffle/System/Preferences.swift:5-53`. Logs: `Sources/Souffle/System/Log.swift:3-14`.
- Non-activating panel: `Sources/Souffle/Pill/PillPanel.swift:6-26`.
- Dev render modes as launch flags: `Sources/Souffle/App/main.swift:5-24`.

## What depends on it

- Architecture decision 7, `docs/architecture.md:11`: "Souffle never intercepts the keyboard: no active event tap". Same in `tasks/v1-hardening/plan.md:19`, and in its "Tried and failed" `:36` ("retry only if: never"). The roadmap's rule is narrower: "never intercepts the keyboard on the main thread" (`docs/roadmap.md:27`, `AGENTS.md:39`), and step 3 allows a tap on its own thread (`docs/roadmap.md:64`). Any active tap reopens a written decision.
- `FnKeyMonitor` treats every keyDown not carrying `PasteInserter.syntheticEventMarker` as a user keystroke (`FnKeyMonitor.swift:84-86`). Any synthetic key live correction posts (a replayed Tab, a paste) must carry the marker, or it disturbs dictation.
- `PasteInserter.insert` is shared with dictation; changing its signature touches `DictationPipeline`.
- `ClaudeFormatter` is used by dictation and command mode; extracting its HTTP part touches both.
- `AppStyle.forApp` drives formatting style; reusing its table for live-correction rules couples their per-app defaults to formatting styles.
- `.claude/socle.json` sensitive globs cover `Dictation/Hotkey/**`, `Context/**`, `Insertion/**`; a new `LiveCorrection/` folder is not covered.
- CI and `scripts/test.sh` run `SouffleCoreTests` only: anything not in `SouffleCore` is untested by design.

## Constraints

- SwiftPM, Command Line Tools only, swift-tools 6.0, macOS 14 (`Package.swift:1-18`). Caret is an Xcode project with `SWIFT_DEFAULT_ACTOR_ISOLATION = MainActor` and approachable concurrency (`~/perso/caret/Caret/Caret.xcodeproj/project.pbxproj:270-271`): its files rely on implicit main-actor isolation and use `nonisolated` on types; they do not compile as is in Souffle.
- `SouffleCore` has no AppKit (`Package.swift:8`); CoreGraphics geometry (`CGRect.maxY`, `.width`…) needs `import CoreGraphics`: Foundation alone exposes the types without their members (seen building `GhostPlacement`, 2026-12-12).
- No content in logs: no dictated text, context, keys or keys pressed (`Log.swift:3`).
- Nothing read from or written into a password field (`docs/roadmap.md:27-28`).
- The SDK's `CGEventTapInformation` exposes `enabled`, `minUsecLatency`, `avgUsecLatency`, `maxUsecLatency` per tap (`CGEventTypes.h:462-473`, checked in the local SDK on macOS 27.0.1); `kCGEventTapDisabledByTimeout` and `kCGEventTapDisabledByUserInput` exist (`CGEventTypes.h:130-131`).
- Carbon `RegisterEventHotKey` would swallow only one key without a tap, but since macOS 15 Apple rejects hot keys without a modifier other than Shift or Option (Apple developer forums thread 763878, framework engineer's answer). A plain Tab hot key is therefore not available; not tested on macOS 27.

## Known traps

1. Tap source on the main run loop: `caret:Pipeline/InputCoordinator.swift:74`. Any main-thread stall delays every keystroke of the session: the pattern of the 2026-12-11 freeze.
2. Tap always enabled, on keyDown and keyUp, for the app's whole life: `InputCoordinator.swift:56-58`, `:75`. Every keystroke of the Mac transits through caret's process even when nothing is shown.
3. Re-enable after a timeout goes through the main actor and has no limit: `InputCoordinator.swift:255-257`, `:92-96`. If main is stuck, the tap is never re-enabled; if the callback is slow, it is re-enabled forever (the v1 freeze condition).
4. Logging inside the callback on every plain Tab: `InputCoordinator.swift:270`.
5. A main-actor `Task` and a full AX capture per keyUp: `InputCoordinator.swift:279`, `:218-243`. Dozens of AX round trips per second while typing.
6. Typed text logged publicly: `InputCoordinator.swift:228-233` (`text.prefix(80)` with `privacy: .public`).
7. User text in error strings, then logged publicly: `LLMError.malformedResponse` carries the raw body or the model's output (`caret:LLM/AnthropicProvider.swift:44`, `:55`, `:108`; `caret:LLM/LLMProvider.swift:60`, `:62`), logged at `InputCoordinator.swift:208`.
8. AX reads without a messaging timeout (`caret:Pipeline/TextCaptureActor.swift:23-51`, `AXHelpers.swift:89-100`): a hung app blocks the actor for the system default; no `IsSecureEventInputEnabled` check (`TextCaptureActor.swift:26` checks the subrole only).
9. Synchronous AX calls on the main actor at accept and placement: `caret:UI/SuggestionPanelController.swift:127`, `:230`.
10. `replaceSelection` (`SuggestionPanelController.swift:174-195`): fixed V key code (wrong on Dvorak/Bépo), no synthetic marker, no transient type, restores the clipboard without a `changeCount` check (can erase a copy the user made meanwhile). Souffle's `PasteInserter` already fixes all four.
11. Accept replaces the whole paragraph (`SuggestionPanelController.swift:151-163`): pasting plain text over a styled paragraph in Mail or Notes drops its bold, links and lists (not verified live, follows from plain-string paste).
12. Staleness check against `lastContext` (`SuggestionPanelController.swift:90-99`, `:138-145`), which is only refreshed on keyUp: an accept right after a keystroke can compare against an old snapshot.
13. Debounce resets only when the bundle changes (`caret:Pipeline/TriggerEngine.swift:48-55`), not when the field changes; sentence-end detection looks at the last character of the whole field, not before the cursor (`:65`); timers are `Task.sleep` inside an actor (`:70`), not testable without waiting.
14. A dismissed suggestion comes back: nothing remembers that the user ignored a correction for this paragraph; the next idle fires the same request again (`TriggerEngine.swift:76-85` has no such memory).
15. Electron apps: Slack returns no context at all (`~/perso/caret/docs/04-dev/m2-app-matrix.md:22`); selected range often `{0,0}` (`~/perso/caret/docs/02-architecture/input-pipeline.md:43`). The caret engine has no working path for Slack. The roadmap's done-when names Slack and Orca (`docs/roadmap.md:66`).
16. Anthropic request: old `anthropic-version` 2023-06-01 and `max_tokens` 512 (`AnthropicProvider.swift:81`, `:85`); Souffle's formatter already uses the current version and Haiku settings.
17. No tests anywhere in the caret repo: nothing ported from it is proven by a test.

## Patterns

To follow:
- Passive observation through `NSEvent` monitors, with a user-default kill switch: `FnKeyMonitor.swift:34-56`.
- Pure, clock-injected state machine returning actions: `FnStateMachine.swift:75-150`.
- Budgeted AX read off main with messaging timeout: `FocusedTextContext.swift:51-67`, `:95-106`.
- One rule for secure fields: `SecureFieldGuard.swift:9-15`.
- Paste with marker, transient type, guarded restore: `PasteInserter.swift:20-47`, `:106-117`.
- Tolerant, typed error mapping without raw bodies shown to the user: `ClaudeFormatter.swift:154-182` (but note `:76` logs the API error message publicly: it is the API's message, not user text).
- Pure text helper worth porting: `caret:Pipeline/BlockExtractor.swift:14-77`.
- Panel that never takes focus: `caret:UI/SuggestionPanel.swift:9-28`, `PillPanel.swift:14-26`.

To avoid:
- Tap on the main run loop, always on, re-enabled without limit: `InputCoordinator.swift:54-96`.
- Work per keystroke (AX, Task, log): `InputCoordinator.swift:218-243`, `:270`, `:279`.
- Raw bodies in error values: `LLMProvider.swift:55-62`.
- Global state read from anywhere (`Denylist.current()` from UserDefaults inside the capture actor, `caret:Shell/Denylist.swift:22-26`).

## Portable as is / to redo / already in Souffle

| Piece | Verdict | Why |
|---|---|---|
| `BlockExtractor` | Port into `SouffleCore`, with tests | Pure; only `nonisolated` to drop. |
| `CorrectionPrompt` | Port with edits | Replace the "Caret" persona by Souffle's voice, keep JSON contract and French examples; version it. |
| `CorrectionResponse` | Port into `SouffleCore` | Pure Codable; add tolerant parsing (code fences, empty). |
| Denylist data | Port as data into the per-app rules | The list is useful; the global `current()` reader is not. |
| Placement maths | Redo as a pure function | Logic is right (AX top-left to AppKit flip, screen clamp) but buried in a main-actor controller with AX calls. |
| `TriggerEngine` | Redo | Actor + `Task.sleep`, traps 13 and 14. |
| `InputCoordinator` | Redo entirely | Traps 1 to 7. |
| `TextCapture`, `AXHelpers` | Replace by Souffle's `FocusedTextReader`, extended | Souffle's reader has the budget, timeout and secure-input check; it lacks the caret rect and a wider window. |
| `AnthropicProvider`, `SSEParser`, `LLMError` | Do not port | Souffle's `ClaudeFormatter` request code already exists; streaming is not needed for a short JSON reply. |
| `CorrectionCache`, `RateLimiter` | Not needed at first | Debounce plus "do not resend a dismissed paragraph" cover the cost; can come back if bills say so. |
| `SuggestionPanel` / `SuggestionView` | Rewrite in Souffle's design system | Panel config is reusable; view must show the changes, not only the corrected text. |
| accept (`SuggestionPanelController.accept`) | Redo on `PasteInserter` | Trap 10, 11, 12. |
| `AcceptArmedFlag` | Idea kept, redone | Needs an expiry (deadline), lock-free read. |

## Not established

- Whether an active keyboard tap on its own thread, enabled only while a suggestion is visible, ever times out under real load on this Mac: nothing has measured it.
- The system's actual tap timeout value on macOS 27 (not documented in the headers).
- Whether `AXManualAccessibility = true` makes Slack or Orca expose text and selection to AX, and at what cost to those apps.
- Whether selecting a sub-range through `kAXSelectedTextRangeAttribute` then pasting works in Mail, Notes, Safari and Messages (caret's matrix tested capture, not accept, `m2-app-matrix.md:15-25`).
- Whether pasting over a styled range loses formatting in Mail and Notes (trap 11).
- Haiku 5.5 latency and quality on the caret correction prompt (caret used other models).
- Whether a right-Option tap alone is free in Mathis's apps (no app found using it in this reading; not checked live).
- The `CGGetEventTapList` call needs no permission (believed, not checked: not run, by guardrail).

## Questions for the user

- Is reopening architecture decision 7 acceptable for a tap that is off except while a suggestion is shown, or must live correction never intercept a key?
- Slack and Orca in the done-when: Slack gives no text to AX today; Orca is classed as a technical app. Keep them as targets, or judge on Notes, Mail, Safari, Messages?
- Which accept gesture without interception would Mathis use daily (right Option tap, a click on the suggestion, other)?
