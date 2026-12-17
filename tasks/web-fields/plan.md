---
validated: yes (Mathis, 2026-12-14, « pour le plan 13 et 14 aussi, fais-moi un petit récap, mais j'suis OK »)
branch: feature/souffle-complet
services: macos
track: full
---

# web-fields: live correction works in Gmail, Slack and Notion as it does in Notes

## Context
Live on 2026-12-13 (Mathis): in Gmail (Chrome) the first line is corrected in place, but no word can be underlined, so a
card shows instead, and later lines are copied to the clipboard. In the Slack app nothing happens: the field is unreadable
(log: `correction read app=com.tinyspeck.slackmacgap ms=10 outcome=unreadable`). People write there all day. Mathis: the
product is worth something if this is fluid, simple and adjustable to each person.

## Decisions
- Built in `feature/souffle-complet`, the single merge request (Mathis, 2026-12-13), which holds #30.
- On by default in Slack and Notion, as recommended below. Accepted, to confirm (Claude, 2026-12-14).
- Nothing is ever selected to find out where the words are: #30 failed three times that way (its "Tried and failed").
- What cannot be corrected in place safely is still copied, never guessed.

## Hypotheses
- Electron apps expose their fields once `AXManualAccessibility` is set to true on their application element (Electron
  docs, « Accessibility », read 2026-12-13); Slack and Notion are Electron apps. Measured in phase 1 — to validate
- It does not slow Slack noticeably: the docs warn that the accessibility tree « can significantly affect the performance »
  of an app, about Electron's own switch, and say nothing about this attribute. Measured in phase 1 — to validate
- In Chromium, each piece of text (`AXStaticText`) gives its own words, its place on screen, and takes a selection: this is
  what places and replaces a word on any line (reported by jn-aman/parzr#3 and tzachbon/harness-discussion#120).
  Measured in phase 1 — to validate

## Phases

### Phase 1: we know, with numbers, what Gmail, Slack, Notion and Safari let Souffle read, place and replace
Services: macos
Sensitive: yes
Structure: `Sources/Souffle/LiveCorrection/Probe/WebFieldProbe.swift`, only in a `LIVE_CORRECTION_PROBE` build
Interfaces: none
- [x] Menu item « Mesurer ce champ » : for the focused field, logs roles, counts, lengths and times, never a word of it;
      password fields and secure input refused as everywhere
- [x] For Electron apps: sets `AXManualAccessibility`, measures the time until the field is readable, and Slack's CPU and
      memory before and after
- [x] For each text piece: whether its place on screen, its offsets and a selection on it are right
- [ ] The results written here: Gmail, Notion, Safari and bold text in Chrome done (« Measured », below); Slack left
Also measured: the text selected before the click, for `correction-custom` phase 1 (read, the right one, selectable again).
Verification: Mathis runs it in Gmail (three lines), Slack, Notion and Safari on a made-up text; the four results are
written here, and each hypothesis is marked true or false. Phase 2 does not start otherwise.
Out of scope: any change for the user.

### Phase 2: in Slack and Notion, a sentence typed with mistakes is read and corrected
Services: macos
Sensitive: yes
Structure: `Dictation/Context/ElectronAccessibility.swift` (asks an app once for its fields, only if live correction is on
for it); dictation gains the context of these apps too
Interfaces: `ElectronAccessibility.enable(pid:)`
- [x] Asked once per launch of the app, when it comes to the front, never for blocked apps
- [x] The single-line case goes through the rules of #30 (through the pieces, as everywhere in Chromium)
- [x] Confidentialité says that Souffle reads these apps: the context, the selection and the paragraph typed are named, whatever the app (2026-12-14)
Verification: `make test`; live in Slack and Notion: « je te renvoi sa demain matin » → corrected with Tab; Slack stays fluid.

### Phase 3: on any line of a mail or a message, Tab corrects in place
Services: macos
Sensitive: yes
Structure: `Dictation/Context/FieldReading.swift` (reads a field once, whatever it is; dictation uses it too),
`SouffleCore/LiveCorrection/TextRunMap.swift` (pure, tested: from a place in the line to a place in a piece, and back)
Interfaces: `EditableField` selects through the pieces when the field is a web page
- [x] `TextRunMap` with tests first: line breaks, emoji, bold words, links, a correction across two pieces
- [x] The words are read at their place before anything is selected; no match → copied
- [ ] The cursor after a fast key: to do with the keyboard, letters typed right after Tab stay together
Verification: `make test`; live in Gmail: a mistake after « Bonjour, » → corrected in place, ⌘Z gives it back, « ok »
typed right after Tab loses nothing and lands at the end.

### Phase 4: the same underlines as in Notes
Services: macos
Sensitive: no
Structure: `underlineRects` uses the pieces of text in web pages
Interfaces: none
- [x] Underlines placed from the pieces, followed while the page scrolls, gone when they cannot be placed
States: cannot be placed → the card, as today.
Verification: live in Gmail, Slack and Notion: underlines under the right words, also after scrolling and at 125 % zoom.

## Measured (2026-12-14, `Souffle --measure-field`, made-up text, three lines)

| Field | Read | Word placed | Word selected in a piece | Offsets of the field |
|---|---|---|---|---|
| Gmail draft, Chrome 3 lines | 3 pieces, 1 ms | 3 of 3 | 3 of 3, 6 ms | **wrong after the first line**: the caret does not count the line breaks that the value holds |
| Page with a bold word, Chrome | 5 pieces: one per style | 5 of 5 | 5 of 5, 6 to 12 ms | same |
| Notion app | each paragraph is its own field of one line | 1 of 1 | 1 of 1, 19 ms | right |
| Same page, Safari | 3 pieces, the bold word inside its line | 2 of 3: the line with the bold word gives a 2 px wide word | never (`AXSelectedTextRange` not settable on a piece); by markers 3 of 3, 2 ms | **right**, line breaks counted |
| Slack app | not measured: a call was on | | | |

So phase 3 has two ways: in Chromium, through the pieces (`TextRunMap`); in Safari, through the field itself, as in a native
app. In Notion the rules of one line are enough. Third hypothesis: true in Chromium, false in Safari, where it is not needed.
Not measured: how long an Electron app takes to wake and what it costs, because the tool that drove Notion had already woken
it; to do in a Slack just started. Any reader that walks the tree wakes the app for everyone.

Measured again in the evening, without a keyboard (`apps/macos/scripts/web-fields/run.sh`, a local page in a separate Chrome):
- Each piece knows its own caret; the field's own count is wrong as soon as a break comes from two blocks (`<p>`), right after
  a `<br>`. All pieces say 0 when the caret opens a piece or sits in an empty line: nothing is corrected there, and dictation
  takes the nearest start of line for its context.
- Read, aimed, replaced, caret put back: 12 layouts of 12 (one line, mail, paragraphs, line breaks, bold and link, bullets,
  numbers, mention and emoji, image, one piece with line breaks, the same word twice, form field), 0 to 5 ms a read.
- A change across two styles is copied, as before. Left to see live: Gmail, Notion, Slack, with a real Tab and ⌘Z.
- Selections (2026-12-14, after the review): Chromium gives neither the field's nor the pieces' place right once a selection
  crosses a paragraph or a style, but its text is right. `WebSelection` finds that text again in the field; a doubt gives nothing
  and the voice command copies the selection instead. 9 selections of 9, also backwards and over bold; 23 cases of 23 in all.

## Out of scope
- Terminals that draw their own text (Orca, xterm.js): the focused field is empty (10 reads of 10 on 2026-12-14), nothing to
  read nor to replace. Dictation works there.
- Google Docs (it draws its own text) and code editors.
- The quality of the corrections: next chantier.

## Rollback
Revert the branch; the rules of #30 apply again. The attribute set on an app is gone when that app restarts.

## Open questions
- Is live correction on by default in Slack and Notion once it works there? — recommended: yes, as in every other app, with
  its switch per app in Plume (Mathis)
