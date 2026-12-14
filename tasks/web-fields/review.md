# Review: correction in web fields

Commit `3770d53`, 2026-12-14, fresh context.

VERDICT: ship: no
MAX SEVERITY: critical
CONFIDENCE: 0.85 (static review: nothing was built, run or opened. Chromium and Electron behaviour comes from their public source: Chromium main plus tags 130 and 138, Electron main.)

Paths are relative to apps/macos. The branch head moved to 3552d54 during the review; none of the files reviewed here changed.

## FINDINGS

**1. [critical] Sources/SouffleCore/LiveCorrection/TextRunMap.swift:42-49, used by Sources/Souffle/Dictation/Context/FocusedTextContext.swift:64. In Chromium, a selection that spans two pieces is read as empty or as other words, so command mode pastes over text Claude never saw.**
- The code assumes each piece reports its own share of the selection. In Chromium it does not:
  - `AXNode::HasVisibleCaretOrSelection` is true only for the node that holds the selection *focus*. Every other piece gives nil or 0.
  - For the focus piece, `AXSelectedTextRange` returns a start relative to the common ancestor and the length of the *whole* selection, unclipped.
- Failure scenario A, empty:
  - In a Gmail draft, select from the start of line 2 to the end of a short last line, then hold fn + ctrl and say « fais plus court ».
  - The focus piece reports a range longer than itself, so `local.upperBound <= run.count` drops it and `selection` is nil.
  - `likelySelection` then gives a bare caret, so `selectedText` is "" while `textBefore` or `textAfter` is not.
  - DictationPipeline.swift:96 therefore skips its ⌘C fallback. Claude is told nothing is selected, and its text replaces the real selection.
- Failure scenario B, wrong words:
  - Pieces are « je te envoie » + bold « le » + « devis demain matin pour la réunion ». Drag forward over « le devis ».
  - The focus piece reports 13..<21, which fits inside it, so `selectedText` is « matin p ». Claude rewrites that and it is pasted over « le devis ».
- Before this commit, the field's own range was right for B on the first line, and only shifted by the uncounted breaks for A.
- TextRunMapTests.swift:52-53 (`locals = [0..<0, 3..<8, 0..<8, 0..<2, …]`) asserts values Chromium does not return, so the test protects nothing. `web-fields/page.html` only tests a collapsed caret.
- Live correction is not affected: it only uses a caret, or a range inside one piece.
- Lead for the fix: the field's own `AXSelectedText` is correct in that case.
- Checked in: TextRunMap, FieldReading, FocusedTextContext, DictationPipeline:60-108, ClaudeFormatter, Chromium `browser_accessibility_cocoa.mm` and `ax_node.cc`.

**2. [critical] Sources/Souffle/LiveCorrection/LiveCorrectionController.swift:261, with Sources/SouffleCore/LiveCorrection/LiveCorrectionAppRules.swift:80-84. Souffle now opens the accessibility tree of Electron password managers that are missing from the block list.**
- `electron.ask` runs for every Electron app where `rules.isEnabled`. `alwaysBlocked` lacks:
  - Proton Pass: `me.proton.pass.electron`
  - NordPass: `com.nordsec.nordpass`
  - Keeper: `com.keepersecurity.passwordmanager` (the list only has `com.callpod.keepermac`)
- The bundle ids come from the Homebrew casks. That Keeper is Electron is from my own knowledge, not checked.
- Failure scenario: live correction is on with default settings. Bring Proton Pass to the front, type a three-word line in a secure note, pause. The note is read and sent to Anthropic.
- The gap in the list is older, but by default these apps exposed nothing (the parent logs `unreadable`). This commit makes it effective. It contradicts the comment « Gestionnaires de mots de passe… jamais lus, quel que soit le réglage ».
- Fields with the secure subrole are still refused.
- Checked in: LiveCorrectionController, LiveCorrectionAppRules, ElectronAccessibility, FocusedFieldRule, Homebrew cask files.

