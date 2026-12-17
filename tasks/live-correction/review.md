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

## Review of 2026-12-12 (line-break guard rebuilt)

Reviewer: s:reviewer (Opus), fresh context, `git diff 0d3b00d..HEAD` (49f0668, 4099b86). Nothing uncommitted besides this section.

Closed. Every failure case from fix pass 2 is now refused. I checked this by compiling `CorrectionDiff.swift` on its own and applying `covering`. The cases: list markers « - » « • » « > » « 1. », a two-space indent, punctuation at the line edge in both directions, an unchanged line between (`\n \n`, `\r\n\r\n`), the mid-line move, the exact move « abc def\nghi » and the respelled move « ce\nsior acheter du pian ». All give `keepsLineBreaks` false and `covering` nil, with a ratio of 0.5 or less, so only the new rule refuses them.

Why the rule works. An exact move is always caught. A word that leaves line A lowers its count there and raises it on line B. Each line is diffed against its own line, so the word must show up in A's removed words and in B's added words (rule 1, case ignored). A respelled move is caught whenever A's net word count drops and B's rises, because some hunk then loses words and another gains them (rule 2).

The previous minor is closed too: « allé\nplage » → « allé à\nla plage » is offered. Callers are unchanged and still right:
- `LiveCorrectionMachine.replyArrived:208` refuses before any of the four modes, « Sur demande » included.
- `CorrectionFilter.apply:14` returns a refused reply as it is. A subset of per-line changes cannot add a move.
- `CorrectionAutomatic.split:31-43` rebuilds from per-line changes and re-diffs.
- `LiveCorrectionController.swift:428-430` logs `linebreaks`.

Weakened tests: none. `moved()` and `kept()` now take parameters and assert on `covering` and the pasted text. `typosAroundBreak` checks the exact edit. The `\n` variant moved to `wordsStay` with `pasted == reply`. `oneLine` and `diff()` are absorbed with stricter assertions. The filter test adds the list case.

### FINDINGS

- [major] `CorrectionDiff.swift:104-111`: a moved word that is also respelled still changes line, in more forms than the one declared.
  - The rule misses any move where one of the two lines has no hunk that changes its word count.
  - I checked by compiling on my own and dumping `hunksByLine`. Each case below gives `keepsLineBreaks` true, a ratio of 0.5 or less, and pasted text equal to the reply.
    - The declared case: « Courses pour ce ce\nsior acheter du pain » → « Courses pour ce soir\nacheter du pain ».
    - Its mirror, where an added word fills the old line: « Courses pour ce\nsior pain » → « Courses pour ce soir\ndu pain » (L0 +soir, L1 −sior +du).
    - A contraction that frees a slot: « Je vais à le\nmarshé demain » → « Je vais au marché\ndemain » (ratio exactly 0.50).
    - Token splits and merges: « Il faut acheter\n3pommes » → « Il faut acheter 3\npommes », and « Courses pour ce\nsior acheter » → « Courses pour cesoir\nacheter ».
    - An alignment pairing: « Le chat dor\nsur le canapé (vert) » → « Le chat\ndort sur canapé (vert) ». The LCS matches spaces, so L1 becomes −sur +dort and −le +sur. The moved word replaces nothing; an unrelated deletion on the same line hides it.
  - Failure scenario: the break ends up after another word. In « Sur demande » this is pasted with no preview. In « Discrète », the default mode, the underlines do not show where the break will land, and the hover card shows the changes, not the break, so the user accepts with Tab without seeing it. ⌘Z undoes it. « Automatique » is not offered.
  - Why major and not blocking: every case needs four things together:
    - a break typed in the middle of a phrase;
    - a model that ignores the prompt's keep-the-breaks rule;
    - a respelled word;
    - a second change that balances the count.

    Nothing is lost and nothing touches the sensitive scope.
  - Direction, not a fix: a third sign. Refuse when a word removed on one line nearly matches a word added on another line, for example edit distance ≤ 2 at length ≥ 3, or one word being a prefix or suffix of the other.
    - Run as is in the scratchpad, it flags 6 of the 7 holes above; it misses « cesoir ». It also refuses one correct reply: the same typo fixed on two lines (« pomes\n… pomes » → « pommes\n… pommes »).
    - With an exclusion, it flags 5 of the 7 and misses « 3pommes » and « cesoir ». The exclusion: ignore the pair when either word is matched by a similar word on its own line. It then keeps all 12 correct replies tried: the `wordsStay` cases, « demain\nmidi » → « demain\nà midi », « serai\nla » → « serai\nlà », « enfant…\nparti » → « enfants…\npartis » and the « pomes » pair.
    - Neither version closes split and merge.
- [major] `CorrectionDiff.swift:102-103`, `plan.md:245`, the body of 49f0668, and the test title `CorrectionLineBreakTests.swift` `moved` ("A reply that moves a word to another line is refused"): these sentences understate the hole.
  - The comment and the plan give the limit as « il y prend la place d'un autre » on the new line. The mirror, the contraction, the split and merge, and the LCS pairing above are not that.
  - « rien ne le distingue de deux corrections sans lien » is false. Word similarity separates them (previous finding).
  - The commit says rule 2 "covers a moved word that is also respelled", and the test title makes a general claim.
  - Write the limit as it really is: either line keeps its word count in every changed hunk. Or close it.
- [minor] `CorrectionDiff.swift:100-101`, `plan.md:245`: one safe-side cost is not listed. `Hunk` counts « c est » → « c'est » (and « aujourd hui » → « aujourd'hui ») as a lost word. Together with a word added on another line, the reply is refused. Checked: « Je pense que c est bien\nOn part demain » → « Je pense que c'est bien.\nOn part demain matin » gives `keepsLineBreaks` false. A suggestion is lost; nothing is pasted wrongly.

### UNVERIFIED
- The brief gave no `sensitive` globs and no `weakened_tests` list. I read every edited test against its old version.
- `socle-quality` refuses to run: there is no `quality` section in `.claude/socle.json`. I checked for duplicates by reading: `LineWords` and `movesWord` have no equivalent in `LiveCorrection/`.
- How often a model moves a word across a typed break: the guard has not been checked live yet (`plan.md:245`).
- The similarity direction was tried in the scratchpad only, on 19 pairs (7 holes, 12 correct replies). That is not a false-refusal rate.

### ALREADY SEEN
- `trap-structure-check-counts-only`: the guard now reasons on words. The residue is the third form of the same trap: a signal that stands in for "the word moved" (a word count per hunk) is satisfied by a reply that keeps the count.

Max severity: major
VERDICT: ship: yes
Ship allowed: yes

## Review of 2026-12-13 (one line)

Reviewer: s:reviewer (Opus), fresh context, `git diff 1d6f282..HEAD` (80b4a5b). No test suite run. Behaviour was compared by compiling the `LiveCorrection` sources of 1d6f282 ("old") and 80b4a5b ("new") in the scratchpad and driving the real `LiveCorrectionMachine` with the same events.

The goal of the commit is met. The block is the cursor's line, the covering edit stays inside it, and a reply with a line break is refused in all four modes and left untouched by `CorrectionFilter`. What breaks is a caller that assumed a blank-line paragraph: the dictation baseline.

### FINDINGS

