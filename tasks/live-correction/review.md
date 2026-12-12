# Review: live-correction

## Review of 2026-12-12

Reviewer: s:reviewer (Opus), fresh context, diff `origin/main...feature/live-correction-modes` (84 files, 5721 lines, phases 1 to 6).

### FINDINGS

- [critical] `LiveCorrectionKeyObserver.swift:96-101` + `CorrectionInserter.swift:14-36`: a plain Tab never cancels an apply in progress, and nothing re-checks before Cmd+V that the focused element is still the field that was read (nor that it is not secure). Scenario: « Automatique », or right after a right ⌥ accept, Tab moves to the next field (possibly a password field) and the correction is pasted there. Breaks "nothing typed into a password field".
- [critical] `CorrectionInserter.swift:24-52`: keys typed while a correction is applied land mid-paragraph (cursor restore stops on cancel after the paste) or replace the selected span (key reaching the app before the passive monitor sets the cancel flag). Worst in « Automatique », re-offered in bd037ae although the plan brings it back "last, when all of this is green".
- [major] `LiveCorrectionMachine.swift:283`, `LiveCorrectionController.swift:264`, `plan.md:114`: "dictated text is never sent" is false; typing three words after a dictation sends the whole paragraph, dictation included.
- [major] `AnthropicClient.swift`, `AnthropicRequest.swift` (22d9795): `effort`, `outputSchemaJSON` and the structured `.cutOff` branch have no caller in this diff. Accepted by the lead: they are the shared client the Notetaker PR uses; merge order makes them live.
- [major] `plan.md:139-160`: the Phase 1 stress protocol (S0 to S8) has no written results, yet the Plume toggle ships the tap. Gate: S0 to S8 pass, results written, before merge (grouped live checks with Mathis).
- [minor] `LiveCorrectionController.swift:478-482`, `CorrectionSpan.swift:67-69`, `GhostPlacement.swift:24,36-37`: accessibility-to-AppKit flip and primary-screen lookup written twice.
- [minor] `SuggestionPanel.swift:43-80`: three `size(...)` functions differ only by their content.

### UNVERIFIED
- Whether an AX selected-range set on an element that lost focus pulls focus back (Notes, Safari, Mail): live only.
- `nm` guard against the probe in a real release binary: no build allowed in review.
- Tap permission prompt (S2), dead-man hypothesis (S1c), password-manager bundle IDs: live only.
- Sensitive list of /ship predates `.claude/socle.json` (KeyGate, CorrectionInserter, AnthropicClient): reviewed against the wider list.

Max severity: critical
VERDICT: ship: no
Ship allowed: no

## Review of 2026-12-12 (second pass, after d4f3331..1b599b9)

Reviewer: s:reviewer (Opus), fresh context. First-review findings: Tab and focus closed before Cmd+V; keys during apply partly closed (select→Cmd+V race deferred to the live protocol); dictation claim closed; shared client and S0–S8 deferred by the lead; both minors closed. Deviations (focus re-check off main, Esc as keystroke) accepted. Rewritten apply tests lose no coverage.

### FINDINGS

- [major] `CorrectionInserter.swift:33-35, 46-70`: `restoreCursor` and `releaseSelection` write an AX selection into the read field after focus may have left it (Tab or click to the next field, possibly a password field). If such a write pulls focus back, the password typed next lands in the plain field. Also `typed == 0` overrides a click's caret in the same field.
- [major] `CorrectionDiff.swift:23` + `plan.md:167-172`: characters typed between Cmd+V and the restore stay at the end of the replacement; a Backspace there leaves the caret mid-paragraph and logs a false reason. The plan's known race names only the select→Cmd+V window.
- [minor] `LiveCorrectionMachine.swift:253-258`: a Tab that reaches the app starts a read in the field it lands in; `focusChanged` would cancel without reading.
- [minor] `LiveCorrectionMachineTests.swift:319`: a test title still says "dictated text is never sent".

### UNVERIFIED
- Whether an AX selected-range write on an unfocused element moves focus back; whether `CFEqual(focused, field.element)` holds in Safari, Mail, Chrome, Electron; swallowed Tabs and passive monitors (S2): live only.
- No `quality` section: duplicates checked by grep.

Max severity: major
VERDICT: ship: yes
Ship allowed: yes

## Review of 2026-12-12 (live fixes)

Reviewer: s:reviewer (Opus), fresh context, `git diff c21e91c..HEAD -- apps/macos` (58b8488, 49be68d, 2195fca, 99a7394, 03afe89, b0ceab4). Second-pass findings: AX writes after focus left closed (every `field.select` in `CorrectionInserter.swift` at 69, 99, 119 and 131 checks `focusMovedAway` in the same off-main pass); Backspace after the paste now leaves the caret and logs `edited after paste`, both windows written in the plan; Tab that reached the app starts no read; test title fixed. 2195fca only adds counters. Undo caret restore: same app (`allowsAccept`), same field (`fieldID`), `readEditableField` refuses secure input and secure fields, `focusMovedAway` on every poll, AX off main, logs carry no text. Nothing uncommitted.