**3. [major] Sources/Souffle/Dictation/Context/AXNode.swift:69-86 and FieldReading.swift:32-37. An unanswered call is read as « no pieces », and the field's wrong positions are then trusted.**
- If the root's multi-attribute call times out, `pieces()` returns `[]`. If `canSet` times out, it returns false. Both lead to `.field`, for which `isTrusted` is true, so `EditableField.readAgain()` (CorrectionField.swift:91) accepts it.
- Failure scenario, third line of a Gmail mail, the page busy for more than 0.25 s because of the paste:
  - `restoreStep` gets the field's shifted caret and answers `.leave(.caretMoved)`. The caret stays behind the correction and the next letters land mid-line.
  - On the cancel path, `cancelSelection` sees a range different from the edit and returns `.cancelled`. The words stay selected and the swallowed Tab is replayed over them.
- The parent commit waited, or returned `cancelledWithoutTab`.
- Same cause: after a timeout the walk goes on, at 0.25 s per remaining sibling (up to 400), with no deadline. `CorrectionInserter` has no budget around it, so the polling limits no longer hold.
- `canAim` is safe here: `string(range) == line` is a real check in Chromium, because that call uses the field's own count.
- Checked in: AXNode, FieldReading, CorrectionField, CorrectionInserter:68-137, ApplyCancelRule.

**4. [major] FieldReading.swift:35. The first piece alone decides whether the pieces are used.**
- Chromium makes `AXSelectedTextRange` settable only on editable nodes. A `contenteditable=false` mention and a list marker (a pseudo-element) are not editable.
- Failure scenario: a message that starts with « @Claire » or with a bullet list, and a mistake on line 2. The reading falls to `.field`, the caret is off by the uncounted breaks, the line is refused and only copied. Phase 3 (« on any line ») does not hold for a very common kind of chat message.
- The bench misses it: its bullets, numbers and mention cases all start with an ordinary paragraph.
- Lead for the fix: look for any settable piece, not the first.
- Checked in: FieldReading, page.html, Chromium `accessibilityIsAttributeSettable`, Blink `HasEditableLevel`.

**5. [major] Sources/Souffle/Dictation/Context/ElectronAccessibility.swift:12-18. An app that does not answer the first time is never asked again.**
- The pid is added to `asked` before the call, and a failure is only logged (`done=false`).
- Failure scenario: Slack is launched and comes to the front while its main thread is busy. The call fails after 0.25 s. Every later return to Slack is skipped, so Slack can stay unreadable until it is restarted, with nothing shown.
- Checked in: ElectronAccessibility, LiveCorrectionController:166-189 and 247-263, `electron_application.mm`.

**6. [major] CorrectionInserter.swift:131-136. Undoing the selection after a key is tried only once, and now needs a much larger reading.**
- `readAgain()` returns nil if the value and the pieces, read in separate calls, straddle an update of the page. That happens just when a key was typed.
- Result: `cancelledWithoutTab`, the words stay selected, and the next key erases them (⌘Z gives them back).
- In native fields too, an unanswered `AXValue` now leaves the words selected; the parent fell back to the known length.
- The focus is retried (`knownFocus`); this reading is not.

**7. [major, medium confidence] AXNode.swift:73-84. The walk asks every descendant for `AXValue` without looking at its subrole.**
- The password guard covers only the focused element.
- Failure scenario: on a login page, select some page text, then dictate or give a command. The focus is the web area, so up to 400 elements are walked, password field included. The parent read only the web area itself.
- Browsers should give a masked value, and the code discards it, but it breaks the rule « Nothing is read from a password field ».
- Not tested live: whether Chrome gives a selection on the web area in that case.

**8. [major] tasks/web-fields/plan.md. Phase 2 went ahead against its own gate.**
- Phase 1 says « Phase 2 does not start otherwise ». The Slack measure is still missing, and so are the wake-up time and the CPU cost.
- The code turns on full accessibility in every allowed Electron app at each launch, and nothing turns it off when the app is set to « Jamais » (it stays until that app restarts).
- The Confidentialité item is still unticked.

**9. [minor] Dead code: ApplyCancelRule.swift:120-121 and 129.** Nothing produces `Positions.unknown` any more; only its test does. The test title « no answer is never taken for a native field » therefore covers nothing real. That guarantee now lives in `FieldReading.init`, untested, and finding 3 shows its hole.