- [critical] `TypingDebounce.swift:34-39`, reached through `LiveCorrectionMachine.swift:190-193`: dictated text that was never typed into is now sent to Anthropic when the cursor moves to another dictated line.
  - Cause: after a dictation, one read of one block is the baseline, and one `(blockStart, words)` pair is kept per field. The block is now a line, so the other dictated lines have no baseline and count from zero. An arrow key is a keystroke (`LiveCorrectionKeyObserver.swift`, `handleKeyDown` → `onKeystroke`), so it starts a read.
  - Failure scenario: dictate « Voici la première ligne dictée. Nouvelle ligne. Et voici la seconde ligne dictée. » (`SpokenCommands` inserts a single `\n`). Press ←, pause, press ↑, pause. Old: nothing sent. New: « Voici la première ligne dictée. » is sent. Not one character was typed.
  - Second form: dictate a line, press Return, pause, type a five-word line, pause, press ↑. On the empty line `TextBlock.around` is nil, so `fieldRead` returns before `shouldRequest` and the baseline is not used up. The typed line then takes it and is not sent, so its typos are not offered; the dictated line is sent on ↑. Old: the typed line triggered the request.
  - Promises this breaks: `PrivacyPane.swift:33` (« S’il contient une dictée et que vous y tapez ensuite, il part en entier »), `LiveCorrectionController.swift:286-287` and `LiveCorrectionMachine.swift:338-339` (« une dictée seule ne déclenche jamais de requête »), `plan.md:136`. With « Mettre en forme avec Claude » off, Réglages says the dictation is pasted « sans passer par Claude » (`SettingsPane.swift`); live correction now sends it there.
  - Already there before this commit, but only across a blank line (« nouveau paragraphe »): old and new both send in that case. The commit extends it to every line break. A fix should cover both.
  - The test does not see it: `LiveCorrectionMachineTests.resumeBaseline` ("a dictation alone never triggers a request") reads a single line twice.
  - Direction, not a fix: the first read after a dictation takes every line of the window as already seen, the empty-line read included; a line then needs new words of its own. Test it with two dictated lines and arrow keys only, for `\n` and `\n\n`.
- [major] `TextBlock.swift:31,47`: a line under four words is never corrected, even with the cursor on it, in any mode, « Sur demande » included, with no message.
  - `minWords = 4` was set for a paragraph and now applies to each line. « Courses pour ce soir\nacheter du pian », cursor at the end: old sends the two lines, new returns nil. Titles and list items are the usual case.
  - `plan.md` ("Tried and failed", 2026-12-13) gives one accepted cost, typos on a line already left. This second cost is not written there, so nothing shows Mathis accepted it. Write it as accepted, or lower the threshold (it also keeps codes and card numbers from being sent, `plan.md:66`).
- [minor] `TypingDebounce.swift:39`: more requests. Only the last line read has a baseline, so going back to a line and changing one letter sends it (old: needs three new words), and walking down ten existing lines with a pause on each makes ten requests (old: one, with the ten lines in it). No more text leaves than before in that walk. Same cause as the critical.
- [minor] `CorrectionAutomatic.swift:160-163`: the start of the block counts as a sentence start, which is now the start of every line. « …au sujet de la réunion\net on se voit demain matin. »: if the model proposes « Et » as typographie, new pastes it with no gesture, old only showed it. « Automatique » is not in `CorrectionMode.offered`, so nobody reaches this today; settle it before the mode is offered.
- [minor] `PrivacyPane.swift:33`, `CorrectionSection.swift:103`, `PlumeSection.swift:39`, `CorrectionModeLabels.swift:19`: the interface says « le paragraphe en cours ». For what is sent this errs on the safe side; for what is corrected it promises more than one line. « la ligne en cours » is exact. Comments in `TypingDebounce`, `CorrectionInserter` and `CorrectionFilter` still say paragraph too.

### CHECKED, NO DEFECT
- UTF-16: cursor between `\r` and `\n` gives nil; before and after it, the right line. Emoji on both sides of a break keep exact ranges. U+000B, U+000C, U+0085, U+2028 and U+2029 stop the line. The cursor between `\r` and `\n`, and the first three separators, have no test.
- Window edges: a line that touches a clipped edge is not sent; a line bounded by two breaks inside a clipped window is.
- `CorrectionInserter.apply`, `restoreStep`, `undoStep`, `isUnchanged`, the underline rectangles and the flash all work on absolute ranges and compare `expected.text` as it is: nothing in them assumes a blank line.
- Secure fields, accessibility off the main thread and logs: not touched by the diff; `log` still writes counts and outcomes only.
- Rewritten tests: what was dropped covered multi-line blocks, which can no longer be built. `singleNewline` is reversed, as the plan states. No weakened test beyond the gap named in the critical.

### UNVERIFIED
- Whether the model proposes more needless capitals or wrong agreements now that it sees a line without the one before it. Needs live requests.
- The Notes title and body case, live. `plan.md` does not record a live check of this commit.
- `socle-quality` refuses to run (no `quality` section in `.claude/socle.json`); no new duplicate seen by reading. No `weakened_tests` list was given; both rewritten test files were read against their old version.

### ALREADY SEEN
- Review of 2026-12-12, first major: « dictated text is never sent » was false then too, and was settled by wording. The new wording is false again.

Max severity: critical
VERDICT: ship: no
Ship allowed: no

## Review of 2026-12-13 (one line, fix)

Reviewer: s:reviewer (Opus), fresh reading of `git diff 80b4a5b..ff544f9`. No test suite run. Sixteen key sequences were replayed on the real `LiveCorrectionMachine`, compiled in the scratchpad at 80b4a5b ("old") and ff544f9 ("new").

The critical is closed. Two dictated lines then arrows: nothing is read. Dictated line, Return, pause, typed line, pause, ↑: the typed line is sent, the dictated one is not. The major is closed (`minWords` 3, « acheter du pian » is a block). Keeping « paragraphe » in the interface is right: between two Returns is what a Mac user calls a paragraph, and « ligne » would announce less.

### FINDINGS

- [major] `LiveCorrectionMachine.swift:153-163` (`awaitsRead`): every ⌘ or ⌃ shortcut keeps a pending wait, so pasted text nobody typed in is still sent when the paste follows a key within the 0.8 s pause.
  - Failure scenario: type « Bonjour, », Return, then ⌘V at once with one copied line of three words or more, pause. The cursor is on a line made only of pasted text, and that line is sent. Same result with ⌃N or ⌃P (Emacs keys, they change line) right after a letter: the line reached is sent.
  - With dictated text: dictate in field A and type there (the baseline is used up), go to field B, Return, ⌘V of the dictation, which stays in the clipboard by default (`Preferences.keepsDictationInClipboard`). The dictated line is sent from B with nothing typed in it, against `PrivacyPane.swift:33`.
  - It also makes the title of ff544f9 (« only typing sends a line, never … a shortcut ») and two new sentences false: `plan.md` (« only real typing starts a read … ⌘V included ») and `docs/architecture.md` (« only once something is typed in it »; « Sur demande » is an exception there too).
  - Why major and not critical: old does the same and more (⌘V alone was enough; new reads nothing then); the user has to paste by hand in the middle of typing; the dictated form also needs the baseline used up elsewhere. The critical needed two arrows after any two-line dictation.
  - Tests: `noRead` tries `.shortcut` from idle only, and `afterTyping` fixes the wait for every shortcut under the name ⌘S.
  - Direction, not a fix: ⌘V, ⌘Z, ⇧⌘Z and the ⌃ keys end the wait as an arrow does; only shortcuts that neither change the text nor move the cursor keep it.
- [minor] `TypingDebounce.swift:38-43,58-60`: a dictated line where a key was pressed but no word typed is still sent in some cases. Replayed: the first read after the dictation happened in another field, or `fieldID` changed, then a letter typed and erased; Backspace joining two dictated lines; the same letter typed and erased on a line outside the 2,000-unit window. A key was pressed in that line each time, so `PrivacyPane.swift:33` stays true. The comment « aucun mot n'y a été tapé » promises more than the code holds.
- [minor] `TypingDebounce.swift:36-43`: dictate, Return, and type the next line without pausing after Return. That line falls into the first read, is set aside as dictated, and is not offered until three more words are typed. Old does the same, so no regression, but it is an ordinary sequence.
- [minor] `LiveCorrectionMachine.swift:156`: type, then ← or → within the pause, staying on the line: no read, so no suggestion until the next key (old: offered). Safe side, and a consequence of the rule; the plan does not list it as a cost.
- [minor] `plan.md:66,124`: still « under 4 words » and `minWords: Int = 4`.

