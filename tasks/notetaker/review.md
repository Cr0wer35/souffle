# Review: notetaker

## Review of 2026-12-12

Reviewer: s:reviewer (Opus), fresh context, diff `origin/main...feature/notetaker-settings` (102 files, 6557 lines, phases 1 to 8).

### FINDINGS

- [critical] `MeetingRecorder.swift:134-139` (with `MeetingDetailView.swift:125`, `PrivacyPane.swift:117-120`): the recorder's final write upserts the meeting, so a meeting deleted during recording, or by « Supprimer toutes les réunions » in the ≤ 10 s closing window, is re-inserted whole (segments, FTS) and its transcript is then sent to Anthropic for notes. The confirmation had promised it could not be recovered.
- [major] `PaletteModel.swift:119,135` (cause: `.meetings` in `Tab.allCases`): with the Notetaker off, ⌘K offers « Réunions » and ↩ opens an empty pane.
- [major] `MeetingRecorder.swift:317-321` + `SQLiteMeetingStore` upsert: a title renamed during recording is overwritten by the default title at close, then replaced by Claude's.
- [major] `StoredMeetings.swift:49-57, 97-108`: « Supprimer toutes les réunions » and the retention purge fail silently (log only); the purge stops at the first failing delete until 24 h later. Same class as 298bb27 for dictations.
- [major] `MeetingRecorder.swift:133-138`: « Réunion enregistrée » shows before the final write; a failed final write leaves the meeting `recording` with no message.

### UNVERIFIED
- No `quality` section in `.claude/socle.json`: duplicate detection by hand only.
- SwiftUI render views and Core Audio capture skimmed only; capture is proven by the live probe.
- Live hypotheses (Souffle excluded from the tap, `Privacy_AudioCapture` anchor, FTS5 secure-delete on macOS 14.4) cannot be read from code.

Max severity: critical
VERDICT: ship: no
Ship allowed: no

## Review of 2026-12-12 (second pass, after 3ae1a05..d462138)

Reviewer: s:reviewer (Opus), fresh context. First-review findings: resurrection closed in storage (`finishRecording` is an UPDATE, `notFound` otherwise); ⌘K closed; renamed title closed; silent purge/delete closed; « Réunion enregistrée » too early closed for a final write that throws, reopened by finding 1.

### FINDINGS

- [critical] `MeetingRecorder.swift:377-378` + `RecordingClose.swift:588-589`: a meeting whose initial INSERT failed is treated as deleted by the user. Capture runs for the whole call (audio sent to ElevenLabs), every append logs `notFound`, and at « Arrêter » the tab vanishes: no meeting, no message, no notes.
- [major] `PrivacyPane.swift:198-199`: the confirmation action of « Supprimer toutes les réunions » does not re-check recordings in progress; a recording started while the dialog is open is erased, and was not in the announced count.
- [minor] `MeetingRecorder.Outcome` duplicates `RecordingEnd` without `deleted`; `end()` translates case by case.

### UNVERIFIED
- Whether the SwiftUI confirmation dialog leaves the call card and the menu bar clickable (finding 2 depends on it): live only.
- No `quality` section: duplicates checked by hand. Render views and Core Audio capture not reread.

Max severity: critical
VERDICT: ship: no
Ship allowed: no

## Review of 2026-12-12 (third pass, after 0c94ded..ad2ce56)

Reviewer: s:reviewer (Opus), fresh context. Second-pass findings all closed: capture starts only after the meeting row is written; the dialog re-checks recordings and storage spares `recording` rows; one end enum. The narrowed test loses no coverage.

### FINDINGS

- [major] `StoredMeetings.swift:79` + `PrivacyPane.swift:15,109,120`: the meeting count is refreshed only when the pane appears and after a deletion; stopping a recording while the pane is open leaves « Supprimer 3 réunions » announced while 4 are erased.
- [minor] `ActiveMeeting.created` is always true when read; the `.meetingGone → .notSaved` branch is unreachable and its test covers no production state.
- [minor] `MeetingRecorder.swift:89-92`: a failed creation shows `.notSaved` over a meeting still closing, whose own result is then never shown.
- [minor] `RecordingStart.begin` drops the error cause from the log.
- [minor] A final write that fails (other than `notFound`) leaves the row `recording` until next launch: spared by deleteAll and the purge, left out of the count.

### UNVERIFIED
- Call card and menu bar clickable under the SwiftUI dialog: live only.
- Launch-time Task ordering (marking interrupted vs first refresh/purge): FIFO in practice, not guaranteed.

Max severity: major
VERDICT: ship: yes
Ship allowed: yes
