---
validated: yes
branch: feature/live-correction
services: macos
track: full
---

# live-correction: Souffle suggests corrections while Mathis types, accepted in one key, without ever slowing the keyboard

## Context
Roadmap step 3, « Correction en direct » (`docs/roadmap.md:58-67`). While Mathis types anywhere,
Souffle shows a corrected version of the paragraph next to the cursor and applies it with one key.
The engine exists in `~/perso/caret` (8 milestones, prefix `caret:` below), but its key capture is the
pattern that froze Mathis's Mac on 2026-12-11: an active event tap on the main run loop, re-enabled
without limit (`caret:Pipeline/InputCoordinator.swift:54-96`). Its "ghost text" is a floating panel
above the caret, not text drawn inside the other app (`caret:UI/SuggestionPanel.swift`). The ground is in
`tasks/live-correction/explore.md`: what ports, what is redone, the 17 traps. Souffle's architecture
decision 7 (`docs/architecture.md:11`) forbids any active event tap; the roadmap and `AGENTS.md` only
forbid one on the main thread (`docs/roadmap.md:27`, `AGENTS.md:39`).
Paths start at the repository root; the sensitive globs of `.claude/socle.json` are relative to `apps/macos/`.

## Decisions
- Accept with Tab through the isolated tap of Phase 1, which reopens architecture decision 7, or the right-⌥ tap only, with no interception at all? → the isolated tap. Tab is the gesture the product promises; the five differences remove what froze the Mac (off except while a suggestion shows, main thread never in the path, tap disabled by its own thread when main is stuck, given up at the first timeout). It ships only if the stress test passes, and the passive gesture exists anyway. (Mathis, 2026-12-12: recommendation accepted)
- The roadmap's done-when names Slack and Orca. Slack gives AX no text today (caret's matrix), and Orca (an agent terminal) is in live correction's off-by-default list. → judge done-when on Notes, Mail, Safari and Messages. Slack becomes a Phase 4 opt-in experiment (`AXManualAccessibility`, unproven). Orca stays off by default, and you can turn it on in the « Correction en direct » tab. (Mathis, 2026-12-12: recommendation accepted)
- Which gesture needs no interception? → right ⌥ tapped alone. It types nothing, chords are excluded, dictation doesn't use it, and the "alone" rule spares AZERTY ⌥ characters. Click on the panel: no, since the panel would have to accept mouse events. (Mathis, 2026-12-12: recommendation accepted)
- Every paragraph typed in an enabled app goes to Anthropic after a 0.8 s pause. → yes. Password managers and secure fields are never read, terminals and code editors are off by default, apps can be turned off one by one, and the « Correction en direct » tab says so in plain words. (Mathis, 2026-12-12: recommendation accepted)
- One PR for the chantier, or Phase 1 alone first? → Phase 1 in its own PR, merged only after the stress test, so the risky part is reviewed, measured and revertable on its own. Phases 2 to 4 go in a second PR. (Mathis, 2026-12-12: recommendation accepted)
- Everything ships under the Souffle brand: the feature is "live correction", « Correction en direct » in the interface. No type, flag, folder, log category or UI text is named Caret; `~/perso/caret` is only the source of the engine (Mathis, 2026-12-11).
- Four correction modes (sur demande, discrète, suggestion, automatique), one per habit, each app can have its own;
  « Discrète » by default; the card is light, in Souffle's style, with only the change and one key (Mathis,
  2026-12-12, on the design boards).
- The passive correction gesture is never the dictation key: right ⌘ when dictation uses right ⌥, right ⌥
  otherwise. The rule lives in the core (`CorrectionGesture.for(dictationKey:)`, table-tested on the three dictation
  keys); the card's hint follows it (lead, 2026-12-12, on Claude's proposal).
- Six categories: accord, conjugaison, accent, typographie, homophone, orthographe (lead, 2026-12-12).
- In `discreet`, the tap is armed and the passive gesture accepts only once something is on screen (underlines, or the
  card when AX can place no underline at all): a Tab never applies a change the user could not see (Claude,
  2026-12-12). When AX can place no underline at all, the card stands in (lead, 2026-12-12).
- No colored bar on the edge of a card: the card stands out by its white background and its shadow (Mathis,
  2026-12-12, rule in `packages/design/AGENTS.md`).
- Learnt words are typed words: ignored counts and the words to leave as they are hold 200 entries each (the oldest
  leave) and are erased with the history or its texts, like recent searches. « Ne plus corriger » never touches the
  dictionary, which is sent and billed with every dictation. « Automatique » is not offered in the interface until it
  does more than « Discrète »; the case stays in the core (lead, 2026-12-12).