### CHECKED, NO DEFECT
- Ordinary cases: type, pause → sent. Type, ⌘S, pause → sent. Return, next line, pause → sent. Pause then resume, then a line typed further → sent.
- Keys: ⌥ arrows, ⌘ arrows, home, end, pages and F keys are navigation; forward delete, dead keys (empty or nil characters), IME letters and Return are typing; plain Tab still goes through `focusChanged`. ⌥⇧K gives « K » without modifiers, so the Apple sign (U+F8FF) is not taken for a function key.
- ⌘Z right after erasing dictated lines: read, not sent. ⌘Z or ⇧⌘Z with nothing pending: no read. « Copié » fallback pasted with ⌘V and nothing pending: no read.
- A read that returns no field (secure field, timeout) does not use up the baseline. Mode switch and app switch drop the wait. After 32 fields `untypedLines` empties, which brings back the typed-and-erased case above, nothing wider.
- Edited expectations: not weakened. `undoAfterAccept` and `undoOutsideWindow` now require no pending read after ⌘Z, the new rule written in the plan, and still check the actions returned. `undoneAcceptNotAskedAgain` checks that nothing is read after ⌘Z, then still that the line is not asked again after a key. `limits` follows the new minimum and adds the three-word case.
- `untypedLines` stays in memory and no log reads it. The sensitive file touched, `LiveCorrectionKeyObserver.swift`, is still a passive monitor and passes a kind, never the characters.

### UNVERIFIED
- What `charactersIgnoringModifiers` gives for each key of a real input method (Japanese, Chinese). Read from the code, not tried.
- Whether an app changes its accessibility element between two reads (`fieldID`), and how often.
- Live behaviour in Notes.
- `socle-quality` has no `quality` section to run on; no `weakened_tests` list was given, the edited tests were read against their old version.

### ALREADY SEEN
- `trap-dictation-baseline-one-block`: closed for arrows; the pending-wait path above is what remains.

Max severity: major
VERDICT: ship: yes
Ship allowed: yes

## Review of 2026-12-13 (shortcuts end the wait)

Reviewer: s:reviewer (Opus), `git diff ff544f9..3df1955` only. No test suite run. The same key sequences were replayed on the real `LiveCorrectionMachine` and `TypingKeyRule`, compiled in the scratchpad at ff544f9 ("old") and 3df1955 ("new").

The major is closed. No read starts in any of the three scenarios, which old all sent:
- Return, then ⌘V at once with a copied line.
- A letter, then ⌃N or ⌃P. The same holds for ⇧⌘V, ⌘Z, ⇧⌘Z and ⇧⌘S.
- A dictation pasted into another field after Return.

⌘V then ⌘S, or Return, ⌘V, Esc, ⌘S: no read either, so ⌘S and Esc never restart a wait that a paste ended. ⌘V while the field is being read: the result is dropped.

Normal typing is still offered: type and pause; type, ⌘S, pause; type, Esc, pause; Return, next line, pause; typing again after a ⌘V.

### FINDINGS

- [minor] `docs/architecture.md:53`: « only once something is typed in it » leaves out « Sur demande », where the gesture sends the line of the cursor with nothing typed. `PrivacyPane.swift:33` says it (« ou quand vous le demandez »). Wording only.

### CHECKED, NO DEFECT
- `TypingKeyRule.kind`: only ⌘ with « s » and no other modifier is `neutral`. Caps Lock does not count. On a layout where the key gives another letter, ⌘S ends the wait: a suggestion lost, nothing sent.
- No caller left on the removed `navigation` and `shortcut` kinds.
- Tests: `afterTyping` now goes from a pending wait through the real rule for an arrow, ⌘V, ⌘Z and ⌃N, which closes the gap named in the last review. No expectation weakened.
- Earlier minors: the 3-word minimum and the `TypingDebounce` comment are corrected; the two costs are written in `plan.md`.

### UNVERIFIED
- Live behaviour in Notes, and key characters from a real Japanese or Chinese input method, as in the last review.

### ALREADY SEEN
- `trap-dictation-baseline-one-block`: closed for shortcuts too.

Max severity: minor
VERDICT: ship: yes
Ship allowed: yes

## Review of 2026-12-13 (rewrite limit)

Reviewer: s:reviewer (Opus), `git diff d0b9343..3c68319` only. No test suite run. `SouffleCore/LiveCorrection` at 3c68319 was compiled in the scratchpad and run on 45 pairs written for this review: 19 corrections, 26 rewrites. The reply of each pair is hand-written, not a model's.

The reported case is fixed: « les enfant sont aller a la plage » is offered, and « Sur demande » pastes it. Of the 18 corrections over the word limit, 10 are now offered; all 18 were refused before.

### FINDINGS

- [major] `CorrectionDiff.swift:68`: real rewrites that the word limit refused now pass, because the changed letters are divided by the letters of the whole line, unchanged words included. Of the 18 rewrites over the word limit, 12 now pass. Examples (changed letters / line):
  - 0.53: « Bonjour Claire, le devis est prêt depuis hier, je te le balance ce soir et on voit ça après » → « …vous le recevrez dans la soirée afin d'en discuter ensuite ». The longer the part left alone, the more the rest can be rewritten.
  - 0.43: « je suis content de ton message » → « I am content with your message »; 0.24: « le projet est important pour la direction » → « the project is important for the direction ».
  - 0.61: « le chat mange la souris » → « la souris mange le chat »; 0.69: « j'ai pas le temps de faire ça » → « je n'ai pas le temps de m'en occuper »; 0.48: « tu peux me dire si tu viens » → « vous pouvez me dire si vous venez ».
  - Failure scenario: the model ignores the prompt and answers with one of these. In « Sur demande » the line is pasted with no preview. Replayed on the machine for the first, second, fourth and fifth pairs: all four are pasted.
  - Why major and not critical: the model has to disobey the prompt, the words flash and ⌘Z gives the text back, nothing is lost. Rewrites of half the words or fewer already passed before (« on se capte » → « on se retrouve »).
  - Direction, not a fix: divide by the letters of the changed words only (for each change, the longer of the two sides). On the same pairs, with a limit of 0.65, 8 of the 12 rewrites are refused again, the 10 corrections stay offered (0.60 at most), and two more come back (« g pa fin », « bjr jesper ke vs alé bi1 »). The 4 left are translations between words that look alike (0.37 to 0.60): no letter count separates them from typos.
- [minor] `plan.md:91-94`, `CorrectionDiff.swift:72-74`: « the rewrites tried start at 0.89 » holds for the five pairs of the test only. Here they start at 0.24, and corrections go above 0.54 (« esque tu vien » 0.69, a pair of the test itself; « jspr ke tu va bi1 » 0.59). There is no gap around 0.7. `CorrectionDiffTests.rewrites` has no partial rewrite of a long line and no translation with similar words.
- [minor] `CorrectionDiff.swift:68`: very short or phonetic lines are still refused: « ou est tu » → « Où es-tu ? » (1.22), « c la vi » → « C'est la vie » (0.86), « ta vu sa » → « Tu as vu ça » (0.75). Safe side, same as before.
- [minor] `plan.md:134,151`: still name `changedWordRatio` and `maxRewriteRatio`, both removed.