### FINDINGS

- [critical] `CorrectionDiff.swift:50,68`: `keepsLineBreaks` compares only the list of separators (how many, which kind), not where they sit, so a reply that moves a line break passes, gets shown, and the accept pastes it. Checked by compiling `CorrectionDiff.swift` on its own: « Courses pour ce\nsoir acheter du pian » → « Courses pour ce soir\nacheter du pain » gives `keepsLineBreaks` true, ratio 0.29 (under 0.5), covering 15..<36 → `" soir\nacheter du pain"`, and the field ends up « Courses pour ce soir\nacheter du pain »; « abc def\nghi » → « abc\ndef ghi » the same. Several places claim this cannot happen: the commit title (99a7394), the suite header of `CorrectionLineBreakTests.swift` (« n'ajoute, n'enlève ni ne déplace jamais »), the comment above the covering build at line 68 (« mêmes sauts de ligne ») and the requirement ("a reply whose line structure differs is refused"). The prompt asking the model to keep breaks is not a guard. `CorrectionLineBreakTests.diff()` looks for `\n` only in `changes`, never checks where `covering` puts the break, so it does not catch this.
- [major] `CorrectionInserter.swift:65-68` + `ApplyCancelRule.swift` `restoreStep` (first line): after Cmd+V, a focus query that fails is read as « focus moved ». `focusedElement` returns nil when the app does not answer within 0.25 s (`FocusedTextContext.swift:24,96-106`), which makes `focusMovedAway` true. `restoreStep` checks that first, so the restore stops with `.leave(.focusMoved)` → `cancelledAfterPaste`. Scenario: the value read succeeds, then the app is busy with the paste (a long Notes note, an Electron app) for more than 250 ms during the focus query; the caret stays at the end of the replacement, mid-paragraph, and the next keys land there. Before this diff, a polling round that got no answer simply waited. Stopping here buys no safety, since `.wait` writes nothing either; only `.put` needs the focus to be known.
- [minor] `LiveCorrectionMachine.swift:354-364`, `plan.md:232`: ⌘Z after an automatic paste also restores the caret (commit 03afe89 and `Timing.undoWindow` say "accepted or automatic", and so does the brief), but the plan line names only the accept. Write the automatic case into the plan. Weakened tests (`LiveCorrectionAutomaticTests.swift:111,129`): not weakened. The counts went from 3 to 4 and from 1 to 2, so the old implementation fails the new tests. The only new thing they accept is the new action. Its contents are checked on the accept path (`LiveCorrectionMachineTests.undoAfterAccept`).
- [minor] `CorrectionInserter.swift:58-109`: `restoreCursor` and `restoreCaretAfterUndo` contain the same polling loop (read off main, rule, write on `.put`, sleep on `.wait`); one helper that takes the rule would do.

### UNVERIFIED
- Neither fix has been re-checked live yet (`plan.md:231-232`).
- Whether Mail, Safari and Chrome report the selection as `end..<end` right after Cmd+V: if they do not, the caret is never restored (`caretMoved`, logged).
- Whether `CFHash` of the focused element stays stable between the read and the ⌘Z in Safari and Electron apps: if it does not, the undo restore is always skipped (safe).
- A key typed during the single AX round trip between reading the undo state and writing the caret goes into the restored span, then the caret moves to `cursorBefore`. This is the known keys-after-paste race. The window is too short to test without the live protocol.
- How often the focus query fails transiently right after Cmd+V (the major above): live only.
- No `quality` section in `.claude/socle.json`: duplicates were checked by grep.

Max severity: critical
VERDICT: ship: no
Ship allowed: no

## Review of 2026-12-12 (fix pass 2)

Reviewer: s:reviewer (Opus), fresh context, `git diff ce0e109..HEAD` (c8b520d, cd3b317, b58ff06). Nothing uncommitted besides this section.

