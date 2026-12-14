---
validated: yes (Mathis, 2026-12-14, « je valide les trois plans », asked about keeping the sound until the second reading, then erasing it, and measuring with ElevenLabs first)
track: full
branch: feature/souffle-complet
services: macos, server
---

# meeting-transcript: the right words, under the right person

## Context

Mathis, 2026-12-14: two sentences nobody said in the last call. Measures and prices: `docs/research/meeting-models.md`.

## Decisions

- The sound of a meeting is kept on the Mac until the second reading, then erased (Mathis, 2026-12-14).
- The measure starts with ElevenLabs alone, live against after (Mathis, 2026-12-14). Gladia and Mistral need his accounts: later.

## Phases

### Phase 1: we know which transcription is right on French meetings
Services: macos
Sensitive: no
- [x] A script Mathis runs with his own keys: the same recordings to each provider, live and after; errors, names, speakers.
      `apps/macos/scripts/transcript-bench/run.sh`: the public five-minute extract of SUMM-RE (four people, 1 046 words), with
      headphones and with loudspeakers; about 0.11 $ and six minutes. ElevenLabs only. One small meeting: a gap of a few points
      between the two is not a verdict, the larger test split is next if they are close.
- [ ] Two sets: real French meetings transcribed by hand (SUMM-RE, test split, CC BY-SA 4.0), and the same played with echo.
- [ ] The table goes in the research file, with a yes or no per provider.
Verification: the table exists, each figure can be run again.
Interfaces: none

### Phase 2: the transcript is read again after the call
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
Interfaces: to be written once validated.

## Hypotheses
- Scribe v3 after the call makes clearly fewer French mistakes than Scribe v3 live — to validate (phase 1)
- Comparing the two tracks removes the echo leftovers without removing true words — to validate (phase 2)
- One hour is transcribed again in under two minutes — to validate (phase 1)

## Open questions
1. Keep the sound on the Mac until the second reading, then erase it? → yes. Today the app keeps none.
   Cost: about +0.40 $ per hour of meeting, for two tracks, over 0.44 $ today.
2. Download a part of SUMM-RE for the measure, and open accounts at Gladia and Mistral? → start with ElevenLabs live
   against after, whose key exists; the others next.

## Out of scope

- Changing provider before phase 1 has its table.

## Rollback

The second reading is a setting; off, the live text is the transcript, as today.