### CHECKED, NO DEFECT
- Cost, release build, whole `CorrectionDiff` on the main thread: 2 ms for 200 words all changed, since the spaces split the line into word-sized changes. 17 ms if the reply has no common space (one change of 1,900 characters). 140 ms for a single 3,900-character word, which a five-second request cannot realistically return.
- `CorrectionFilter`: a rewrite still goes through untouched and the machine refuses it. Keeping only part of the changes never turned a non-rewrite into a rewrite (632 subsets of 8 pairs).
- `CorrectionAutomatic`: never read the ratio. Lines over the word limit now reach it, and only the sure changes are pasted alone (« tres » → « très » replayed, « a » and « beau » left for the underlines).
- Tests: the old rewrite pair is kept, and `CorrectionFilterTests` still uses a pair that counts as a rewrite. `fixedBody` takes a capital so that the live case crosses the word limit: stricter, not weaker.

### UNVERIFIED
- How often the model really answers with a rewrite or a translation. Needs live requests.

### ALREADY SEEN
- None.

Max severity: major
VERDICT: ship: yes
Ship allowed: yes

## Review of 2026-12-13 (refusals)

Reviewer: s:reviewer (Opus), `git diff 3c68319..eafcbde` (b511931, eafcbde). No test suite run. Ten sequences were replayed on the real `LiveCorrectionMachine`, compiled in the scratchpad at 3c68319 ("old") and eafcbde ("new"). The overlay, the tap and the controller were read, not run.

The rule does what Mathis asked: a click, an arrow, ⌘V, a Tab that reached the app, a dictation or a mode change hides, teaches nothing, and one key typed in the line asks again. b511931 closes the previous major: it is the formula measured in the last review.

### FINDINGS

