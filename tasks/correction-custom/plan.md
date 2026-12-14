---
validated: yes (Mathis, 2026-12-14, « pour le plan 13 et 14 aussi, fais-moi un petit récap, mais j'suis OK »)
track: full
branch: feature/souffle-complet
services: macos
---

# Correction: your key, your rules, your selection

## Context
Mathis, 2026-12-14: change the shortcut that corrects; everything in « Suggestion » by default (done, live-correction
phase 7); rules to customise (« qu'il fasse la ponctuation ou des trucs »); select a text and launch the correction on it.
« À réfléchir »: nothing here is coded before his answer.

What exists: the key is fixed (right ⌥, right ⌘ when dictation uses right ⌥), Tab can only be turned off from the menu bar;
the correction never adds punctuation nor, in a chat, a capital, on purpose (`CorrectionRestraint`); it works on the line
under the cursor, never on a selection. A selection can already be rewritten by voice (⌃ held with the dictation key).

## Decisions
- The recommended answers under Open questions are followed. Accepted, to confirm (Claude, 2026-12-14): he agreed to the plan, not to each answer.

## Phases

### Phase 1: the corrected text is the one you selected
Services: macos
Sensitive: yes
Select, press the correction key: the suggestion card shows the corrected text with its changes, the key applies it, ⌘Z gives
it back. In every mode, « Sur demande » included. Several lines: each line is corrected and pasted on its own, since pasting
over a line break changes the next line's style (Notes, 2026-12-13). Where the app does not let the text be replaced, the
corrected text is copied and Souffle says so.
Structure: `SouffleCore/LiveCorrection/Selection/` (the lines of a selection, what a reply changes in them, what the card
shows); `Souffle/LiveCorrection/Selection/SelectionCorrector.swift` (reads, asks, shows, applies); the live machine is
only asked whether it is free.
Interfaces: `SelectionLines.read(_ selected:start:in:) -> .tooLong | .nothing | .lines`; `SelectionLines.outcome(of:style:extras:
rewrites:filter:) -> .unreadable | .clean | .corrected(SelectionCorrection)`; `SelectionCorrection.steps` (last line
first) and `.excerpt`; `FocusedTextReader.readSelection()`; `LiveCorrector.correct(_ selection:…)`;
`LiveCorrectionMachine.isFree`. No server change.
Choices (2026-12-14): one request for the whole selection, as many lines in the reply as were sent (the server lets an
account run two text calls at once); a selection cut inside a line gets neither a capital nor a final mark; the card
names the correction key, never Tab, which would replace the selected words.
- [x] Reading a selection: secure checks first, same budget, limit of 2 000 characters, said when passed.
- [x] The card for a long text; apply line by line, stopped by any key.
- [x] « Vos consignes », for selections only.
Verification: `make test`; `scripts/web-fields/run.sh`; live in Notes, Mail, Safari, Chrome and Slack, one line and
three. Each line is its own paste, so ⌘Z probably gives them back one at a time: to check live.

Built (2026-12-14), not yet tried live in his apps. Lines are sent numbered: without numbers the model cut one long line in two
(1 text of 7). With instructions, a separate prompt (`SelectionPrompt`): added to the correction one, they were ignored.
Made-up texts, Haiku: 7 of 7 corrected right, instructions followed on 13 of 14; a whole English text is translated when
asked to « éviter les mots anglais ». `web-fields` 23 of 23. Two pastes close together no longer lose the clipboard.

### Phase 2: what Souffle corrects is your choice
Services: macos
Sensitive: no
Réglages › Correction, « Ce que Souffle corrige ». Mistakes are always corrected. Off by default: « Ponctuation et
majuscules, même dans les messages », « Le « ne » oublié (j’ai pas → je n’ai pas) ». Each one opens its guard in
`CorrectionRestraint` as well as the prompt: the prompt alone would be undone by the guard. « Vos consignes », a free text,
applies to selections only: while typing, a free instruction would rewrite sentences nobody asked to change.
- [x] Rules stored, sent with the paragraph, tested against the guards.
- [x] The final stop waits for the end of the sentence, never while a word is being typed.
Verification: `make test`; a bench of sentences with each rule on and off.
Done (2026-12-14): `CorrectionExtras`. Bench (made-up lines, Haiku): punctuation 31/36 right, 3 wrong (a comma or a mark
too many; the mark behind « dès que » is now refused by the guard), « ne » 50/60 right, 0 wrong, 7 of 36 left as typed;
nothing chosen: the prompt is the same to the character, 50/54 on `check`. A final mark alone is not offered at each pause:
it comes with another change, or on demand. « Vos consignes » moves to phase 1, the only place that uses it. Ignoring
everything for 10 minutes no longer changes the app's mode: Souffle says once where to change it.

### Phase 3: your key
Services: macos
Sensitive: yes
« Touche de correction »: right ⌥, right ⌘, or a combination of your own, declared to macOS like the search shortcut
(`GlobalHotKey`): nothing listens to the keyboard. Never the dictation key nor the search shortcut. « Tab accepte aussi »
becomes a switch on the page. Menu, cards and demonstrations name the chosen key.
- [x] `GlobalHotKey` holds several shortcuts; a refused one is said.
Verification: `make test`; live on AZERTY, with Tab on and off.
Built (2026-12-14), not yet tried live: `KeyCombination` (two modifiers, ⌘ or ⌃ among them), taken from the other apps only
while live correction is on. The correction key now accepts whether Tab does too or not.

## Hypotheses
- A selection can be read and replaced through Accessibility in Notes, Mail, Safari and Chrome — to validate

## Open questions
- Is a selection corrected at once, or shown first? → shown first, one key applies: a long text deserves a look.
- Free instructions while typing too? → no, on selections only.
- An app where every suggestion is ignored for 10 minutes moves to « Sur demande » by itself. → Souffle proposes it instead
  of doing it, since « Suggestion » is wanted everywhere.

## Out of scope
- A different set of rules per app: later, if asked.

## Rollback
Each phase is one commit; with no rule chosen and no selection, the correction is what it is today.
