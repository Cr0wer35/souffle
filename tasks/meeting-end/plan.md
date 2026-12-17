---
validated: yes (Mathis, 2026-12-17)
track: lean
branch: feature/welcome
services: macos
---

# meeting-end: a recording forgotten after the meeting asks, then stops

## Context
A recorded call that Souffle recognised already stops 30 s after its app lets go of the microphone (`CallOfferPolicy`). A recording
started by hand, or a Meet tab that shows the name of the meeting instead of its code, has no known end: it runs up to three hours.
Mathis, 2026-12-17, after a 49-minute call: « une fois qu'il est terminé, on peut oublier de couper ».

## Decisions
- After 3 minutes without a word, a card asks « Votre réunion est terminée ? », « Arrêter » or « Continuer »; without an answer within
  5 minutes, Souffle stops and writes the report (Mathis, 2026-12-17: « oui très bien »).
- A word spoken, or a note typed, takes the card away (Claude, same day).
- It never stops alone while a recognised call is still going, or when the sound of the others does not reach it: it only asks. Nothing
  counts as silence while a transcription reconnects or during a pause (Claude, same day).
- The Mac asleep is neither silence nor time to answer: at wake the card goes and the wait starts again (review, same day: without it,
  opening the lid stopped a live meeting).
- « Continuer » leaves it alone for 15 minutes, or until someone speaks again (Claude, same day).
- A Meet tab is recognised by its title « Meet - <name> » too (Mathis, same day).
- Ships with 0.2.0, on the same branch (Mathis, same day).

## Hypotheses
- The window of a Meet from the calendar is titled « Meet - <name> » — to validate at Mathis's next one: « Prendre des notes ? » appears

## Phases

### Phase 1: a forgotten recording asks, then stops with its report
Services: macos
Sensitive: no
Structure: `SouffleCore/Notetaker/MeetingSilence`: pure, when to ask, withdraw, stop; `MeetingRecorder` feeds it and holds the question;
`Meetings/UI/EndQuestionCard`: the card, in the place of the recording tab.
Interfaces: `MeetingRecorder.endQuestion`, `.keepRecording()`, `.isInCall`; `RecordingTabModel.Phase.endQuestion(stopsAlone:)`.
- [x] `MeetingSilence` and its tests
- [x] The recorder: words, notes, pauses, reconnections; the bench plays a meeting that falls silent
- [x] The card, drawn on both edges, shown even with the tab hidden or the call window open
- [x] Meet tabs with a name
States: asking, with or without the automatic stop.
Verification: `./scripts/test.sh` passes; `./scripts/meeting-bench/run.sh` passes, `quiet` included; live: a recording started by hand,
3 minutes of silence → the card; « Arrêter » → the report.
Out of scope: cutting the silence at the end out of the meeting's length.

## Out of scope
The existing end of a recognised call, unchanged.

## Rollback
No data changes. A fault: a new version without the question.

## Open questions
None.