- [major] `LiveCorrectionMachine.swift:180-186`: in « Discrète », the default mode, the fallback card never hides.
  - The 15 s limit is skipped when `mode.showsAfterPlacement`, which describes the mode and not what is on screen. When no word can be placed, `LiveCorrectionController.underline` shows the card, then calls `shown`.
  - Failure scenario: an app whose accessibility gives no rectangle. Type a line with a typo, pause, do nothing: the card stays over the text. Replayed: at 600 s the machine renews the lease, where old hid it at 15 s. Scrolling does not hide it either, since `hover.start`, which watches the scroll, only runs for underlines.
  - It is against the rule just written (`plan.md:100`, and the comment on `cardLifetime`: « La carte couvre du texte : elle s'efface seule »). `underlinesStay` tests discreet mode without telling a card from underlines.
  - Direction: `shown` says which of the two is on screen; the limit and the scroll watch follow that.
- [major] `LiveCorrectionMachine.swift:180-186`, `LiveCorrectionController.swift` (`underline`), `LiveCorrectionKeyObserver.swift:52`: nothing checks that the underlines still match what is under them, and the time limit that bounded this is gone.
  - What hides them is a list of events: key, left click, scroll over a placed underline, app activated, Space changed. These move or change the text without one: a right click (the mask has `.leftMouseDown` only), a page that inserts content or moves the focus, a shared document edited by someone else, system dictation or Voice Control, trackpad zoom, a window closed or minimised by its app, Mission Control, sleep and screen lock. The dotted lines, on a panel above every window and on every Space, then stay over other words or over nothing.
  - Tab meanwhile: the accept reads the field again, so nothing wrong is pasted. If the text at that place changed, or the focus is elsewhere, the outcome is `stale` and the Tab is given back, late by the reading time (budget 300 ms), or dropped if a key came after it: those letters then land in the field the user wanted to leave.
  - False refusal: ⌘S on an untitled document keeps the suggestion and opens the save panel; typing the file name counts as typing on. Replayed as a key typed elsewhere: `ignored`. Twice, and the word is silenced, which is what this commit set out to stop.
  - The Tab tap stays enabled as long as the underlines show. Decision 7 holds to the letter (only while shown, 0.5 s lease), but the plan Mathis approved says « seconds, not the app's life » (`plan.md:122`), and the stress test covers minutes. Away from the Mac, the 10 Hz tick and the 20 Hz mouse poll also run for as long as the underlines show.
  - Why not critical: every write is still checked against the text and the focus, and the main thread is never in a key's path.
  - Direction: while shown, check again every second or two with the existing `underlineRects` (same field, same line, same rectangles, off the main thread) and leave without a refusal if anything differs; leave on `.rightMouseDown`, sleep and lock too. Then have Mathis confirm in the plan that the tap may stay on for minutes.
- [minor] `LiveCorrectionController.swift` (`underline`, rects nil → `focusChanged`): a placement that fails now forgets the request. In an app where it always fails (element identity changing between reads, or reading over 300 ms), every typing pause sends a request and nothing is ever shown. Replayed, one word typed per pause: 12 requests, old 4. This path should not forget.
- [minor] `plan.md:158,255` still give `suggestionLifetime` and « gone … after 15 s »; `plan.md:268` still says an ignored paragraph waits for its text to change. `CorrectionDiff.swift:72` says corrections stay at 0.60 at most: « ta vu sa » is at 0.86 and « c la vi » at 0.75, which the plan does say.

### CHECKED, NO DEFECT
- Privacy: `forgetLastRequest` only clears a word count, never `untypedLines` nor the pending baseline. After a dictation that interrupts a suggestion or a request, a key typed and erased on either dictated line sends nothing, and neither does one key typed at the end of a line with a dictation in it. A paste while a suggestion shows, then an arrow: no read. The known limit (first read in another field, then a key typed and erased) is the same in old and new.
- Request loops: no request without a key typed and a 0.8 s pause. Ten click, type, pause cycles on one line make ten requests (old: one): what the rule asks for, at the user's own pace. A line answered as clean is still settled.
- `lastRequested`: while a suggestion shows, it is always that suggestion's field. It can point elsewhere after « Sur demande », which does not set it: a click during such a request clears the count of the last discreet field. Effect replayed: that line is asked again at the first key typed in it. Nothing untyped leaves.
- `keystroke(.neutral)` while showing: `lastKeyAt` is left as it was, so the suggestion stays acceptable; a Tab then applies, and a `stale` outcome gives it back. `undoable` can only be set there in « Automatique », and ⌘S does not change what ⌘Z would undo.
- Edited expectations: changed by the rule, not weakened. `tabBeforeAccept`, `lease` and `dismiss` now require exactly `[.hide, .disarm]`, so a refusal there would fail them. Esc and typing still require `ignored`.
- `activeSpaceDidChangeNotification` goes through `focusMoved`, which does nothing during a dictation. Both observers are removed by `stop`.

### UNVERIFIED
- Screen lock or a password field taking secure input while the tap is armed. `TapHealth` gives up after three cut-offs in 60 s, and `applyLease` gives up at once if it finds the tap off before the notice arrives; both are remembered, so Tab stays off until it is turned back on. The window for this was 15 s and is now open-ended. Try it live: leave underlines on, lock, wait, unlock, then look for `correction tap given up`.
- Which apps give no rectangles or change element identity, and whether a global monitor sees a click inside another app's context menu.

### ALREADY SEEN
- `trap-paste-focus-inputs`: inputs that move the focus without the observer seeing them. The accept is covered by its checks; the display and the refusal are not.

Max severity: major
VERDICT: ship: yes
Ship allowed: yes

## Review of 2026-12-13 (display and paste check)

Reviewer: s:reviewer (Opus), `git diff eafcbde..049e43b` (b42489e, 049e43b). No test suite run. The real `CorrectionInserter.swift` of both commits was compiled in the scratchpad against a fake app: one text, selections that land 30 ms after being asked, 2 ms per accessibility call. The mouse path was tried with a small off-screen panel. Nothing was run against a real browser.

The two majors of the last review are closed, and checking the words before pasting is the right rule. Two behaviours break on the way.

### FINDINGS

- [critical] `CorrectionInserter.swift:133-167`: in a web page, typing right after Tab erases the whole line, and the next letters land in another paragraph.
  - Cause: the whole line is selected first, then the words, and nothing looks at `isCancelled` until both are done. A key typed meanwhile replaces whatever is selected. The code then goes on: it selects the old word offsets in the changed text, or waits out its budget, and `putBackCursor` writes the old offset whatever was typed.
  - Failure scenario, replayed: « je pense que les envoi sont parti hier », next paragraph « Cordialement, Paul et toute son équipe ». Tab, then « ok » typed from 60 ms after it. Result: the line is gone, and the next paragraph reads « …toute son équiokpe ». From 30 ms: « je pense que les o hier », and the « k » lands in « kPaul ». From 90 ms: « envoi sont parti » is replaced by what is typed. At eafcbde, with the same keys, the line stays whole. A native field with selections that land at once is right in both.
  - The line can also stay selected after the accept ends:
    - The focus query gets no answer after the line is selected: `.focusMoved` returns without releasing anything (replayed, selection 0..<38). The outcome is `cancelled`, so the Tab is given back onto the selected line.
    - The selection lands after the budget: the line is selected until the cursor request lands too. Replayed with 400 ms: a key typed at 700 ms replaces the line.
  - « Up to 200 ms per check » counts waits, not time: 20 polls of two accessibility calls each. Replayed: 348 ms at 2 ms per call, 2.7 s at 50 ms per call.
  - Direction: never select more than the words to replace. Until the web chantier, a web field can go straight to the copy, with no selection at all. Everywhere: look at `isCancelled` at each poll and before each selection, and after a key release only a selection that is still exactly the one asked for (`caretAfterCancel` already does this), never by a plain write of the old cursor.
- [critical] `LiveCorrectionKeyObserver.swift:52,88`: « Ne plus corriger » can no longer be reached.
  - Cause: the same mask feeds the local monitor, which sees the clicks made on Souffle's own panels. A right click on the hover card now calls `focusMoved`, which hides the card before the click reaches it.
  - Failure scenario: hover an underlined word, right click on its card. The card disappears and no menu opens. Tried off screen: a panel ordered out by its local monitor never receives the `rightMouseDown`; without the hide it does.
  - It is the only way to the command, and Plume tells the user to use it (`CorrectionSection.swift:89`).
  - Direction: `.rightMouseDown` in the global monitor only, or ignore clicks whose window is Souffle's panel.
- [major] `ApplyCancelRule.swift:113-122`: one missing or late `AXSelectedText` turns a working accept into a copy, native apps included.
  - The offsets can be right while the text is nil or not refreshed yet: they are two separate calls, each nil after its timeout. The rule answers `wrong` at once instead of `wait`.
  - Failure scenario, replayed on a native field: a single unanswered call, or an app that does not expose the attribute, gives `refused`. The corrected line is copied, the line is settled, the Tab is given back. At eafcbde both were applied. The test `step(17..<22, nil) == .wrong` fixes this.
  - Direction: nil or another text means `wait` until the budget ends. For a native field that never gives its selected text, check the words in `AXValue` at that place, which is what the accept relied on before.
- [minor] `LiveCorrectionController.swift:512-525`: a read over 300 ms looks the same as « the text is gone », so one slow answer among the one-a-second reads removes the underlines. No refusal is counted and a key typed in the line asks again. Telling a timeout from a change, or waiting for two in a row, is enough.
- [minor] The Tab given back after a refusal: in a web form it moves the focus out of the text, so « Copié — collez avec ⌘V » then points at the wrong element. The plan already worked this way, but in web pages a refusal is now the expected outcome after an earlier paragraph. Dropping the Tab when the copy is announced would be safer.

### CHECKED, NO DEFECT
- `followPlacement`: every wait is followed by a check of `showingToken`, so an accept, a hide, a new suggestion or a dictation ends the loop within a second and nothing is drawn after. A read in flight during an accept only reads. When words move, the hover card closes and comes back with the mouse on the word.
- Focus moved by the page to a password or search field: not read; the underlines leave.
- Cursor after a refusal in a web page, when no key was typed: right. `cursorUTF16` comes from the selection attribute and is written back to the same one, so differing offsets cancel out.
- `hidesAt`: 15 s for the card in both modes, none for the underlines; `shown` sets it from what is on screen. A failed placement settles the line without a refusal.
- Edited tests: `underlinesStay` becomes `timeOnScreen` and keeps the 600 s and accept checks; its ⌘S part follows the new rule and moves to `leftWithoutRefusing`. Not weakened. Nothing tests the order of selections and keys in `CorrectionInserter`.

### UNVERIFIED
- The real delay of a selection in Chrome and Safari. The fake app uses 30 ms; with a shorter one the window narrows but stays, since the line is always selected before the words.
- Whether a Tab given back can reach a browser before the cursor has been put back.
- Which native apps do not expose `AXSelectedText`.

### ALREADY SEEN
- `trap-keys-after-paste`: a key typed between the selection and ⌘V replaces the selection. This time the selection is the whole line and lasts longer.

Max severity: critical
VERDICT: ship: no
Ship allowed: no

## Review of 2026-12-13 (paste check, fix)

Reviewer: s-reviewer (did not write the code). Scope: `049e43b..bd79e5d`. No test suite run. The real `CorrectionInserter`, `ApplyCancelRule` and `CorrectionDiff` were compiled against a fake app (selection landing late, slow or unanswered calls, page offsets without the line breaks) and replayed on `eafcbde`, `049e43b` and `bd79e5d`.

The two criticals of the last review are closed where the page's offsets are right. Where they are wrong (a Chromium contenteditable after an earlier line, the case found live), the wrong words now stay selected for the whole 250 ms, and one unanswered call removes the check of the words.

### FINDINGS

- [critical] `apps/macos/Sources/Souffle/LiveCorrection/CorrectionInserter.swift:150-158` — in a web field whose offsets do not count the earlier line breaks, other words are selected at once, and the wait keeps them selected for the full 250 ms: typing on after Tab erases them.
  Failure scenario: "Bonjour,⏎Merci…⏎je pense que les envoi sont parti hier", Tab, then " ok" typed from 60, 150 or 250 ms. Result: "je pense que les en okier". The edit runs from the first to the last change (`CorrectionDiff.covering`), so it can be most of the line: "je suis aller voir le client hier matin et il etait content" + "x" at 100 ms gives "je suis alxontent" (44 characters lost). With `eafcbde`, the same keys from 60 ms lose nothing; with `049e43b`, nothing from 100 ms.
  Checked in: `select`, `releaseSelection`, `selectionIsPlaced`, `canAim`, `CorrectionDiff.covering`; replayed on the three commits.
  Direction: do not select to find out. Read the words at those offsets first (`AXStringForRange`, to be tried live in Chrome and Safari) and select only if they match. Failing that, in web content after an earlier line break, do not aim at all, or give up as soon as the right offsets hold a non-nil other text on two readings in a row.

- [critical] `apps/macos/Sources/Souffle/Dictation/Context/FocusedTextContext.swift:291` with `CorrectionInserter.swift:30,154` and `ApplyCancelRule.swift:118-130` — `isWebContent()` answers `false` when the app does not answer in time, and "not web" now means offsets alone: the text check and `canAim` are both skipped, and the correction is pasted over other words.
  Failure scenario: same page, that single call unanswered (0.25 s timeout), the others answered: "je pense que les enenvois sont partisier", outcome `applied`. Short word: "je vais a la plage" becomes "je vais a àa plage". `eafcbde` and `049e43b` both refuse here.
  Checked in: `isWebContent`, `apply`, `select`; replayed on the three commits.
  Direction: an unanswered call is not "native": return `Bool?` and refuse on nil. Also read the selected text in native fields, and refuse a non-nil text that differs (nil stays accepted).

- [major] `CorrectionInserter.swift:57-60,126-128` — focus unanswered after the selection: `cancelled`, the words stay selected (`releaseSelection` gives up on an unknown focus), and with no key typed the machine gives the swallowed Tab back onto them.
  Failure scenario: the app stops answering the focus request after the selection. Replayed: `cancelled`, "envoi sont parti" still selected. `LiveCorrectionMachine.swift:321` then returns `replayAcceptKey`: in a field where Tab inserts a tab, it replaces the words. It needs two focus requests in a row unanswered. Older than this diff.
  Checked in: `focusMovedAway`, `focus`, `releaseSelection`, `applyFinished`, `replay`, `AcceptKeyTap.replayTab`. The Tab itself was not replayed.
  Direction: on `.unknown`, poll again as `restoreCursor` does; give the Tab back only when the selection is known to be undone.

- [major] `apps/macos/Sources/SouffleCore/LiveCorrection/ApplyCancelRule.swift:118-122` — Safari and Mail lose the correction of a short word after a first line, even when their offsets are right.
  Failure scenario: "Bonjour,⏎je vais a la plage" with right offsets: `refused` in 5 ms, the line is copied. "a", "et", "sa", "ses" are the usual French corrections, and a mail starts with "Bonjour,". The live matrix of the plan (Mail, Safari textarea: a typo is corrected in place) can no longer pass for them.
  Checked in: `canAim`; replayed. The plan contradicts itself: lines 111-112 say copied, line 284 (live matrix) says corrected in place in Mail and Safari.
  Direction: the same read before selecting removes the need for this rule. Otherwise Mathis decides.

- [major] `CorrectionInserter.swift:109-118` — first line of a web page, right offsets: the cursor is put back late, at a place computed before the last keys, and splits what is being typed.
  Failure scenario: " ok" typed from 60 ms after Tab, 90 ms apart, writes landing after 30 ms: "je pense que les envois sont partis  hieokr". Nothing is lost, but the letters land inside a word. Older than this diff (seen from 120 ms on `049e43b`); the paste now leaves after 60 ms instead of 108, so it meets ordinary typing sooner. The live matrix (`plan.md:284`) wants the letter in place.
  Checked in: `pollCaret`, `restoreStep`; replayed.
  Direction: measure it in Chrome first. If it is real, in web content do not put the cursor back once a key has been typed since ⌘V without checking where it lands.

- [minor] `apps/macos/Sources/Souffle/LiveCorrection/KeyGate/LiveCorrectionKeyObserver.swift:52` — a control-click on the word's card still hides it before its menu opens: it arrives as `.leftMouseDown`, which the local monitor keeps. The right click works.
  Failure scenario: trackpad set to control-click, hover card, control-click: the card leaves, no « Ne plus corriger ». Tested on an off-screen panel: menu asked 0 times when the monitor hides it, once otherwise.
  Checked in: the observer, `AppDelegate.swift:174`, `SuggestionView.swift:49`.
  Direction: in the local monitor, ignore clicks whose window is Souffle's own card.

- [minor] `CorrectionInserter.swift:45-47` — a selection that lands after the budget, when a key was typed during the wait, is never undone.
  Failure scenario: lands at 400 ms, "x" at 100 ms, "y" at 600 ms: "je pense que les y hierx". With no key typed during the wait, the cursor is put back behind it, but a key between the two (500 ms) also replaces the words. Needs an app more than 250 ms late.
  Checked in: replayed.
  Direction: the comment at line 140 should say "within the budget".

- [minor] `tasks/live-correction/plan.md:172` — still says a swallowed Tab ending `refused` goes to `replayAcceptKey`; the code and the test now drop it.

### CHECKED, NO DEFECT

- First line of a web page, selection landing at 30 ms: no key, applied in 60 ms; keys from 30 ms, cancelled, nothing lost (from 60 ms, see the findings); key at 20 ms with the selection at 100 ms, undone, nothing lost. A key typed after the selection lands and before ⌘V still replaces the selected words ("les x hier"): bounded by the page's delay, as in any select-then-paste.
- 400 ms, no key: refused in 281 ms, cursor back. 50 ms per call: applied in 589 ms; never landing, refused in 675 ms (2709 ms before). Three nil texts in web: waited for, applied.
- Native: applied in 24 ms; `AXSelectedText` missing, applied; key at 5 ms, cancelled, nothing lost.
- `canAim`: `\r\n`, `\r`, U+2028, vertical tab, a line of emoji and a line holding an image all count as an earlier line; a window edge inside an emoji or exactly at the line refuses; an insertion follows the same rule as a short word.
- Right click: global monitor only, so the card stays and its menu can open. Replayed on an off-screen panel: the menu is asked for. Control-click does not work, see the findings.
- Underlines: two missed readings in a row are needed, and a good one resets the count.
- Machine: typing on hides, disarms and settles the line without `.ignored`; Esc alone returns it, only for a suggestion seen on screen. The edited tests follow Mathis's decision. The Tab is dropped on `refused`, which always comes with the copy.

### UNVERIFIED

- Nothing was run in a real browser: the shifted offsets come from the live finding recorded in the plan; the delays are the fake app's.
- Whether `AXStringForRange` uses the same offsets as `AXSelectedTextRange` in Chrome and Safari: to be tried before building on it.
- Whether every browser (Firefox) lists `AXDOMClassList`; one that does not is treated as native, on offsets alone.
- An inline image before a short word on the first line: `canAim` accepts it; whether the page counts the image the same way in both attributes is unknown.
- Duplicates: `socle-quality` has no `quality` section for this repo; checked by reading.
- No list of weakened tests was given; the edited tests were read in the diff.

### ALREADY SEEN

- `trap-keys-after-paste`: third time that a key typed while the words are selected replaces them.
- Letters split while the cursor is put back: same trap, already seen on `049e43b`.

This verdict is for `bd79e5d`. `c7e1563`, committed while this section was being finished, is not reviewed here.

Max severity: critical
VERDICT: ship: no
Ship allowed: no

## Review of 2026-12-13 (web selection rule)

Reviewer: s-reviewer (did not write the code). Scope: `bd79e5d..c7e1563`. No test suite run. The real `CorrectionInserter` and `ApplyCancelRule` of both commits were replayed against a fake app: shifted offsets, each accessibility call unanswered in turn (0.25 s each), late or empty selected text, keys at chosen times.

Both criticals are closed. What remains is one major older than this diff, reported in the last section and still open, and minors.

### FINDINGS

- [major] `apps/macos/Sources/Souffle/LiveCorrection/CorrectionInserter.swift`, `pollCaret` and `restoreCursor` — first line of a web page: the cursor is still put back at a place computed before the last key, and splits what is being typed. Not from this diff, not handled by it.
  Failure scenario: page 30 ms late, " ok" typed from 60, 70 or 80 ms after Tab: "je pense que les envois sont partis  hieokr". From 100 ms, or with a page 10 ms late, the text is right. Nothing is lost.
  Checked in: `pollCaret`, `restoreStep`; replayed on both commits, same result.
  Direction: measure it in Chrome, on a first line, before changing anything.

- [minor] `CorrectionInserter.swift`, `knownFocus` — it does not ask again after a real timeout. One unanswered call lasts 0.25 s, the whole budget, so the first one ends the loop.
  Failure scenario: focus unanswered once after the selection: `cancelled` after 310 ms, words released, Tab given back, correction neither applied nor copied. Same result as before. Only quick failures are asked again (5 in a row: applied, where `bd79e5d` left the words selected). The outcome is safe; the comment « redemandé tant que l'app ne répond pas » is not true of a timeout.
  Checked in: `knownFocus`, `FocusedTextReader.messagingTimeout`; replayed.
  Direction: a budget of at least two timeouts, or correct the comment.

- [minor] `CorrectionInserter.swift`, `select` — in a native field, the words now stay selected while the selected text is awaited, for an answer that is accepted when missing.
  Failure scenario: `AXSelectedText` unanswered once: 259 ms between the selection and ⌘V instead of 5, and "x" at 100 ms gives "je pense que les x hier". Same loss when the text given differs for the whole budget: offsets shifted in an app not recognised as web, " o" from 100 ms gives "je pense que les en oier". `bd79e5d` did worse there: it pasted over the wrong words.
  Checked in: `select`, `selectionIsPlaced`; replayed on both commits.
  Direction: in a native field, give up after two readings of the same non-empty other text instead of waiting 250 ms.

- [minor] `tasks/live-correction/plan.md:287` — the live matrix still asks Mail and Safari (textarea) to correct a typo in place; the plan now says every line after the first is copied there. Mathis's agreement is announced, not recorded yet.

### CHECKED, NO DEFECT

- Critical 1: web, later line, shifted offsets, keys from 60, 150 and 250 ms: `refused` in 3 ms, no selection ever asked, " ok" at its place.
- Critical 2: `isWebContent` unanswered: `refused`, no selection asked, web and native.
- Every write of a selection follows `canAim`:

  | Write | Under the guard? |
  |---|---|
  | `select` | yes, called after it |
  | `putBackCursor`, `cancelSelection` | yes, only after `select` |
  | `restoreCursor` | yes, only after the paste |
  | `restoreCaretAfterUndo` | yes, only after an applied correction |

- Focus unanswered for longer than the budget: `cancelledWithoutTab`, Tab not given back. The words stay selected, since nothing can be written without knowing the focus: a key typed then still replaces them.
- The other calls unanswered once, twice or always: never a wrong paste, never words left selected.
- Native: selected text 80 ms late, applied; 400 ms late, refused, cursor back; empty or missing, applied; shifted offsets with a text given, refused.
- Time from the selection to ⌘V, median of 15: web 41 ms (42 before); native 7.6 ms (5.1 before) at 2 ms per call, 0.8 ms (0.6) at 0.2 ms per call. One more call in native, nothing else.
- `cancelledWithoutTab`: both uses in the machine and the Tab rule follow the rename; no old name left. The edited tests are stricter than the old ones.

### UNVERIFIED

- Nothing was run in a real browser or a real native app.
- Whether a native app gives a selected text that always differs from its value (attachments, special spaces): the correction would then be copied every time instead of applied.
- Whether the first line of a web page can be shifted by something other than a line break or U+FFFC (an emoji drawn as an image, a mention). The text check still stops a wrong paste, not the 250 ms wait.
- Shifted offsets with an empty selected text in an app not recognised as web: still pasted over other words in the fake app; no real app is known to do it.
- `c191e94` (control-click) and the uncommitted changes in the worktree are outside this scope.
- Duplicates: `socle-quality` has no `quality` section for this repo; checked by reading.

### ALREADY SEEN

- `trap-keys-after-paste`: the split letters, and the native wait.
- `trap-unanswered-call-fails-open`: closed here for `isWebContent`.

Max severity: major
VERDICT: ship: yes
Ship allowed: yes

## Review of 2026-12-13 (end of sentence)

Reviewer: s-reviewer (did not write the code). Scope: `c7e1563..f007838`. No test suite run. The real machine, filter and memory of both commits were replayed on the same typing scenarios.

The Gmail case is fixed: the last words are asked whatever became of the first request. No request loop, no stale answer, and blocked apps are neither read nor named. Two contained defects come with asking at every change.

### FINDINGS

- [major] `apps/macos/Sources/SouffleCore/LiveCorrection/LiveCorrectionMachine.swift:206-208` with `:301-309` and `CorrectionMemory.swift:24` — Esc refuses a whole line as it is, so the same correction comes back at the next pause after a single letter, and a second Esc silences the word everywhere.
  Failure scenario: "je vais a la plage", underlined, Esc. Type " demain", pause: « a » → « à » is shown again. Esc again: « a » has been refused twice, so it is never proposed again, in any app; accepting it can no longer reset the count, since it is no longer shown. One sentence is enough to reach what Mathis refused for typing on ("twice would have silenced « a »"). With `c7e1563`, it took 3 new words or a sentence end to see it again. ⌘Z after an accept has the same flaw: one more word and the correction given back is proposed again (without the silencing).
  Checked in: `awaitsCorrection`, `settle`, `dismissGesture`, `undo`, `CorrectionHabits.ignored`, `CorrectionMemory`; Esc replayed on both commits, ⌘Z read in the code.
  Direction: remember the changes refused in the line (typed word and replacement) and drop them from the next answers for that line, instead of only its exact text. Count one refusal per line.

- [major] `apps/macos/Sources/SouffleCore/LiveCorrection/DictatedLines.swift:34-37` — a dictated line where nothing was typed leaves as soon as something is erased in its middle, or a space is typed at its end.
  Failure scenario: dictate "bonjour je vous confirme le rendez vous de demain matin", one read done, then erase "demain", or one letter of it, or type a space at the end: the whole line is sent. With `c7e1563`, none of the three sent it. The header says such lines « ne partent jamais », and Confidentialité says « que vous y tapez ensuite ». The deleted test « Deleted words reset the count without a request » protected the erased word; the plan does not mention that change.
  Checked in: `contains`, `takeFirstRead`, `TypingKeyRule` (both deletes are typing), `PrivacyPane.swift:33`; replayed on both commits.
  Direction: ignore trailing spaces as `settledKey` does, and keep a line dictated when it is the dictated line with letters removed only. Add both cases to `DictatedLinesTests`. If sending after a deletion is wanted, the comment and Confidentialité must say « modifiez ».

- [minor] `DictatedLines.swift:26-32` — words typed after a dictation and before the first pause are stored as dictated: that sentence end is still never asked.
  Failure scenario: dictate a sentence, type " pour la reunion de jeudi", pause: nothing sent until another key changes the line. Older than this diff, but it is the symptom fixed here for typed lines.
  Checked in: `takeFirstRead`; replayed on both commits.
  Direction: take the dictated lines when the dictation ends, not at the first pause.

- [minor] `apps/macos/Sources/Souffle/LiveCorrection/LiveCorrectionController.swift:371,746-753` — the new log gives the wrong reason when a key is typed during the read, and one reason for five cases.
  Failure scenario: typing resumes while the field is read: the machine has moved on, and the log says `nothing-to-ask`. Too short, already answered, dictated and unreliable cursor read the same.
  Checked in: `readField`, `fieldArrived`, `fieldRead`.
  Direction: log `stale` when the machine is no longer reading this token.

- [minor] `tasks/live-correction/plan.md:171,178` — `minNewWords = 3` is still listed in `Timing`, and a line « typed past » is still said to be remembered and not asked again.

### CHECKED, NO DEFECT

- The Gmail case: asked again after a first request cancelled, timed out, failed, clean or shown. The new test covers the five.
- Loop and burst: a read needs a typed key, then 0.8 s without one. After an error, nothing happens without a key (20 s of ticks: no action, timer stopped). With no key or no network, at most one attempt per pause, and the menu status still appears after the same number of failures.
- Cost: a 40-word line with a pause every 2 words sends 19 requests and 418 words, instead of 10 and 220. The plan accepts one request per pause.
- Stale answers: any key cancels the request; a reply for an old token is dropped, in the controller and in the machine; accepting checks that the line is unchanged.
- Privacy: arrows, ⌘V and other shortcuts still read nothing, and the other lines of a dictation stay aside. A pasted line leaves once something is typed in it, as before.
- Log: the rule is checked before the line can be written, so a blocked app is neither read nor named. App, duration, length and cursor only, no text.
- On demand: no line is set aside, no read after a pause, as before. Automatic: same path, with more frequent pastes since each pause can ask; it is still not offered.
- Control-click: the local monitor no longer hides the card for it; a plain click still does.

### UNVERIFIED

- Nothing was run in the app: neither Gmail nor the card's menu.
- What a request cancelled by typing costs at Anthropic.
- Duplicates: `socle-quality` has no `quality` section for this repo; checked by reading.

### ALREADY SEEN

- `trap-dictation-baseline-one-block`: dictated text leaving without a word typed in it, by another path.

Max severity: major
VERDICT: ship: yes
Ship allowed: yes

## Review of 2026-12-13 (refused changes, erased dictation)

Reviewer: s-reviewer (did not write the code). Scope: `f007838..bb50f17`. No test suite run. The real machine, filter, memory and dictated lines of both commits were replayed on the same scenarios.

Both majors are closed. The new memory of refusals reaches too far in one case: the first words of a line.

### FINDINGS

- [major] `apps/macos/Sources/SouffleCore/LiveCorrection/RefusedChanges.swift:10-23` — a refusal is recognised only by the text before it, without its field or what follows, so one Esc near the start of a line silences that correction in every line that starts the same way, in every app, until Souffle quits.
  Failure scenario: in Slack, "ca va bien", Esc on « ca » → « ça ». The next messages "ca marche pour moi", and "ca serait super" in another app, get nothing for « ca ». Same with a phrase: "je suis aller au marché" refused, then "je suis aller chez le client" is not corrected. `f007838` proposed all three. The rule elsewhere is two refusals, and the comment says « le même mot reste proposé ailleurs », which is false for these lines.
  Checked in: `remember`, `contains`, `lineStart`, `replyArrived`; replayed on both commits.
  Direction: also remember the field and the word that follows the change ("ca va"), and compare both. Add a test with two messages that start with the same word.

- [minor] `RefusedChanges.swift:19-21` — the replacement is not part of what is remembered: another correction of the same word is dropped too.
  Failure scenario: « vient » → « viennes » refused, then the model answers « viens »: nothing is shown on that line.
  Checked in: `contains`; replayed.
  Direction: acceptable if wanted, since the model hesitates between two forms; the comment should then say that the word is left alone, not the change.

- [minor] `apps/macos/Sources/SouffleCore/LiveCorrection/DictatedLines.swift:38-50` — two dictated lines joined with Backspace are sent, although nothing was typed.
  Failure scenario: dictate two lines, one read done, then erase the line break between them: the joined line matches neither, and leaves whole. Same on `f007838`. The comment covers « dont on n'a fait que retirer ».
  Checked in: `contains`, `isErasure`; replayed on both commits.
  Direction: also compare with the dictated lines put end to end.

### CHECKED, NO DEFECT

- Esc: "je vais a la plage" refused, then " demain": nothing comes back, and « a » is not silenced. The same word later in the line is proposed. Rewriting a word before the change brings the correction back, as the comment says.
- ⌘Z after an accept: the correction does not come back one word later.
- Partial filter: the refused change is dropped and the new one shown alone, next to it or further on. Accepting pastes only the new one, and the refused word stays as typed.
- « Ne plus corriger » on one of three mistakes: nothing is counted as refused. The two others leave with the card, as before, and come back at the next change of the line, without the kept word.
- Esc before the underlines are placed, and a placement that fails: the line is set aside, nothing is refused.
- On demand: refusals are not applied (read in the code). Automatic: after ⌘Z, the word is neither pasted nor underlined again on that line.
- Dictated line: word erased, letter erased, space or non-breaking space at either end, pieces kept from both ends: not sent. A letter or a word typed: sent.
- Short typed lines taken for an erased dictation: 0 of 64 pairs (16 short messages after 4 long dictations).
- Refused line starts stay in memory, 100 at most, and never reach the log. `refused-before` is logged only when nothing is shown and the answer is neither clean, a rewrite nor a line break.

### UNVERIFIED

- Nothing was run in the app, Slack included. The model's answers were written by hand.
- A dictated line cut to pieces amounting to less than a quarter is still sent; the comment says so.
- Duplicates: `socle-quality` has no `quality` section for this repo; checked by reading.

### ALREADY SEEN

- `trap-dictation-baseline-one-block`: closed for erased words and spaces, open for joined lines.

Max severity: major
VERDICT: ship: yes
Ship allowed: yes

## Review of 2026-12-13 (refusals per line)

Reviewer: s-reviewer (did not write the code). Scope: `bb50f17..9d8775b`. No test suite run. The real machine, filter, memory, refusals and dictated lines of both commits were replayed on the same scenarios.

The major is closed: a refusal no longer reaches the other messages or the other apps. Only minors remain.

### FINDINGS

- [minor] `apps/macos/Sources/SouffleCore/LiveCorrection/LiveCorrectionMachine.swift:197-198` — a field emptied by its app to a lone line break, cursor at 0, does not forget its refusals: the read is dropped as unreliable before `refused.fieldRead` sees it.
  Failure scenario: "ca va bien" refused, message sent, the field reads "\n" with the cursor at 0; then "ca va mieux hier" gets nothing for « ca ». With "" or with the cursor after the line break, it is proposed. The test uses "\n" with the cursor at 1. The same happens when the next message is typed within 0.8 s, since no read sees the empty field. It only matters when the first words and the next one are the same.
  Checked in: `fieldRead`, `hasUnreliableCursor`, `RefusedChanges.fieldRead`; replayed. Which of these forms Slack gives was not observed.
  Direction: call `refused.fieldRead` before the cursor guard, and add that case to the test.

- [minor] `apps/macos/Sources/SouffleCore/LiveCorrection/DictatedLines.swift:31` — three dictated lines joined one after the other are still sent, although nothing was typed.
  Failure scenario: dictate three lines, one read done, erase both line breaks: the joined line matches no pair.
  Checked in: `contains`; replayed. Same on `bb50f17`.
  Direction: compare with all the dictated lines of the field end to end, or say « deux lignes » in the comment.

- [minor] `apps/macos/Sources/SouffleCore/LiveCorrection/RefusedChanges.swift:15-19` — correcting the word that follows a refused one brings the refused correction back.
  Failure scenario: "je vais a lz" refused, then "je vais a la plage": « a » → « à » is proposed again, and a second Esc silences « a » everywhere. On `bb50f17` it stayed refused.
  Checked in: `isSameLine`, `CorrectionMemory.ignored`; the return was replayed, the second Esc read in the code.
  Direction: rare, acceptable as it is; the comment should name this limit.

### CHECKED, NO DEFECT

- Slack: "ca va bien" refused, then "ca marche pour moi" in the same field: proposed. "je suis aller au marché", then "je suis aller chez le client": proposed. Another app or another field, same words: proposed.
- Esc, then typing on: " demain", ", demain", one letter more on the last word, or the next word finished after being refused half typed: nothing comes back, « a » is not silenced, and a new mistake is shown alone.
- A change that ended its line stays refused when the line goes on.
- ⌘Z after an accept, then typing on: nothing comes back.
- Automatic: after ⌘Z, the word is neither pasted nor underlined when the line goes on, and elsewhere it is underlined instead of pasted. Without ⌘Z, the next sentence is pasted as before.
- The remembered field is always the one of the suggestion: a new read needs a key or the gesture, and both end the suggestion and the undo first.
- Dictated text: the comparison only got wider, so nothing is sent that was not sent before. Two lines joined with or without a space, with a blank line between them, or with a word erased as well: not sent. A word typed between them: sent.
- Typed lines held back by the joined pairs: 1 of 100 ("je prend le train" after the dictated "On se voit jeudi" and "Je prends le train de neuf heures"), 0 before. The line is only left uncorrected.
- `FieldSnapshot.Key` holds the same two values as the key it replaces. Refusals stay in memory, 100 at most, never logged.

### UNVERIFIED

- Nothing was run in the app, Slack included; the model's answers were written by hand.
- Whether the identifier of a Slack field survives its redraws: if it changes, a refusal is lost and the correction comes back.
- Duplicates: `socle-quality` has no `quality` section for this repo; checked by reading.

### ALREADY SEEN

- `trap-dictation-baseline-one-block`: closed for two joined lines, open for three.

Max severity: minor
VERDICT: ship: yes
Ship allowed: yes