- Mathis chose "plans + pure core coded" before validation: the pure core and its tests are written now, nothing is wired, no flag is read (Mathis, 2026-12-12, relayed by the lead).
- Live correction is behind `liveCorrectionEnabled`, off by default. Off means no live-correction object is created: no monitor, no tap, no request (Claude, 2026-12-11).
- The pure core (`apps/macos/Sources/SouffleCore/LiveCorrection/`) may be written and tested before Phase 1's live stress test passes: it makes no system call and is not wired into the app, so it cannot touch input. Nothing that reads AX, posts or intercepts events, calls the network or shows UI starts before Phase 1 passes (Claude, 2026-12-11).
- Keystrokes are observed passively (`NSEvent` monitors, as `apps/macos/Sources/Souffle/Dictation/Hotkey/FnKeyMonitor.swift:42-54`); the field is read through AX only when the debounce fires, never per keystroke (Claude, 2026-12-11; explore traps 5 and 8).
- An accept gesture that needs no interception (right ⌥ tapped alone) is built in every case: it is the only gesture if the tap is refused, and the fallback when the tap is turned off, fails to be created or is given up (Claude, 2026-12-11).
- Accept re-reads the field, checks the paragraph is unchanged, selects only the span from the first to the last change, pastes through `PasteInserter` (marker, transient type, guarded restore), then puts the cursor back where it was, shifted by the length change. Never the whole paragraph, never caret's `replaceSelection` (Claude, 2026-12-11; explore traps 10 to 12; architect review).
- A keystroke while an accept is being applied cancels it before the paste: `PasteInserter` can wait up to 300 ms for modifiers (`PasteInserter.swift:97-103`), and a paste after the user typed would land on a moved selection (architect review, 2026-12-12).
- The Claude request is shared, not duplicated: its body and headers move into a pure, tested `SouffleCore/AnthropicRequest` (test written first, passing before and after `ClaudeFormatter` switches to it), then the HTTP part moves into `System/AnthropicClient` in Phase 2; caret's providers, SSE parser and error type are not ported (Claude, 2026-12-11; architect review).
- The synthetic event marker moves from `PasteInserter.swift:10` into `SouffleCore/SyntheticEvent` so pure rules can compare it; `PasteInserter` and `FnKeyMonitor` use it from there (architect review, 2026-12-12).
- A key Souffle replays or pastes is posted at the annotated-session level with the marker, after session taps, so the live-correction tap never sees it; the stress probe posts at the HID level so its keys go through the tap like real ones (Claude, 2026-12-11).
- ~~The passive observer ignores plain Tab entirely~~ (review of 2026-12-12: a Tab during an apply moved focus, possibly to a password field, and the paste landed there). The observer now passes every plain Tab with its instant; the machine drops only the one the armed tap swallowed (`ApplyCancelRule.plainTabReachedApp`: a tap exists, not a repeat, before the lease end, which the accepting Tab resets to its own instant) and treats any other as a keystroke, so it cancels an apply and dismisses a suggestion. The observer still counts the plain Tabs it sees while armed, for S2 (lead, 2026-12-12).
- Right before Cmd+V, the focused element must still be the field that was read (`CFEqual`), not a password or search field, and secure input off (`ApplyCancelRule.cancelsWrite`); otherwise nothing is pasted and the clipboard is restored. Asked inside the paste guard (lead, 2026-12-12); the AX reads run off the main thread just before it instead, and the guard combines their answer with the cancel flag, so the main thread never waits on another app; what is left between that read and Cmd+V is one hop back to the main thread (Claude, 2026-12-12).
- Once the selection is set and Cmd+V has left, the cursor is put back even if a key cancels in between, shifted by what was typed right after the paste (`ApplyCancelRule.restoreStep`); not if the caret already moved (a click) or the text was edited after the paste. No AX selection is written after the read (the span, the restore, the release after a cancel) if focus left the field read (`ApplyCancelRule.cancelsWrite`): the apply ends `cancelled`, since such a write could pull focus back from a password field (second review, 2026-12-12). A plain Tab that reached the app is a focus change: it cancels, and starts no read in the field it lands in; Escape outside a suggestion or its request is a key like any other; one timestamp records the last key seen (letters, Tab, Escape, ⌘Z), the pause is measured from it, and nothing is accepted if it follows the read (lead, 2026-12-12).
- Time: every decision uses `CLOCK_UPTIME_RAW` (read with `clock_gettime_nsec_np` in the tap) or `NSEvent.timestamp` / `ProcessInfo.systemUptime` (same clock: read side by side they differ by under 1 µs on macOS 27.0.1). `CGEvent.timestamp` is never used for a decision, only for a diagnostic arrival bucket; raw `mach_absolute_time` is never used (its ticks are not nanoseconds on Apple silicon) (Claude, 2026-12-11; architect review).
- The tap's whole life (create, enable, disable, stop, re-enable) happens on its own thread; main only posts requests to that thread's run loop. A timer on that thread disables the tap when the lease expires, so a stuck main leaves no armed tap. Re-enable only if still armed (architect review, 2026-12-12).
- Giving up the tap persists `liveCorrectionKeyTapDisabled = true` and shows it in the menu bar ("Touche Tab coupée — réactiver"); `CGEvent.tapCreate` returning nil also falls back to right ⌥ only (architect review, 2026-12-12).
- Probe code (key bursts, slow callback) is compiled only with `-D LIVE_CORRECTION_PROBE`, set by `LIVE_CORRECTION_PROBE=1 ./scripts/bundle.sh`; `make-dmg.sh` refuses to build with it. It is never in a DMG (architect review, 2026-12-12).
- Per-app rules apply from Phase 2, on the frontmost app's bundle ID, before any AX read: password managers never, terminals and code editors off by default. Phase 4 only adds the tab and the per-app exceptions (architect review, 2026-12-12).
- Live correction's per-app defaults are its own list of lowercased bundle-ID prefixes, matched by prefix and tested, not `AppStyle.technical`: formatting asks "which tone", live correction asks "is prose typed here"; AI chat apps are `technical` for formatting but are where Mathis writes prose prompts (Claude, 2026-12-11; architect review).
- No streaming, no response cache, no rate limiter at first: a short JSON reply, the debounce and "never resend a dismissed paragraph" bound the cost (Claude, 2026-12-11).
- Logs carry counts, durations, outcomes and the app's bundle ID only: no text, no key codes (Claude, 2026-12-11; `apps/macos/Sources/Souffle/System/Log.swift:3`).
- What is never sent: secure fields and secure input, search fields (`AXSearchField`), apps blocked by the per-app rules, blocks under 3 words or without letters (codes, card numbers, IBANs typed in plain fields), blocks cut by the read window (Claude, 2026-12-11).
- Four phases instead of the roadmap's six: "typed-text buffer", "correction requests" and "ghost text overlay" are layers of one user result (a suggestion appears) and merge into Phase 2 (Claude, 2026-12-11).
- Sensitive logic extracted to SouffleCore so it can be tested, since the app target has no tests: `AnthropicError` (status and `URLError` mapping, moved unchanged), `AnthropicResponse` (text, refusal, error from status and body), `AnthropicThinking` (when to turn thinking off, when to retry with it), `FormattingError` and its pill messages; `FieldSnapshot.init(value:cursorUTF16:window:)` (read window), `CaretRect.probes` (caret-rectangle probe order), `FocusedFieldRule` (no password or search field, no field of another app than the frontmost one). `AnthropicClient` keeps only HTTP and logs, `FocusedTextReader` only the AX calls; interfaces unchanged; no test target on the executable (Claude, 2026-12-12: sensitive logic extracted to SouffleCore so it can be tested; validated by the lead).
- Accept prepares the clipboard before selecting the span, then selects, pastes and restores: between the selection and Cmd+V a key typed by the user replaces the span, so nothing but the selection and the last cancellation check sits in that window. `PasteInserter` splits into prepare, paste and discard; dictation's `insert` keeps its signature and sequence (Claude, 2026-12-12, decided by the lead).
- Lock-protected flags use `OSAllocatedUnfairLock`: `Synchronization.Atomic` needs macOS 15 (SDK interface, `@available(macOS 15.0)`), the package targets macOS 14 (Claude, 2026-12-11).

## Hypotheses
Only what the design rests on before any code. What a phase measures, with a fallback written in that
phase, is not assumed here: the tap's latency and permissions (Phase 1), Haiku's latency (Phase 2), AX
select-then-paste and formatting kept (Phase 3), Slack through `AXManualAccessibility` (Phase 4, only if kept).
- A right ⌥ tap alone triggers nothing in Mathis's apps and is not a key he taps by habit (AZERTY ⌥ chords are excluded by the "alone" rule): Mathis's answer at the gate, then S7 and a day of use — to validate
- Killing Souffle (`kill -9`) removes its tap and gives the keyboard back at once: the dead-man of the stress protocol relies on it; checked at S1c, before any step that could slow a key — to validate
- Global `NSEvent` monitors do not receive a keyDown that a session tap swallowed: the design does not depend on it (the observer ignores plain Tab), but S2 logs `observerSawTab=` to know — to validate

## Tried and failed

- 2026-12-13, the guard on the end of the line (`CorrectionRestraint`), twice. First version: cut what the model added, put
  small letters back letter by letter. Showed: « sncf » pasted as « sNCF », a final point slipped in after a space. Second
  version: added words trimmed one by one by edit distance, agreements let through on the model's word. Showed: the last word
  itself deleted when its right correction is long (« pas pk » → « pas », « we should of » → « we should »), « concern »
  completed to « concernées », « jean-Pierre ». Common cause: the guard **edited** the answer and so wrote lines nobody wrote.
  Rule now: at the end of the line a change is **kept or refused whole**, never cut inside. Refused: anything only added
  after what was typed; a change that also brings another word; a word typed so far that the answer only prolongs (except one
  letter the model calls an agreement: « voiture » → « voitures »). Refused at the last word, the line is asked again as soon
  as that word is finished, even when another mistake of the line was corrected meanwhile. Accepted cost: the last word of
  a line left without a space or a sign may keep its mistake. Do not go back to a guard that rewrites inside a change.
  Checked the same evening: judging changes one by one was not enough. A moved word is two changes (« where is it » →
  « where it is »), and refusing one of them lost the word. So the line obtained is checked as a whole, whatever led to it:
  each word is there as many times as in what was typed or in the answer, never fewer than both, never more than both.
  Otherwise the whole answer is refused.
- 2026-12-13, blocks of several lines, corrected with one paste (attempt 3, 49f0668, its word-level guard included).
  Showed live in Notes, typos in the title and in the body: the line break survived, but the paste ran over it and the
  body took the title's style. No guard on the reply can fix that. Mathis's decision the same day: **what is sent and
  corrected is the line of the cursor, never more**. `TextBlock.around` stops at every line break, the between-lines
  guard is deleted, and a reply that contains a line break is refused. Accepted cost: a typo left on a line already
  quitted is not offered until something is typed in it again. Do not go back to multi-line blocks with one paste; one
  paste per line would mean several ⌘Z and more windows for a key typed during a paste.
  Wherever this plan says "paragraph" for what is read, sent or replaced, read "line". The interface keeps
  « paragraphe » : on screen a line is one wrapped row, which would announce less than what is sent.
- 2026-12-13, rewrite limit on words alone (more than half of the words changed = refused). Showed live in Notes once
  blocks were one line: « les enfant sont aller a la plage » has 4 wrong words out of 7, so its correction was refused
  (`outcome=rewrite`). Now `CorrectionDiff.isRewrite` also needs most of the letters changed. First tried as
  letters changed over the whole line (0.7): the words left alone diluted a real rewrite (review "rewrite limit").
  Kept: letters changed over the letters of the changed words only, limit 0.65. Known limits: a translation between
  similar words can pass, a very short phonetic line (« c la vi ») can still be refused.
- 2026-12-13, every departure counted as a refusal (click, screenshot, arrow, other app, 15 s). Showed live in Notes: a
  screenshot hid the underlines for good, and two such departures would have silenced « a » and « les ». Now (Mathis)
  only Esc refuses. Typing on hides and teaches nothing: twice would have silenced « a ». Any other departure also lets
  the line be asked again once a key is typed in it. The underlines stay until something is done (also another Space, the display going to sleep); the card,
  in any mode, still hides after 15 s, since it covers text. Without a time limit, nothing bounded underlines left over
  text that moved by itself (review "refusals"): their text and place are read again every second, they follow their
  words or leave with them, without a refusal.