## ANSWERS TO THE SIX QUESTIONS

1. **Wrong range or caret**
   - Selection: I found no way to aim at wrong words on a still page. Repeated text is placed correctly because gaps may only hold spaces, breaks or images. A range over two pieces is refused, and a caret at the start of a piece means no correction.
   - Caret left at a wrong place, or words left selected: yes, findings 3 and 6.
   - Remaining small window: `.pieces` counts as `.exact` without reading the line again after the wait for modifiers (up to 300 ms). A shared page editing that same piece meanwhile would get other words selected for up to 250 ms. The parent already had this on first lines.
   - A letter typed between the reading and the caret write can still be split, as before; the window is a little longer.
2. **Password fields, secure input, blocked apps**
   - For the focused field, the order is the same as in the parent: secure input, subrole and app, then text. Apps in the block list are never asked for their tree.
   - What changed: findings 2 and 7.
3. **Native fields, Safari, textarea**
   - Timeout still 0.25 s. Only the measuring tool changed, from 0.5 to 0.25 s.
   - Native: one more call per reading (attribute names), and the whole value is read again at each selection poll.
   - Safari: later lines are now corrected in place if the page gives the line back exactly.
   - Textarea: goes through `.field` with that same check; correct from reading.
   - Above 400 elements: first line only, as before, after about 400 wasted calls out of the 300 ms budget.
4. **Main thread and logs**
   - No slow call on the main thread. No dictated or typed content logged.
5. **ElectronAccessibility**
   - Enabled later: asked when the app next comes to the front. Relaunched: forgotten, then asked again. Failed the first time: never retried (finding 5).
   - It is also asked while live correction is paused, which reads nothing.
6. **Dead code, duplicates, tests**
   - Dead code: finding 9. No duplicate found by hand.
   - `ApplyCancelTests` is not weakened: the new behaviour is in the plan, and only the `\r\n` case was dropped. The weak test is the one in finding 1.

## UNVERIFIED
- Findings 1 and 4 in a real Chrome. To check in a minute: select two lines of a Gmail draft, fn + ctrl, « fais plus court ».
- Adding only a comma right after a mention would put the caret at the end of the non-editable mention (`TextRunMap.local`). What the page does with the paste there is unknown.
- Time taken by 400 elements on a large Gmail or Notion page: if it passes 300 ms, dictation loses its context there, which it did not before.
- `socle-quality` has no `quality` section for this repo. Duplicates were only searched by hand.
- No project adaptation file (`.claude/socle/reviewer.md`) exists. The sensitive scope is the one you gave.

## ALREADY SEEN
- Finding 3 is the trap « unanswered AX call fails open » (bd79e5d, closed in c7e1563), back in another place. It deserves a test that replays each helper unanswered.
- Finding 6 belongs to « keys typed after select / Cmd+V ».
- Memory updated: two new traps (selection over two pieces, waking Electron password managers) and one addition, in .claude/agent-memory/s-reviewer/. Nothing else in the repo was changed.

## Fixes of 2026-12-14

| # | Severity | What became of it |
|---|---|---|
| 1 | critical | Confirmed in a real Chrome (5 selections of 7 misread), fixed: `WebSelection`, tests seen red first, 9 selections in the bench |
| 2 | critical | Fixed: Proton Pass, NordPass, Keeper and nine others in `alwaysBlocked`, identifiers from the Homebrew casks (Strongbox and Secrets from memory, not checked) |
| 3 | major | Fixed: an element that does not answer stops the reading, whose positions are then not trusted. Not replayed with a page that hangs |
| 4 | major | Fixed: Chromium is told by its own attribute, not by the first piece; a mention first and bullets first are in the bench |
| 5 | major | Fixed: an app that does not answer is asked again the next time it comes to the front |
| 6 | major | Fixed: the field is read again for 250 ms before giving up. Not replayed with a keyboard |
| 7 | major | Fixed: the text is asked of text pieces only |
| 8 | major | Set to « Jamais », or correction turned off: the app's accessibility is turned off again, unless VoiceOver runs. The Slack measure is still to do |
| 9 | minor | Removed |