Closed. The focus major: `ApplyCancelRule.focus` tells three states apart (`onReadField`, `elsewhere`, `unknown`), and secure input always counts as `elsewhere`. `restoreStep` and `undoStep` wait on `unknown`. `pollCaret` writes only on `.put`, which needs `.onReadField`. Every write guard before the paste still goes through `focusMovedAway()` (`CorrectionInserter.swift:45`, `select` at 131, `releaseSelection` at 116), which is now `focus() != .onReadField`. That is the same as before (nil means moved), so nothing is written while the focus is unknown and there is no regression. `focusMovedAway` has no other caller. When the focus stays unknown for the whole budget, the outcome is `.applied` ("paste not seen in time"). That matches the old "paste not seen" path, and `.flash` re-reads the field before drawing. The two previous minors are closed too: one `pollCaret` helper replaces the two loops, and the plan now names the automatic case. Weakened tests: none. `focusMovedAway: true` became `.elsewhere`, which is equivalent, and `kept()` is stricter (it checks where the break lands in the pasted text). The callers `CorrectionFilter`, `LiveCorrectionMachine.replyArrived:208` and `CorrectionAutomatic.split` all read `keepsLineBreaks`, either directly or through `covering == nil`. None of them needs a change.

### FINDINGS

- [critical] `CorrectionDiff.swift:67,71`: the moved line break from the previous critical still passes, gets shown, and the accept pastes it, as soon as one unchanged token sits at the edge of a line. The crossing check fires only under two conditions. The first hunk of line i+1 must start exactly at the line start (`start.original.lowerBound == originalRange.lowerBound`). The last hunk of line i must end exactly at the line end (`previousEnd`). `previousEnd` is also reset by any line with no hunk. So a list marker, a bullet, a number, a `> ` or an indent at the start of the next line defeats the check. So does punctuation at the end of the line, and so does an unchanged line in between. I checked by compiling `CorrectionDiff.swift` on its own and applying `covering` to the typed text (ratio ≤ 0.5 in every case, so the machine shows each one):
  - « - Courses pour ce\n- soir acheter du pian » → « - Courses pour ce soir\n- acheter du pain »: `keepsLineBreaks` true, covering 17..<40 `" soir\n- acheter du pain"`, pasted text = the reply. The same holds with `• `, `> `, `1. `/`2. ` and a two-space indent.
  - « Il faut acheter du pain ce.\nsoir et des pommes » → « Il faut acheter du pain.\nce soir et des pommes »: covering `".\nce "`. Likewise « Courses pour ce soir,\nacheter du pian » → « Courses pour ce,\nsoir acheter du pain ».
  - « abc def ghi\n \njkl mno » → « abc def\n \nghi jkl mno », and the same with `\r\n\r\n`. `TextBlock.around` only splits on two consecutive 0x0A, so both stay in one block.
  - The deliberately narrow case, a word moved from the middle of line i+1 to the end of line i: « Courses pour ce\nacheter soir du pian » → « Courses pour ce soir\nacheter du pain » is accepted, and the field ends up with « soir » on the other line. **It breaks the promise.** The break now sits after a different word. It fails for the same reason as the list variants (the hunk on line i+1 does not start at offset 0), so calling it a deliberately narrow choice also leaves the list and indent forms of the original critical open.
  - Several sentences claim more than the code does: the doc comment at `CorrectionDiff.swift:40-43` (« aucun mot ne passe d'une ligne à l'autre … ou en déplace un »), `Hunk.changesWordCount` at 99-101, the suite header of `CorrectionLineBreakTests.swift` (« n'ajoute, n'enlève ni ne déplace jamais »), the test title `typosAroundBreak` ("as long as no word crosses it") and the title of c8b520d. Only `plan.md:233` describes the narrow rule as it really is.
  - `CorrectionLineBreakTests.moved()` asserts only the two literal strings from the last review, so it passes on this implementation. It needs the prefixed, trailing-punctuation, intermediate-line and mid-line variants, each asserted on the pasted text.
  - Direction (not a fix): decide which words sit next to each break by ignoring tokens that are not words, and treat a word removed on one line and added on another as a crossing. Lines with no hunk must not reset the check.
- [minor] `CorrectionDiff.swift:67-68`: over-refusal on the safe side. A correct reply that adds a word at each edge of a break is refused (« Je suis allé\nplage demain matin » → « Je suis allé à\nla plage demain matin »: `keepsLineBreaks` false). A suggestion is lost; nothing is pasted wrongly.

### UNVERIFIED
- Whether the Notes `AXValue` holds the bullet characters of a formatted list. If it does, the « Courses » note written as a list hits the critical as it is. Lines typed as `- `, `1. ` or `> ` in any plain-text field hit it either way.
- How long a restore can now wait with the focus unknown (25 polls, each up to three AX calls at 0.25 s). This can only be checked live, like both fixes (`plan.md:233`).
- No `quality` section in `.claude/socle.json` (`socle-quality` refuses to run), so duplicates were checked by reading the code: `pollCaret` removes the previous duplicate and adds none.

### ALREADY SEEN
- The critical is the trap `trap-structure-check-counts-only` again: a guard on where breaks sit, defeated here by checking at the edges of the hunks rather than of the words.

Max severity: critical
VERDICT: ship: no
Ship allowed: no
