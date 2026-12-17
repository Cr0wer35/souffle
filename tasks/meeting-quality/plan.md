---
validated: yes (Mathis, 2026-12-14, on the mock-ups: « A. Le chat à côté du compte rendu très bien comme cela […] C'est très bien. J'aimerais bien que tu fasses une passe globale sur tous les trucs dans le même style »)
track: full
branch: feature/souffle-complet
services: macos, server
---

# meeting-quality: the chat stays and writes live, the compte rendu is yours, one style everywhere

## Context

Mathis, 2026-12-14, after two more real calls. The whole works; the transcript has wrong words (two sentences nobody
said), the tabs are hard to read, an answer arrives all at once and is lost when leaving the page (« j'arrive plus à le
retrouver »), the « … » menu is plain, the compte rendu should follow each person's instructions.
Research and measures: `docs/research/meeting-models.md`. Clickable mock-ups, the reference over this text:
https://claude.ai/artifact/21vuNdv2GrkNwX6WuiSZmM

## Decisions

- The chat sits beside the compte rendu (mock-up A); a « Questions » tab when the window is narrow (Mathis, 2026-12-14).
- The same style over the whole app (Mathis, 2026-12-14).

Accepted, to confirm (Claude's choices):
- Questions and answers are kept on the Mac with their meeting, in a new table, and deleted with it. He asked to find them
  again; the place is mine.
- The transcript's own plan is apart, `tasks/meeting-transcript/plan.md`: it keeps sound on the Mac, which he has not decided.

## Phases

### Phase 1: an answer writes itself, and is still there tomorrow
Services: macos, server
Sensitive: yes
« Questions » becomes a place: beside the compte rendu on the page, a tab in the small window. The call's questions follow
the meeting onto its page. Kept on the Mac with the meeting, deleted with it.
Interfaces: `AnthropicClient` gains a streamed send; the relay passes a streamed body through and counts its tokens at the end.
- [x] Questions stored (database format 6), covered by deletion, retention and « Tout effacer »; Confidentialité says so.
- [x] Streaming, with a stop button; an answer cut by the network keeps what arrived and says so.
- [x] Server: `stream` allowed, tokens counted even when the app leaves before the end.
- [x] The transcript marked for the prompt cache: the next questions read it at a twentieth of the price.
- [x] Suggestions: two fixed, two written with the compte rendu (a field added to the same call: no extra request).
- [x] Icons on the tabs; mail shown as a mail; « Copier », « Plus court ».
Verification: `make test`, `cargo test`; live: ask for the mail, leave the page, quit, reopen, it is there.

### Phase 2: the compte rendu follows your instructions
Services: macos
Sensitive: no
Standard, Court, Détaillé, or « À ma façon » in your own words. Default in Réglages › Réunions with an example beside it;
per meeting from the « … » menu, redrawn (icons, groups, keyboard, VoiceOver).
Interfaces: `MeetingNotesPrompt.make` takes a style and instructions; the notes gain free sections.
- [x] Every version written is kept: going back costs nothing. Table `meeting_reports`, in the migration of phase 1 (format 6).
- [x] Instructions are the user's, yet never allow inventing: the rules on facts stay above them. Tested on the bench.
  Invited to invent twice, 3 runs each: nothing invented (`docs/research/meeting-models.md`).
Verification: the report bench on each style, the same 13 facts where the style keeps them; renders reviewed.

### Phase 3: the rest of the app, in the same style
Services: macos
Sensitive: no
What he liked in the mock-ups, everywhere: an icon before each tab's name, choices shown as small drawings, menus redrawn
with icons and groups, an example beside a setting, the mascot when Souffle works or a page is empty, few words.
Interfaces: none
- [x] Every page rendered, compared with the mock-ups, and the differences listed in `ui-review.md` before any change.
- [x] Shared pieces changed once in `DesignSystem/`, then each page.
Verification: before and after renders of every page sent to Mathis; `make test`.

## Hypotheses
- None.

## Open questions
- None.

## Out of scope
- Chat over several meetings; sharing a compte rendu by link.

## Rollback
Phase 1 raises the database format: the copy made by `backup-database.sh` is the way back. Phase 2 is a setting.
