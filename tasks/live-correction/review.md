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
