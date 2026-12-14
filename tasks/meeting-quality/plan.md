---
validated: no
track: full
branch: feature/souffle-complet
services: macos, server
---

# meeting-quality: the chat stays and writes live, the compte rendu is yours, the transcript is right

## Context

Mathis, 2026-12-14, after two more real calls. The whole works; the transcript has wrong words (two sentences nobody
said), the tabs are hard to read, an answer arrives all at once and is lost when leaving the page (« j'arrive plus à le
retrouver »), the « … » menu is plain, the compte rendu should follow each person's instructions.
Research and measures: `docs/research/meeting-models.md`. Clickable mock-ups, the reference over this text:
https://claude.ai/artifact/GxxCwS7W39WuRg2SqgBuAf

## Decisions

- None yet. Recommended answers are under Open questions.

## Phases

### Phase 1: an answer writes itself, and is still there tomorrow
Services: macos, server
Sensitive: yes
« Questions » becomes a place: beside the compte rendu on the page, a tab in the small window. The call's questions follow
the meeting onto its page. Kept on the Mac with the meeting, deleted with it.
Interfaces: `AnthropicClient` gains a streamed send; the relay passes a streamed body through and counts its tokens at the end.
- [ ] Questions stored (database format 6), covered by deletion, retention and « Tout effacer »; Confidentialité says so.
- [ ] Streaming, with a stop button; an answer cut by the network keeps what arrived and says so.
- [ ] Server: `stream` allowed, tokens counted even when the app leaves before the end.
- [ ] The transcript marked for the prompt cache: the next questions read it at a twentieth of the price.
- [ ] Suggestions: two fixed, two written with the compte rendu (a field added to the same call: no extra request).
- [ ] Icons on the tabs; mail shown as a mail; « Copier », « Plus court ».
Verification: `make test`, `cargo test`; live: ask for the mail, leave the page, quit, reopen, it is there.

### Phase 2: the compte rendu follows your instructions
Services: macos
Sensitive: no
Standard, Court, Détaillé, or « À ma façon » in your own words. Default in Réglages › Réunions with an example beside it;
per meeting from the « … » menu, redrawn (icons, groups, keyboard, VoiceOver).
Interfaces: `MeetingNotesPrompt.make` takes a style and instructions; the notes gain free sections.
- [ ] Every version written is kept: going back costs nothing.
- [ ] Instructions are the user's, yet never allow inventing: the rules on facts stay above them. Tested on the bench.
Verification: the report bench on each style, the same 13 facts where the style keeps them; renders reviewed.

### Phase 3: we know which transcription is right on French meetings
Services: macos
Sensitive: no
- [ ] A script Mathis runs with his own keys: the same recordings to each provider, live and after; errors, names, speakers.
- [ ] Two sets: real French meetings transcribed by hand (SUMM-RE, test split, CC BY-SA 4.0), and the same played with echo.
- [ ] The table goes in the research file, with a yes or no per provider.
Verification: the table exists, each figure can be run again.

### Phase 4: the transcript is read again after the call
Services: macos, server
Sensitive: yes
Both tracks are kept in a private file during the call, sent once at the end with the dictionary, then erased. The live
text stays until the better one arrives, and stays for good if it fails. Echo is settled there, with both tracks in hand.
- [ ] The file: erased after success, after the last retry, and at launch if a crash left one. Never in a backup.
- [ ] « Moi » compared with the others' track (words, time, loudness) before keeping a line.
- [ ] Names given to voices and notes survive the new text; the compte rendu is written from it.
- [ ] Confidentialité, onboarding: the sound is kept on the Mac until the transcript is ready, then erased.
Verification: meeting bench with a crash, no network and a refusal at each step; live: the last call's kind of echo, under
5 % of « Moi » words belonging to others.

## Hypotheses
- Scribe v3 after the call makes clearly fewer French mistakes than Scribe v3 live — to validate (phase 3)
- Comparing the two tracks removes the echo leftovers without removing true words — to validate (phase 4)
- One hour is transcribed again in under two minutes — to validate (phase 3)

## Open questions
1. Chat beside the compte rendu (A) or a « Questions » tab (B)? → A when the window is wide; B by itself when it is narrow.
2. Keep the sound on the Mac until the second reading, then erase it? → yes. Today the app keeps none.
   Cost: about +0.40 $ per hour of meeting, for two tracks, over 0.44 $ today.
3. Download a part of SUMM-RE for the measure, and open accounts at Gladia and Mistral? → start with ElevenLabs live
   against after, whose key exists; the others next.

## Out of scope
- Chat over several meetings; sharing a compte rendu by link.

## Rollback
Phase 1 raises the database format: the copy made by `backup-database.sh` is the way back. Phases 2 and 4 are settings.