- 2026-12-13, one reading of every field through its value and offsets. Showed live in Chrome (a mail): the selection was
  refused, so Tab copied the line instead of correcting it, and no word could be placed, so the card replaced the
  underlines. Reported elsewhere (jn-aman/parzr#3, tzachbon/harness-discussion#120): on a Chromium contenteditable
  `AXBoundsForRange` is empty, and `AXSelectedTextRange` does not count the breaks between paragraphs that `AXValue` has,
  so the same offsets can be other words. Done here, for safety only: in a web
  page nothing is pasted unless the very words are selected, and a late selection is waited for up to 250 ms. First tried
  as the whole line selected and checked before the words (049e43b): a key typed right after Tab replaced the whole line
  (review "display and paste check"). Then the words alone were
  selected and recognised by their text (bd79e5d): with wrong offsets, other words stayed selected for 250 ms and the next
  key erased them (review "paste check, fix"). Third time on the same point, so no more selecting to find out: in a web
  page only the first line is selected, where the offsets cannot drift; on any later line the corrected text is copied,
  Safari and Mail included. No answer from the app counts as « do not select ». To do, in its own
  chantier: read, place and select web fields through their text runs (`AXStaticText`), which also fixes the line found
  from the cursor after earlier lines.
- 2026-12-13, at least 3 new words (or a sentence end) before asking a line again. Showed live in Gmail: a pause at the
  sixth word sent the line, typing on cancelled it, and the two last words were not enough to ask again, so the sentence
  was never corrected; the same after a clean answer, a timeout, or underlines typed past. Now every pause asks the line
  if its text has changed. Costs one small Haiku request per pause. Retry only if: that cost is measured as a problem.
- 2026-12-13, consequences of the one-line block (review "one line", ship no). An arrow key counted as typing and the
  baseline after a dictation covered one block: moving to another dictated line sent it. Now only real typing starts a
  read (`TypingKeyRule`), and the first read after a dictation sets every line of the window aside until something is
  typed in it. An arrow, ⌘V, ⌘Z or any other ⌘ or ⌃ shortcut also ends the wait of a key typed just before (review
  "one line, fix": Return then ⌘V at once sent the pasted line); only ⌘S and Esc leave it. Costs: typing then ← within
  the pause offers nothing until the next key; after a dictation, a next line typed without any pause is set aside
  with it until 3 more words. The minimum is 3 words instead of 4:
  short lines (lists, titles) are now blocks of their own. Before `automatic` is ever offered: a line start counts as a
  sentence start in `CorrectionAutomatic`, so it could paste a capital there with no gesture.

- 2026-12-12, guard "an accepted correction never moves a line break", attempt 1 (99a7394): compare the number and
  kind of separators between typed text and reply. Showed: a reply that moves a word across a break keeps the same
  count, so « Courses pour ce\nsoir acheter du pian » → « Courses pour ce soir\nacheter du pain » was pasted (review
  « live fixes »). Retry only as part of a word-level rule.
- 2026-12-12, same guard, attempt 2 (c8b520d): flag a crossing when the last change of line i ends at the line end and
  the first change of line i+1 starts at offset 0. Showed: any unchanged token at an edge (list marker « - », « • »,
  « 1. », an indent, trailing punctuation) or an unchanged line in between defeats it, and a word moved from mid line
  i+1 to the end of line i passes (review « fix pass 2 »). Do not patch a third time: rebuild on words, not offsets —
  diff line by line so no edit spans a separator, and refuse any reply where a word removed on one line is added on
  another line.
- Active `flagsChanged` + `keyDown` tap on the main run loop, always enabled, re-enabled without limit on timeout (Souffle V1, and caret's `InputCoordinator.swift:54-96`) — showed: system-wide keyboard freeze, restart needed, 2026-12-11 (`tasks/v1-hardening/plan.md:36`) — retry only if: never. The tap proposed in Phase 1 differs on five points and needs Mathis's yes (open question 1): own thread and run loop; enabled only while a suggestion is shown (not the app's life; minutes when the underlines are left there, accepted by Mathis, 2026-12-13), and disabled by its own thread when the lease expires; `keyDown` only, callback reads one deadline and returns; never re-enabled after a timeout (given up, persisted); kill switch by user default and by menu. If it fails the Phase 1 stress test once, it is not retried: live correction ships with the passive gesture only.

## Pure core, coded ahead of Phase 1

Coded and tested on 2026-12-12 (`make test`), not wired: every type below exists as described, with `TypingDebounce` as its own internal type.

Pure Swift (Foundation, plus CoreGraphics geometry in `GhostPlacement`; no AppKit, no AX, no clock read: instants are passed in, as in
`FnStateMachine`), in `apps/macos/Sources/SouffleCore/LiveCorrection/` unless noted, tested with Swift
Testing in `apps/macos/Tests/SouffleCoreTests/LiveCorrection/`. Offsets are UTF-16 (the unit AX uses)
and absolute in the field.

| Type | File | Interface | Used by |
|---|---|---|---|
| `SyntheticEvent` | `SouffleCore/SyntheticEvent.swift` (core root) | `static let marker: Int64` (moved from `PasteInserter`), `static let probeMarker: Int64` | `PasteInserter`, `FnKeyMonitor`, `AcceptKeyRule` |
| `AnthropicRequest` | `SouffleCore/AnthropicRequest.swift` (core root) | `static let url`, `static let version`; `static func headers(apiKey: String, model: FormattingModel) -> [String: String]`; `static func body(system: String, userMessage: String, model: FormattingModel, maxTokens: Int, disablesThinking: Bool) -> [String: Any]` (moved from `ClaudeFormatter.swift:57-65`, `:92-103`, behaviour unchanged) | `ClaudeFormatter`, later `AnthropicClient` |
| `FieldSnapshot` | `FieldSnapshot.swift` | `struct FieldSnapshot { bundleID: String?; fieldID: Int?; text: String; textStartUTF16: Int; isClippedBefore: Bool; isClippedAfter: Bool; cursorUTF16: Int }` (`text` is the window read around the cursor, starting at `textStartUTF16` in the field; `fieldID` is the glue's hash of the AX element) | reader, machine |
| `TextBlock` | `TextBlock.swift` | `struct TextBlock { text: String; utf16Range: Range<Int> }` (absolute in the field); `static func around(_: FieldSnapshot, maxWords: Int = 200, minWords: Int = 3) -> TextBlock?` (the line of the cursor; nil if under `minWords`, without letters, over `maxWords`, or touching a clipped edge of the window); `var wordCount: Int` | machine |
| `CorrectionReply` | `CorrectionReply.swift` | `struct CorrectionReply { shouldCorrect: Bool; corrected: String }`; `static func parse(_ modelText: String) -> CorrectionReply?` (tolerates code fences and text around the JSON; nil otherwise) | corrector |
| `CorrectionPrompt` | `CorrectionPrompt.swift` | `static let version: String`, `static let system: String`, `static func userMessage(block: String) -> String` (caret prompt v3 adapted: Souffle's voice, same JSON contract, French examples; the block is content, never instructions) | corrector |
| `CorrectionDiff` | `CorrectionDiff.swift` | `struct TextEdit { utf16Range: Range<Int>; replacement: String }`; `init(original: String, corrected: String)` (word-level LCS); `changes: [TextEdit]` (in `original`); `highlights: [Range<Int>]` (in `corrected`, for display); `covering: TextEdit?` (one edit from the first to the last change: what accept pastes); `isRewrite: Bool`; `isEmpty: Bool` | machine, panel |
| `LiveCorrectionMachine` | `LiveCorrectionMachine.swift` | see below | `LiveCorrectionController` |
| `GhostPlacement` | `GhostPlacement.swift` | `struct ScreenFrame { frame: CGRect; visibleFrame: CGRect }` (AppKit coordinates); `static func origin(panelSize: CGSize, caret: CGRect?, element: CGRect?, screens: [ScreenFrame]) -> CGPoint` (inputs in AX top-left coordinates; flips against the screen whose frame origin is zero; above the caret, below if no room, clamped 8 pt inside the visible frame; element frame if no caret; top-right corner of the first screen if neither) | panel glue |
| `LiveCorrectionAppRules` | `LiveCorrectionAppRules.swift` | `init(overrides: [String: Bool] = [:])`; `func isEnabled(bundleID: String?) -> Bool`; `static let alwaysBlocked: [String]` (password managers, from `caret:Shell/Denylist.swift:31-37`, never overridable); `static let offByDefault: [String]` (terminals and code editors, `co.zeit.hyperterm` and Orca included); lowercased prefixes, case-insensitive prefix match; nil bundle → off | controller (Phase 2), tab (Phase 4) |
| `AcceptKeyRule` | `AcceptKeyRule.swift` | `enum Decision { case swallow, pass }`; `static func decide(keyCode: Int64, flags: UInt64, isAutorepeat: Bool, sourceUserData: Int64, nowNanos: UInt64, armedUntilNanos: UInt64) -> Decision` (swallow only plain Tab, key code 48, no ⌘⌥⌃⇧ and no fn bit, not autorepeat, not carrying `SyntheticEvent.marker`, `nowNanos < armedUntilNanos`; `probeMarker` counts as a user key; raw integers so the C callback calls it without AppKit) | tap callback |
| `TapHealth` | `TapHealth.swift` | `enum Reason { case timeout, userInput }`; `enum Verdict { case reenableIfArmed, giveUp }`; `init(maxUserInputDisables: Int = 3, window: Double = 60)`; `mutating func disabled(_: Reason, at: Double) -> Verdict` (a timeout gives up at once); `var hasGivenUp: Bool` | tap thread |
| `ModifierTap` | `ModifierTap.swift` | `init(keyCode: UInt16 = 61, maxDuration: Double = 0.3)` (61 = right ⌥); `mutating func modifier(keyCode: UInt16, isDown: Bool, at: Double) -> Bool` (true = gesture); `mutating func otherKey()` (cancels a pending tap: chords never count) | passive key observer |

`LiveCorrectionMachine` (one machine for debounce, request, suggestion and accept, so the states cannot
disagree):
- `struct Timing { idle = 0.8; requestTimeout = 5; cardLifetime = 15; armLease = 0.5 }`. Instants are seconds since boot.
- States: `idle`, `typing` (the pause is measured from the machine's single `lastKeyAt`), `reading(token)`, `requesting(token, block, since)`, `showing(suggestion, shownAt)`, `applying(token, swallowedAt: Double?)`.
- `struct Suggestion { token: UInt64; block: TextBlock; corrected: String; diff: CorrectionDiff; cursorUTF16: Int }`.
- Events, each `-> [Action]` (an instant only where the rule uses it): `keystroke(at:)` (any key but plain Tab), `focusChanged()`, `tick(at:)`, `fieldRead(_: FieldSnapshot?, token:, at:)` (nil: no field, secure, search field, blocked app or timeout), `replyArrived(token:, reply: CorrectionReply?, at:)`, `requestFailed(token:)`, `acceptGesture(swallowedAt: Double?)` (nil for the passive gesture), `plainTab(at:swallowable:)`, `escape(at:)`, `dismissGesture()`, `applyFinished(token:, outcome: ApplyOutcome)`, `suspend()` (dictation, pause, flag off), `resume(at:)`.
- `enum Action { readField(token), request(token, TextBlock), cancelRequest(token), show(Suggestion), hide, arm(untilSeconds: Double), disarm, apply(token, edit: TextEdit, expected: TextBlock, cursorAfter: Int), cancelApply(token), copyFallback(String), replayAcceptKey }`; `edit.utf16Range` is absolute in the field; `cursorAfter` is the original cursor shifted by the length change when it was after the span, the end of the replacement when it was inside.
- `enum ApplyOutcome { applied, stale, refused, cancelled }`.
- Debounce: `idle` after the last keystroke → `readField`. A typed line of at least 3 words is asked at every pause once its text has changed since its last answer (2026-12-13; before, 3 new words or a sentence end were needed, see "Tried and failed"). After `resume` (dictation) the next read is a baseline only, so a dictation alone never triggers a request; a paragraph typed into afterwards is sent whole, dictation included (review of 2026-12-12; Confidentialité says so).
- Rules it owns: one request in flight, cancelled by a keystroke; a reply for an old token is dropped; a request older than `requestTimeout` is cancelled; cursor at 0 in a non-empty field is an unreliable read (Electron) and skipped; nothing shown when `!shouldCorrect`, diff empty or `isRewrite`; a line refused (Esc) or given back (⌘Z) is remembered (bounded set of its text) and not requested again until its text changes; when it has, the changes refused there are not shown again (`RefusedChanges`, recognised by the field, the start of the line up to them and the word after them, and forgotten once the field is emptied; reviews of 2026-12-13); a dictated line from which letters were only erased is still a dictated line (`DictatedLines`); `arm` refreshed on `tick` while showing; the card is hidden after `cardLifetime`.
- Accept and its races: a keystroke, a plain Tab that reached the app or Escape during `applying` → `cancelApply` (nothing pasted) and the swallowed Tab is dropped, because the key typed after it is already in the field; `refused` → `copyFallback(corrected block)`; a swallowed Tab with nothing valid to apply, or ending `stale`, → `replayAcceptKey` (`refused` drops it since 2026-12-13: the copy is to be pasted there) only if no keystroke was seen after `swallowedAt`, otherwise dropped. A keystroke right after `applied` is ordinary typing.
- `var needsTick: Bool`.
- Tests as a transition table, one test per row (as `FnStateMachineTests`), including: "Tab then a letter within 100 ms", "a keystroke right after an accept", "reply for an old token", "dictation in the middle of a request", "window not starting at 0".

## Phases

### Phase 1: typing is never slowed by live correction, and its accept key is captured safely (stress-tested)
Services: macos
Sensitive: yes (keyboard capture)
Structure: core `AcceptKeyRule`, `TapHealth`, `ModifierTap`, `SyntheticEvent` (above); `apps/macos/Sources/Souffle/LiveCorrection/KeyGate/AcceptKeyTap.swift` (thread, run loop, tap, lease, stats); `apps/macos/Sources/Souffle/LiveCorrection/KeyGate/LiveCorrectionKeyObserver.swift` (passive monitors: keystroke, right-⌥ tap, Esc, mouse down); `apps/macos/Sources/Souffle/LiveCorrection/Probe/LiveCorrectionProbe.swift` (under `#if LIVE_CORRECTION_PROBE`); `apps/macos/scripts/live-correction/taplist.swift`; `Preferences.liveCorrectionEnabled`, `.liveCorrectionKeyTapDisabled`; `Log.liveCorrection` (category `live-correction`). `KeyGate` depends on `SouffleCore` only; nothing in `Dictation/` imports `LiveCorrection/`.
Interfaces: `AcceptKeyTap(onAccept: @MainActor (_ swallowedAtSeconds: Double) -> Void, onGiveUp: @MainActor () -> Void)`; `.arm(untilNanos: UInt64)`, `.disarm()`, `.stop()` (each forwarded to the tap thread), `.stats() -> TapStats` (`events, swallowed, passed, disables, callbackBuckets[6], arrivalBuckets[6], maxCallbackNanos`); `static func replayTab()` (Tab at the annotated-session level with `SyntheticEvent.marker`) moves to Phase 3, its only consumer (review 2026-12-12); `LiveCorrectionKeyObserver(onKeystroke: (Double) -> Void, onAcceptGesture: (Double) -> Void, onDismiss: (Double) -> Void, onFocusMoved: (Double) -> Void)` with `start()`, `stop()`, `tabsSeenWhileArmed`.
- [x] (n/a: answered yes on 2026-12-12) If open question 1 is answered no: skip the `AcceptKeyTap` tasks, the stress steps S1b, S2 to S5 and S8; keep the rest.
- [x] `LiveCorrectionKeyObserver`: global + local `NSEvent` monitors on `.keyDown`, `.flagsChanged`, `.leftMouseDown`; ignores events carrying `SyntheticEvent.marker` and plain Tab (counted while armed); right-⌥ tap through `ModifierTap`; Esc → dismiss; mouse down → focus moved; any other keyDown → keystroke, stamped with `NSEvent.timestamp`.
- [x] `AcceptKeyTap` thread: a dedicated `Thread` (QoS user-interactive) running its own `CFRunLoop`; the tap (`.cgSessionEventTap`, `.headInsertEventTap`, `.defaultTap`, mask `keyDown` only) is created, enabled, disabled and destroyed only on that thread; main posts blocks to that run loop. `tapCreate` nil → `onGiveUp`. The callback's `refcon` points to a state box retained until the run loop has exited.
- [x] Callback: reads `armedUntil` (unfair lock) and `clock_gettime_nsec_np(CLOCK_UPTIME_RAW)`, calls `AcceptKeyRule.decide`, updates counters and buckets; on swallow sets `armedUntil = 0` and `DispatchQueue.main.async { onAccept(t) }`; no log, no AX, no other allocation. `tapDisabledByUserInput` → `TapHealth`, re-enabled only if still armed, or given up. `tapDisabledByTimeout` → given up at once: disable, invalidate the port, remove the source, stop the run loop, persist `liveCorrectionKeyTapDisabled`, `onGiveUp` on main.
- [x] Lease: while armed, main refreshes `armedUntil = now + 500 ms` every 200 ms; a timer on the tap thread disables the tap once the lease has expired, so a stuck main leaves it off.
- [x] Kill switches: `liveCorrectionEnabled` false → nothing created; `liveCorrectionKeyTapDisabled` true → no tap ever, right ⌥ only; menu item "Couper la touche Tab de la correction en direct" (and "réactiver" after a give-up).
- [x] Stats logged every 10 s while the tap exists, counts only: `correction tap events= swallowed= passed= disables= cb10us= cb50us= cb100us= cb500us= cb1ms= cbOver= maxUs= arr…= observerSawTab=`.
- [x] `LiveCorrectionProbe` (only in a `LIVE_CORRECTION_PROBE` build): "Armer en continu" (re-arms as soon as `onAccept` arrives), "Rafale" (after a 3 s countdown, posts at the HID level 2,940 `a` and 60 Tabs, one every 50 keys, at about 500 per second, with `probeMarker`; aborts if the frontmost app is not TextEdit, checked before each batch of 50), "Bloquer le thread principal 3 s" (armed first), "Callback lent" (recreates the tap with a separate probe callback that sleeps 1.5 s on the next Tab; the production callback has no sleep and no probe branch), live counters.
- [x] `bundle.sh` adds `-D LIVE_CORRECTION_PROBE` when `LIVE_CORRECTION_PROBE=1`; `make-dmg.sh` fails if the binary contains the probe symbol.
- [x] `apps/macos/scripts/live-correction/taplist.swift`: prints every tap: pid, process name, enabled, listen or filter, mask, min/avg/max µs; prints "no taps listed" when the list is empty.
- [x] `.claude/socle.json`: add `Sources/Souffle/LiveCorrection/KeyGate/**`, `Sources/Souffle/LiveCorrection/CorrectionInserter.swift`, `Sources/Souffle/System/AnthropicClient.swift` to the sensitive globs (`SyntheticEvent.swift`, `AcceptKeyRule.swift` and `TapHealth.swift` were added with the core, 2026-12-12).
- [x] If open question 1 is answered yes: rewrite `docs/architecture.md:11` (decision 7), `docs/roadmap.md:27` and `AGENTS.md:39` to state exactly what is allowed (the five points of "Tried and failed").
Verification: `make test` passes (`AcceptKeyRule`, `TapHealth`, `ModifierTap` suites included); then the stress protocol below, every pass condition met, results written under it with the date. Phase 2 does not start otherwise.

#### Stress protocol (Mathis runs it live; Claude reads the log)
Setup, before anything:
1. Optional escape hatch: Remote Login on and an SSH session ready from the phone (`pkill -9 -x Souffle`).
2. Dead-man in a Terminal before each step: `( sleep 120; pkill -9 -x Souffle ) & disown` (60 s for S5 and S8). Whatever happens, Souffle dies, and its tap with it (hypothesis checked at S1c).
3. Second Terminal: `log stream --predicate 'subsystem == "com.cr0wer35.souffle" AND category == "live-correction"' --level info | tee ~/Desktop/live-correction-stress.log`.
4. `cd apps/macos && LIVE_CORRECTION_PROBE=1 ./scripts/bundle.sh`, `defaults write com.cr0wer35.souffle liveCorrectionEnabled -bool true`, then launch `dist/Souffle.app`.

| Step | What Mathis does | Pass when |
|---|---|---|
| S0 baseline | `swift apps/macos/scripts/live-correction/taplist.swift` before launching | Runs with no prompt and lists other apps' taps; no Souffle row. If it prompts, or prints "no taps listed" while other apps are known to tap: the list is not usable, S2 and S4 then rest on Souffle's own buckets only, and Mathis decides whether to go on. |
| S1 idle | Live correction on, nothing armed; types 2 min in TextEdit | `taplist`: no Souffle tap; no stats line. |
| S1b disabled tap | "Armer en continu" 5 s, stop; `taplist`; types 1 min; `taplist` | Souffle's tap `enabled` false both times, its counters unchanged by the minute of typing. |
| S1c kill | "Armer en continu", then `kill -9 $(pgrep -x Souffle)`, types; `taplist` | Typing normal at once; no Souffle tap. Validates the dead-man hypothesis. Relaunch. |
| S2 armed typing | "Armer en continu", types prose 3 min in TextEdit, Tab now and then, plus ⇧Tab, ⌥Tab, ⌘Tab | No permission prompt (if one: stop, onboarding step needed, back to Mathis); no felt lag; plain Tab never reaches the document, the combos act normally; `disables=0`; ≥ 99.9 % of callbacks under 100 µs, `maxUs` < 1,000; `taplist`: Souffle `avg` ≤ 250 µs, `max` ≤ 10,000 µs; `observerSawTab` logged (answers the third hypothesis). |
| S3 burst, lost keys | Empty TextEdit document focused, "Armer en continu", "Rafale"; saves; `tr -cd 'a' < file \| wc -c` and `tr -cd '\t' < file \| wc -c` | 2,940 `a` and 0 tabs in the file; `swallowed` delta = 60; `events` delta ≥ 3,000; `disables=0`. |
| S4 held keys | Holds `e` 5 s, then holds Tab 3 s while armed | Every repeat of `e` appears; one Tab swallowed at most, the repeats appear. |
| S5 stuck main | Dead-man 60 s; "Bloquer le thread principal 3 s"; types letters and Tab during the block | Letters appear at once; the Tab appears in the document (lease expired, tap disabled by its own thread ≤ 500 ms after the block starts); `disables=0`. |
| S6 dictation | Two dictations in Notes (fn held, then double-tap) with live correction on | Both pasted as usual; `swallowed` unchanged. |
| S7 lifecycle | Menu "Couper la touche Tab…", `taplist`; quit, `taplist`; `defaults write com.cr0wer35.souffle liveCorrectionKeyTapDisabled -bool true`, relaunch, arm, right ⌥ tap | No Souffle tap after each stop (within 1 s); with the tap disabled, none is created and the right-⌥ tap logs a `correction accept … gesture=option …` line (from Phase 3: `correction accept app=… gesture=option outcome=none tab=none ms=…` when no suggestion shows). |
| S8 forced timeout (optional, last, only with Mathis's go that day) | Dead-man 60 s; "Callback lent", presses Tab once in TextEdit, types 30 s | Keyboard back within 2 s and stays normal; then either the log shows `correction tap given up reason=timeout`, `liveCorrectionKeyTapDisabled` is true and `taplist` shows no Souffle tap, or no disable was logged at all (the system did not time out at 1.5 s). Either passes; a second slow event never happens. |

Results (Mathis live, Claude reading the log and `taplist`, 2026-12-12, test build with the probe, signed « Souffle Dev »):

| Step | Result |
|---|---|
| S0 | pass: `taplist` ran with no prompt, listed Raycast, Siri, universalaccessd, AXVisualSupportAgent…; no Souffle row |
| S1 | pass: Souffle running, no Souffle tap, no stats line |
| S1b | pass: tap `enabled` false after the arming stopped, counters unchanged by a minute of typing |
| S1c | pass (unplanned): an older dead-man killed Souffle while armed; tap gone at once, keyboard normal (hypothesis 2 validated) |
| S2 | pass on feel and numbers: no lag felt, Tab never in the document, ⇧Tab ⌥Tab ⌘Tab normal, 100 % of callbacks under 100 µs, `maxUs` 77, `observerSawTab=0` (hypothesis 3 answered: the passive monitor does not see a swallowed Tab). **Open: `disables=2`, criterion is 0** |
| S3 | pass: 2,940 `a` and 0 tabs in the document, `swallowed` 60, `events` 3,041, `maxUs` 32. `disables=1`, counted before the burst |
| S4 | pass with space (letters do not repeat on this Mac, accent popup): 26 spaces; held Tab: 1 swallowed, 25 repeats in the document |
| S5 | pass: 42 letters and 9 tabs typed during the 3 s block all in the document, tap stopped after 8 events, `swallowed=0`. `disables=2` |
| S6 | pass: two dictations (held fn, hands-free) pasted as usual, no tap, nothing swallowed |
| S7 | pass: no Souffle tap within 1 s of « Couper la touche Tab », none after relaunch with the tap disabled; right ⌥ logged `correction accept app=unknown gesture=option outcome=none tab=none ms=0` |
| S8 | pass (second branch): one Tab delayed 1.5 s (`arrOver=1`), no `given up` logged, `liveCorrectionKeyTapDisabled` stayed false, keyboard normal after (50 letters, 34 tabs, `maxUs` 38) |

Open point before merge: every run counts 1 to 3 `disables` even idle, with no `given up` (a timeout would have given up),
so they are `userInput` disables, which `AcceptKeyTap.systemDisabled` also counts after our own lease end. Not proven:
the counter keeps no reason. Next: count `disablesTimeout` and `disablesUserInput` apart, then redo S2.

S2 again with the split counter (2195fca), 2026-12-12: 281 events, 10 tabs swallowed, `maxUs` 45, `disables=1`,
`disTimeout=0 disInputOn=1 disInputOff=0`, already there at `events=0`: the one disable comes when « Armer en continu »
is clicked in the menu (macOS disables taps by user input while a menu tracks), before any typing, and the tap is
re-enabled at once (typing counted after). Never a timeout. Settled: the `disables=0` criterion is met by everything but
the probe's own menu, which real use never goes through (a suggestion arms the tap, not a menu). Stress protocol passed.

Failing any step stops the protocol. `liveCorrectionEnabled` goes back to false, the log goes into "Tried and failed",
and the plan continues with the right-⌥ gesture only.

Known race, not fixed (holding keys back with the tap is a structural choice for Mathis; reviews of 2026-12-12): a key
can reach the app before the passive monitor sees it, in two windows. From the AX selection to Cmd+V, it may replace
the selected span. From Cmd+V to the cursor restore, it lands at the end of the replacement: a letter is followed
(the cursor is shifted by it), a deletion is not (the cursor stays, logged `edited after paste`). Before merge, with
S0 to S8, type without pause through Tab and right-⌥ accepts in Notes, Mail and Safari, and hit Backspace fast right
after an accept: no character lost or misplaced, and every accept still pastes (`outcome=applied`; an app giving
another `AXUIElement` for the same field would cancel every accept silently). A Tab to a password field during an
accept: nothing pasted, the clipboard back, and focus stays in the password field.

### Phase 2: a corrected version of the paragraph appears next to the cursor (no accept yet)
Services: macos
Sensitive: yes (Accessibility read of the focused field; shared Claude request used by dictation)
Structure: core types wired (`FieldSnapshot`, `TextBlock`, `CorrectionReply`, `CorrectionPrompt`, `CorrectionDiff`, `LiveCorrectionMachine`, `GhostPlacement`, `LiveCorrectionAppRules`); `apps/macos/Sources/Souffle/System/AnthropicClient.swift` (HTTP, thinking retry, error mapping; body and headers from `AnthropicRequest`); `apps/macos/Sources/Souffle/LiveCorrection/LiveCorrectionController.swift` (owns the machine and the tick, executes actions); `.../LiveCorrection/LiveCorrector.swift` (prompt + client + parse); `.../LiveCorrection/Suggestion/{SuggestionPanel,SuggestionView}.swift` (Souffle's design system). `LiveCorrection/` depends on `Dictation/Context`, `System`, `SouffleCore`; `AppDelegate` wires `DictationController.onActiveChanged` to `suspend`/`resume`, so `Dictation/` never imports `LiveCorrection/`.
Interfaces: `FocusedTextReader.readField(window: Int = 2000, budget: Duration = .milliseconds(300)) async -> CorrectionField?` with `struct CorrectionField { snapshot: FieldSnapshot; caretRect: CGRect?; elementFrame: CGRect? }` (nil for no field, secure field, secure input, search field, timeout); `AnthropicClient(apiKey:).send(system:userMessage:model:maxTokens:timeout: Duration, log: Logger) async throws(AnthropicError) -> String?` with `AnthropicError` (`missingAPIKey`, `keyRejected`, `noCredit`, `overloaded`, `offline` from `URLError`, `timeout`, `server(status)`, `invalidRequest(message)`); `FormattingError` wraps it; `LiveCorrector.correct(_ block: TextBlock) async throws(AnthropicError) -> CorrectionReply?`; `DictationController.onActiveChanged: ((Bool) -> Void)?`; focus sources: `NSWorkspace.didActivateApplicationNotification` and `LiveCorrectionKeyObserver.onFocusMoved` → `focusChanged`; `SuggestionPanel.show(_: Suggestion, at: CGPoint)`, `.hide()`.
- [x] Extract `AnthropicClient`; `ClaudeFormatter` keeps its prompts and calls it; dictation behaviour unchanged (the `AnthropicRequest` tests pin it).
- [x] Per-app rules on the frontmost bundle ID before any read: blocked apps never read, never sent.
- [x] `FocusedTextReader.readField` on the existing budgeted, off-main read (secure checks first, messaging timeout kept), wider window, `textStartUTF16` and clipping flags, element hash as `fieldID`, caret bounds from `kAXBoundsForRangeParameterizedAttribute` (caret's fallbacks: selection, next char, previous char).
- [x] `LiveCorrectionController`: observer and focus events into the machine; tick every 100 ms only while `needsTick`; actions executed (read, request with cancellation, show, hide); suspended during dictation, on pause and when the flag goes off.
- [x] Request: Haiku 5.5, effort low, thinking off, `max_tokens` from the block length, timeout 5 s.
- [x] Panel: the corrected paragraph with the changed words highlighted, the accept gesture hint, never key or main, placed by `GhostPlacement`; reduced motion respected.
- [x] Log per request: `correction request app= ms= words= outcome=shown|clean|rewrite|stale|timeout|error`.
States: loading: nothing near the caret (no spinner while typing); empty (nothing to correct): nothing; error: nothing near the caret, one log line, and after three errors in a row the menu bar item shows "Correction en direct : clé refusée" or "Correction en direct : hors ligne"; success: the panel, gone at the next key, at Esc, on a click, on focus change or, for the card, after 15 s.
If Haiku's median `ms=` over 20 requests is above 800: raise `idle` to 1.2 s and tell Mathis before Phase 3; no model change without him.
Verification: `make test` passes; `apps/macos/.build/debug/Souffle --render-screens <dir>` writes the suggestion panel image, reviewed; live: three paragraphs with typos in Notes and in Mail → the panel appears within 1.5 s of stopping and disappears at the next key; a paragraph typed in Terminal and in 1Password → `log show --last 10m --predicate 'category == "live-correction"' | grep 'correction request' | grep -c -e com.apple.terminal -e com.1password` prints 0; the same log gives the `ms=` values and no text; one dictation still formats as before.
Out of scope: applying the correction (Phase 3).

### Phase 3: one key applies the correction, only where it changed; ignoring it leaves no trace
Services: macos
Sensitive: yes (insertion into other apps, keyboard capture)
Structure: `apps/macos/Sources/Souffle/LiveCorrection/CorrectionInserter.swift` (re-read, verify, select range through AX, paste through `PasteInserter`, restore the cursor); `LiveCorrectionController` wires `AcceptKeyTap` (or the right-⌥ gesture) to `arm`, `disarm`, `acceptGesture`, `apply`, `cancelApply`, `copyFallback`, `replayAcceptKey`.
Interfaces: `CorrectionInserter.apply(_ edit: TextEdit, expected: TextBlock, cursorAfter: Int, isCancelled: @Sendable () -> Bool) async -> ApplyOutcome`; `PasteInserter.prepare(_:keepingInClipboard:) -> Prepared` (text in the clipboard, previous content kept), `.paste(_:if: () -> Bool = { true }) -> Bool` (the closure is checked just before Cmd+V; false restores the clipboard at once) and `.discard(_:)`; `insert(_:keepingInClipboard:)` is prepare, wait for modifiers, paste, so dictation is unchanged. The clipboard is prepared before the span is selected (decision below).
- [x] Arm while shown (lease), disarm on hide.
- [x] Accept: re-read the field, require the same paragraph text at the same place, select `edit.utf16Range`, paste `edit.replacement` (transient, previous clipboard restored), set the selection to `cursorAfter`.
- [x] A keystroke during the accept cancels it before Cmd+V (`cancelled`); `stale` → nothing changed; `refused` → corrected paragraph copied, panel says « Copié — collez avec ⌘V » for 2 s; Tab replayed or dropped as the machine decides.
- [x] Line refused (Esc) or given back with ⌘Z never suggested again until its text changes.
- [x] Log: `correction accept app= gesture=tab|option outcome=applied|stale|refused|cancelled tab=replayed|dropped ms=`.
If select-then-paste misbehaves in an app of the matrix (wrong span, two undo steps, formatting lost outside the span): that app falls back to `refused` (copy + message) through a list in `LiveCorrectionAppRules`, and the result is written here.
Verification: `make test` passes (machine and diff tables); live matrix in TextEdit, Notes, Mail, Safari (textarea) and Messages: a typo in a paragraph with bold text elsewhere → accept → only the typo changed, bold kept, the cursor where it was, one ⌘Z restores the original, the clipboard holds what it held before; Tab then a letter within 100 ms while the panel is shown → no replacement, the letter in place, no stray Tab; a letter then Tab → no replacement, the Tab in the text; `swift apps/macos/scripts/live-correction/taplist.swift` while a panel is shown and after it hides → Souffle's tap enabled, then disabled.
Live check 2026-12-12 (Notes): Tab accept on a two-line block joined the lines (the reply had turned the line break into a space); fixed in 99a7394: the diff runs line by line, a reply whose line breaks differ is never shown (`outcome=linebreaks`), prompt `live-3` asks to keep every line break. Not yet re-checked live.
Live check 2026-12-12 (Notes): one ⌘Z after an accept restored the original but left it selected; fixed in 03afe89: a ⌘Z as the next key, within 30 s, in the same app and field, puts the cursor back where it was before the paste when exactly the restored span is selected, after an accept and after an automatic paste alike (`correction undo caret=restored|skipped`). Not yet re-checked live.
Review of the live fixes, 2026-12-12: a reply that moves a line break across a word (« ce\nsoir » → « ce soir\n ») passed the line check; fixed in c8b520d: when changes touch both sides of a line break and either adds or removes a word, the reply is refused (`outcome=linebreaks`); a typo fixed word for word on each side is still offered. A focus query with no answer right after Cmd+V counted as focus moved and left the caret mid-paragraph; fixed in cd3b317: focus is on the field, elsewhere or unknown, and the caret restore and the undo caret wait on unknown within the same poll budget. Not yet re-checked live.
Review of fix pass 2, 2026-12-12: the moved line break still passed behind a list marker, an indent, a trailing punctuation mark, an unchanged line, or for a word taken mid-line; guard rebuilt on words in 49f0668 (replaces the rule of c8b520d): each line is compared with its own line, and a reply is refused (`outcome=linebreaks`) when a word removed from one line is added on another, or when a change on one line adds more words than it removes while a change on another removes more than it adds (this catches a moved and respelled word only when both lines change their word count). Still offered: a typo fixed on each side of a break, words added on both sides. Refused on the safe side: a word added on one line with a word lost on another, the lost word being a removed duplicate or two words joined (« c est » → « c'est » counts as a lost word); two lines trading the same word (« a »/« à »). Limit, still open: a moved and respelled word can still change line when one of the two lines keeps its word count in every changed hunk (examples: « ce ce\nsior » → « ce soir\n », « à le\nmarshé » → « au marché\n », token split/merge « acheter\n3pommes » → « acheter 3\npommes »); the reply is then offered and pasted on accept. Closing it, e.g. by refusing a word removed on one line that is similar (edit distance ≤ 2 or prefix/suffix) to a word added on another, is Mathis's call — review 2026-12-12 tried it on 19 pairs: 5 of 7 holes closed, 12 correct replies kept. Not yet re-checked live.
Superseded 2026-12-13: that guard is deleted, the block is now the line of the cursor (see "Tried and failed").
Out of scope: inline text drawn inside the other app.

### Phase 4: four ways to correct, « Discrète » by default
Mathis, 2026-12-12, on the boards « Correction · quatre façons » and « la bulle et les règles »
(https://claude.ai/artifact/21vuNdv2GrkNwX6WuiSZmM): one mode per habit, « Discrète » by default, a light card in
Souffle's style (no black), « vraiment épuré ».
Services: macos
Sensitive: yes (what is read and sent, the accept gesture)
Structure: core `CorrectionMode` (the four modes, `discreet` by default; `automatic` behaves as `discreet` until Phase 6, and is not offered until then),
`CorrectionSpan` (what is underlined, the category per span, the hover hit test, the underline rectangle rules),
`CorrectionGesture` (the passive key: never the dictation key), `CorrectionReply.changes`, the machine taking a mode;
`apps/macos/Sources/Souffle/LiveCorrection/Underline/UnderlineOverlay.swift` (transparent, click-through, never-key
panel above the field: dotted lime underlines, the one-second lime flash), `.../Underline/UnderlineView.swift` (what
the overlay draws, also used by the render), `.../LiveCorrection/NonKeyPanel.swift` (shared by the card and the
overlay),
`.../Underline/UnderlineHover.swift` (mouse position polled every 50 ms and a passive scroll-wheel monitor, both only
while underlines show); `SuggestionView.Content.change` (the short hover card); `FocusedTextReader.underlineRects`
(AX bounds per range, through the same guarded read as `readField`); `Preferences.liveCorrectionMode` (one global mode,
`discreet` by default, until Phase 5's per-app modes). `Underline/` depends on `SouffleCore`, the design system and
`NonKeyPanel` only.
Interfaces: `CorrectionMode(storedValue:)`, `.default`; `LiveCorrectionMachine(timing:mode:)`, `.shown(token:at:)`
(arms the tap once something is on screen), `CorrectionSpan.spans(of: Suggestion)`,
`.index(at: CGPoint, in: [CGRect?])`, `.underlineRect(span:firstCharacter:)`,
`.screenRect(fromAccessibility:primaryScreenHeight:)`; `Action.flash(ranges:in:)` (the corrected paragraph to check); `CorrectionGesture.for(dictationKey:)`
with `keyCode`, `label`, `isDown(modifierRawValue:)`; `FocusedTextReader.underlineRects(for ranges: [Range<Int>],
in expected: TextBlock, fieldID: Int) async -> [CGRect?]?` (nil if the focused field changed, the paragraph is no
longer there as read, or over budget: nothing is shown; nil per range AX cannot place on one line);
`UnderlineOverlay.show(_ rects: [CGRect?])`, `.flash(_ rects: [CGRect?])`, `.hide()`;
`UnderlineHover(onHover: (Int?) -> Void, onScroll: () -> Void)` with `start(rects:)`, `stop()`.
- [x] `SouffleCore/LiveCorrection/CorrectionMode`: `onDemand` | `discreet` | `suggestion` | `automatic`, the machine's
  behaviour per mode, table-tested. Phases 2 and 3 are the `suggestion` mode.
- [x] `onDemand`: nothing is read or sent until the correction key (right ⌥, or right ⌘ when dictation uses right ⌥)
  is tapped alone; then the paragraph is read, corrected and
  applied in place (Phase 3's inserter), the changed words flash lime for one second, one ⌘Z undoes.
- [x] `discreet` (default): after the pause, each changed span gets a dotted lime underline drawn in Souffle's own
  click-through overlay window, positioned with `AXBoundsForRange` per span (pure span list from `CorrectionDiff`,
  tested). Underlines vanish at the next keystroke, scroll, window move or app switch. One gesture applies every change
  of the paragraph, the one the card shows (as in Phase 3): Tab through the armed tap, or the correction key
  (`CorrectionGesture`) only when there is no tap; hovering an underline (mouse position polled while
  underlines show, never a tap) shows the light card for that word: « envoi → envoie · conjugaison », « ⇥ corriger ».
- [x] The reply carries a short French category per change (« accord », « conjugaison », « accent »,
  « typographie », « homophone »), parsed and tested in `CorrectionReply`; the card shows it.
- [x] Render: underlines and the hover card on a sample field, reviewed against the board.

### Phase 5: per-app modes and the rules that keep it from being annoying
Services: macos
Sensitive: yes
Structure: core `LiveCorrectionAppRules` (a choice per app: `AppChoice` `.never` | `.mode(CorrectionMode)`, and a
default mode), the machine's `setMode` and `Action.ignored`, `CorrectionMemory` (ignored count per typed word),
`CorrectionFilter` (drops silenced and dictionary words before the machine sees the reply), `CorrectionStepBack`;
`Preferences.liveCorrectionAppChoices` (`[bundleID: "never" | mode]`), `.liveCorrectionPausedUntil`,
`.liveCorrectionRecentApps` (12 at most: ID, name, last seen), `.liveCorrectionSteppedBack`; core `LearnedWords`
(ignored counts and « Mots à laisser tels quels », 200 each at most, cleared with the history or its texts); no migration (no per-app choice was stored before). `LiveCorrectionController`: the mode
follows the frontmost app (`setMode` on activation), the pause suspends the machine until it ends, ignored suggestions
feed the memory and the step-back rule, the reply goes through the filter. Only the hover card takes the mouse (never
the underline overlay; never key, never activates Souffle), and stays while the mouse is on it: its right click offers
« Ne plus corriger ce mot », which adds the typed word to the local « Mots à laisser tels quels » (never the dictionary,
sent and billed with every dictation), read only by `CorrectionFilter`.
`apps/macos/Sources/Souffle/Home/Plume/CorrectionSection.swift` and `PlumeSection.correction` (« Correction »): on/off
toggle (the section's content scrolls under its sentence, like Raccourcis; creates or tears down the controller at once, through a `HomeModel` callback to `AppDelegate`), the default mode
as cards in `ChoiceCard` (three: « Automatique » is not offered until Phase 6) (`ToneCard` extracted, look unchanged), recently seen apps each with a menu (the offered modes + « Jamais »), the words to leave as they are with a cross to
remove each, what is sent and where.
Icon `SouffleAnimation.iconCorrection`, provisionally the `iconStyle` file until the lead draws `icon-correction`.
Menu bar, reread on each opening (`menuNeedsUpdate`): « Correction en direct : <mode> » (disabled, the frontmost app's
mode), « Pause pendant 1 heure » or « Reprendre », « Jamais dans <app> ». `docs/architecture.md`: a live correction
section. Slack (`AXManualAccessibility`) is out of Phase 5 (lead, 2026-12-12).
- [x] Each app can have its own mode (`Preferences.liveCorrectionAppChoices`, « Jamais » being a choice); password managers, terminals and code editors as today.
- [x] The « Correction » tab of the « Plume » page (Dictionnaire, Raccourcis and Style are merging into « Plume »,
  Mathis 2026-12-12): on/off, default mode, apps seen recently with their mode, what is sent and where.
- [x] Menu bar: « Correction en direct » with the current app's mode, « Pause pendant 1 heure », « Jamais dans <app> ».
- [x] Learns: a change ignored twice for the same word is no longer proposed; dictionary words are never touched;
  « Ne plus corriger ce mot » (right click on the card) adds it to the local words to leave as they are. Pure, tested.
- [x] Steps back: everything ignored for 10 minutes in one app switches that app to `onDemand` and says so once.
  Pure, tested.
- [x] `docs/architecture.md`: a live correction section (modules, the key gate, the overlay, privacy).
Verification: `make test`; render of the « Correction » part of Plume reviewed (1000 × 660, large), the menu's titles
listed in the report (an `NSMenu` does not render off screen); live, the roadmap's done-when:
10 minutes of typing in Notes, Mail, Safari and Messages in `discreet` mode → no felt lag, S3 burst rerun passes,
at least 5 corrections accepted, `taplist` shows Souffle's tap `avg` ≤ 250 µs and `max` ≤ 10,000 µs, no `given up`.

### Phase 6: `automatic`, only for what is sure
Services: macos
Sensitive: yes (text changed without a gesture)
Structure (Claude for Mathis, 2026-12-12): core `CorrectionAutomatic` (pure, table-tested): from a suggestion, the
sure changes, the paragraph with only those applied (`CorrectionFilter.rebuild`, shared, not copied) and the
suggestion for the rest (`CorrectionDiff(original: partial, corrected: full)`, same token). Sure, to begin with
(lead, 2026-12-12): the model's category is « accent » or « typographie » and the change's shape confirms it, the
category alone never decides, an unknown category is never sure: accents only (same letters once accents are folded),
the typographic apostrophe, non-breaking spaces, a capital at the start of a sentence. No comma added alone, no
« accord » (an agreement can change the meaning, it stays underlined). For the same reason, an accent that turns one
word into another stays underlined: a short list of French homographs (a/à, ou/où, la/là…), a final e → é (mange /
mangé), a word already accented (Claude, 2026-12-12). Only changes wholly before the last `.`, `!`,
`?` or `…` that precedes the cursor and is followed by a space or the cursor (« 3.5 », « exemple.com » finish
nothing); the sentence being typed is never touched. Non-breaking spaces are only put or swapped in, never removed,
and a breaking space is never added. Words of the app's « not alone » list
are never sure. The machine in `automatic`: on the reply, the sure changes go through the accept path (`.apply`, a
keystroke cancels before the paste), then `.flash` on them and, once the flash is over, the rest as `discreet`
underlines (armed only after `shown`); with no sure change, `discreet` as is. A refused selection copies nothing.
⌘Z (⌘ alone, recognised by its character, not its key code: on AZERTY key code 6 is W) as the first key after an
automatic paste, in the same app, within 30 s: the app's own undo gives the text back (Souffle types nothing), the
paragraph is not asked again, the rest leaves without counting as ignored, and every typed word of that paste joins
the app's « not alone » list. `LearnedWords` gets that third list (per app, 200 entries at most, oldest out, erased
with the history or its texts). The observer reports ⌘Z (`UndoKeyRule`, core); the controller keeps the list in the
machine. The « Automatique » card and per-app choice come back last, when all of this is green, with « Fautes sûres
corrigées seules, ⌘Z rend votre texte. »
Interfaces: `CorrectionAutomatic.split(_ suggestion: LiveCorrectionMachine.Suggestion, neverAlone: [String]) -> Split?`
(`Split.alone: Suggestion`, block → partial paragraph; `Split.rest: Suggestion?`); `LiveCorrectionMachine.neverAlone:
[String]`, `.applyFinished(token:outcome:at:)`, `.undo(at:)`, `Action.undoneAlone(Suggestion)`, `Timing.flash` (1 s), `Timing.undoWindow` (30 s); `UndoKeyRule.isUndo(characters:
flags:)`; `CorrectionAutomatic.undoneWords(_:)` (the words ⌘Z records are the ones `split` checks: for a space or an insertion,
the word before it); `LearnedWords.neverAlone(in:)`, `.keepFromAutomatic(_:in:)`. « Automatique » is not offered: the review of
2026-12-12 found keys typed during an apply could land mid-paragraph, worst without a gesture. It stays out of
`CorrectionMode.offered` (a stored `automatic` reads as « Discrète ») until the live checks below pass; its code and
tests stay (lead, 2026-12-12).
- [x] At the end of a sentence, only sure changes (above) are applied on their own; the corrected words flash; ⌘Z
  gives the text back and the words are then never auto-corrected again in that app. Everything else falls back to
  `discreet` underlines.
- [ ] Live: 10 minutes in Notes, no wrong automatic change.
Verification: `make test`; live, with Mathis's grouped checks: 10 minutes in Notes, no wrong automatic change; ⌘Z
gives the text back in Notes, Mail and Safari (one undo step); an automatic paste while typing continuously never
loses or misplaces a character (lead, 2026-12-12, the risk of a paste without a gesture).

### Phase 7: the cards show what each mode does (asked by Mathis, 2026-12-14)
Services: macos
Sensitive: no
Interfaces: none
« un truc joli, c'est toujours plus parlant que du texte »: each card of Réglages › Correction types the same sentence with
the same mistake, and plays what its mode does with the app's own underline, suggestion and highlight. The sentence that
said it stays on hover and for VoiceOver. Still with « Réduire les animations ». The stress probe's menu is a test tool:
normal builds never had it, and test builds leave it out from now on.
- [x] `CorrectionDemo` in the three cards; redrawn only when the picture changes.
Verification: `--render-screens` (`correction-demo`, `settings-correction`); the live view filmed off screen.

- [x] « Suggestion » becomes the default mode (Mathis, 2026-12-14: « par défaut, moi, je veux que tout soit en Suggestion »).

## Out of scope
- Text drawn inside the other app's field (true inline ghost text): no cross-app API. The `discreet` underlines are
  drawn in Souffle's own transparent overlay above the field, never inside it.
- Autocomplete, rewrite or translate while typing: command mode (fn + ctrl) already rewrites a selection.
- Browser extension for Google Docs and other canvas or contenteditable editors.
- Local model, response cache, rate limiter, Insights counter for corrections: later, if use or bills ask.
- Windows.

## Rollback
`defaults write com.cr0wer35.souffle liveCorrectionEnabled -bool false` (or the « Correction en direct » tab toggle): nothing is created at the next launch, and the toggle tears everything down at once. `liveCorrectionKeyTapDisabled` keeps live correction without any tap. Then revert the PR. No data migration: the new preference keys stay unused. The core commits (`SyntheticEvent`, `AnthropicRequest`) change no behaviour and can stay.

## Open questions
- None: Mathis answered all of them on 2026-12-12 (see Decisions) and validated the plan.

