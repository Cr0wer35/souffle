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
