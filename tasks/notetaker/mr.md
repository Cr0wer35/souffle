## Notetaker: Souffle takes the notes of your calls, in French

### Context
Souffle only handled dictation. The Notetaker records both sides of a call (your microphone and the Mac's sound, Souffle excluded), transcribes it live and writes a French compte rendu at the end: en bref, decisions, who does what, open points.

### Changes
- **macos**:
  - Pure core: meeting state machine, audio timeline, notes schema, call detection policy, retention rules, recording start and close decisions.
  - Storage in `souffle.db` (migrations v3, v4): meetings, segments, gaps, speaker names, FTS search, `deleted_meetings` tombstones. Deletion leaves no readable content.
  - Capture of the microphone and the Mac's sound through Core Audio, and live transcription by ElevenLabs on two sockets with reconnection. No audio is kept.
  - Recording from the menu bar or from the call card (Meet, Teams, Zoom…), a tab on the right edge of the screen with pause, and a « Compte rendu prêt » card.
  - « Réunions » tab: list, search, detail with a timed transcript, voices that can be renamed, copy, regenerate and delete.
  - Notes written by Anthropic through the client shared with Live correction.
  - Réglages › Réunions (experimental, off by default), retention (forever, 30 days, 90 days, 1 year), and Confidentialité texts.
  - Every way to delete is guarded. A deleted meeting never comes back. A meeting being recorded is never erased. Failures show in Confidentialité.
- Off by default: nothing runs and nothing is asked until it is turned on in Réglages.

### Tests
- Run: `./scripts/test.sh` → 0, 381 tests in 75 suites. `swift build --build-system native -c release` → 0.
- Reviews: three passes in a fresh context (`tasks/notetaker/review.md`). The last one returned ship: yes; its major and four minors were fixed after it, each test written first.
- Not run: everything live. **Merge only after the grouped live checks with Mathis**: the six sessions of « Live checks for Mathis » in `plan.md`. They cover the capture probe (with echo), turning the Notetaker on, a real Meet or Teams recording with pause, the notes, call detection, privacy and retention. The legal wording of the consent message still has to be reread before anyone else uses it.

### Rollout
Nothing special: off by default. The migrations only add tables and columns.

### Rollback
Turn the Notetaker off in Réglages, or revert the merge. The tables added by the migrations stay in `souffle.db`, unused; « Supprimer toutes les réunions » empties them.

### Related merge requests
- #30 (Live correction) shares the Anthropic client; those files are byte-identical. The two branches conflict on five shared files (AppDelegate, PrivacyPane, Log, docs/architecture.md, icons.py). Merge #30 first: I then merge main into this branch and resolve them.
