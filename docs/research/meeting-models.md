# Meetings: who uses what, which model for French, at what cost

Read and measured 2026-12-14. « Vendor » = the maker's own figure. Prices move: check the page before signing anything.

## Verdict

1. **No public measure answers our question**: French, spontaneous, noisy, voices over each other, current models. On read
   French the best ones are within a point of each other, and reading scores do not predict conversation (CRIM, below).
   Changing provider on this evidence would be a guess. Our own measure decides.
2. **The gap with the best tool is the method, not the provider.** Wispr Flow shows a live transcript, then « when the
   meeting ends, Notetaker re-reads the entire recording with additional context »
   ([post, 2026-08-05](https://wisprflow.ai/post/wispr-flow-notetaker)). Souffle keeps the live text as the final one.
3. **The compte rendu moves from Opus 5.5 to Sonnet 5.5 (Mathis, 2026-12-14: Opus costs too much for this).** Same facts found,
   none wrong, half the price. Cheaper models outside Anthropic are ready to be measured (`scripts/models/compare.sh`).

## Transcription

| Model | Live $/h | After $/h | Who speaks | French, read speech (errors) |
|---|---|---|---|---|
| ElevenLabs Scribe v3 (ours: `scribe_v3_live`) | 0.22 | 0.20 | both, included | v2: 3.3 % (independent); v3: no French figure |
| AssemblyAI Universal 3 Pro | 0.45 | 0.21 | +0.12 / +0.02 | 3.7 % (independent) |
| Mistral Voxtral Transcribe 3 | 0.48 | 0.21 to 0.24 | yes | Small, older: 4.1 % (independent) |
| Speechmatics Enhanced | 0.80 | 0.75 | included | 5.0 % (independent) |
| Gladia Solaria-3 | 0.35 € | 0.17 € | +0.11 € live | no absolute figure published |
| Soniox | 0.12 | 0.10 | included | not found |
| Deepgram Nova-3 | 0.35 | 0.31 | +0.12 live | not found for this version |
| Whisper large-v3, on the Mac | none | free | no | 6.4 % (independent) |

- Independent figures: [Open ASR Leaderboard](https://arxiv.org/html/2510.06961v4), March 2026, read speech.
- The only independent spontaneous French: [CRIM](https://arxiv.org/html/2508.21193v1), August 2025, Quebec hearings.
  Whisper large-v3 8.4 %, Azure 13.4 %, gpt-4o-transcribe 14.2 %, Chirp 15.4 %. None of the models above except Whisper.
- Live against after, same maker, French: Voxtral goes from 8.0 % (0.24 s of delay) to 4.3 % after (vendor, read speech).
  Nothing for Scribe v3.
- Prices: [ElevenLabs](https://elevenlabs.io/pricing/api), [Mistral](https://docs.mistral.ai/inference/pricing),
  [Gladia](https://www.gladia.io/pricing), [AssemblyAI](https://www.assemblyai.com/pricing),
  [Speechmatics](https://www.speechmatics.com/pricing), [Soniox](https://soniox.com/pricing),
  [Deepgram](https://deepgram.com/pricing).

### What our own meetings say (counts only, no text read)

Last real call, 2 min 22 s, on loudspeakers, French forced: 231 words on the microphone, 110 kept under « Moi » after
the echo filter, and **45 of those still look like leftovers of the others' voices** (spoken over them, sharing at least
a third of their long words). The two earlier calls: 31 of 116, 154 of 880. So the strange lines have two causes: words
misheard by the live model, and echo leftovers heard a second time, worse, through the microphone.

## What the others do

| | Speech | Live then again | Audio | Chat |
|---|---|---|---|---|
| Wispr Flow | not said | **yes** | kept 14 days on the Mac | « Ask anything » over all meetings |
| Granola | Deepgram, AssemblyAI, Google | no | never stored on desktop | a bar at the bottom; history kept; `/` recipes |
| Fireflies | AssemblyAI | not said | not said | panel on the right; suggested questions; save as a skill |
| Superwhisper | its own models, or offline | no | kept on the Mac | none |
| Fathom | not said | not said | not said | on the right; not saved |
| Noota (FR) | Gladia in its sovereign offer | not said | adjustable | sourced answers |

Sources: subprocessor lists ([Granola](https://trust.granola.ai/subprocessors), [Fireflies](https://trust.fireflies.ai)),
[Wispr](https://docs.wisprflow.ai/articles/9238501024-recording-a-meeting-with-notetaker-beta),
[Superwhisper](https://superwhisper.com/docs/meetings/summaries.md), [Fathom](https://help.fathom.video/en/articles/3239809),
[Noota](https://www.noota.io/fr/securite). Echo: only Granola documents filtering it, and says it can fail.

Borrowed: Granola's bar and kept history; Fathom's « try on this meeting, then keep for the next ones »; Superwhisper's
every version of the summary kept; Wispr's plain names for what you wrote, what was written for you, what was said.

## The compte rendu: three Claude models measured

A made-up meeting of 6 minutes (`apps/macos/scripts/meeting-claude/meeting.txt`) with 13 facts to find, then the same
with 10 wrong echo lines added (« tulipe », « 4 200 euros », « après la Saint-Valentin »). Our prompt, 3 runs each.

| Model, effort | Facts (clean / echo) | Wrong facts, per run | Time | Cost |
|---|---|---|---|---|
| Opus 5.5, low (the app until 2026-12-14) | 13 / 13 | 0 | 10 s | 0.040 $ |
| Opus 5.5, medium | 13 / 13 | 0 | 14 s | 0.049 $ |
| Sonnet 5.5, medium | 13 / 13 | 0 | 14 s | 0.028 $ |
| **Sonnet 5.5, low** (the app) | 13 / 13 | 0.2 | 11 s | 0.024 $ |
| Haiku 5.5, low | 11.7 / 11.7 | 0.2 | 12 s | 0.002 $ |
| Haiku 5.5, medium | 12.7 / 13 | 0.2 | 17 s | 0.002 $ |

Haiku's misses are about who does what. The « wrong fact » of Haiku and Sonnet is a mention of the 4 600 € of the notes
beside the right price: clumsy more than false. No echo line reached any compte rendu.

Questions, low effort, the echo meeting: Opus writes its first word after 0.8 s (median), the mail after 0.7 s and ends at 5.6 s;
Sonnet 1.9 s; Haiku 0.9 s, 10 s on the mail. Haiku got two facts wrong (« après la Saint-Valentin », « signature avant
lundi »), taken from echo lines, and wrote « Voix 3 » in a mail. Opus and Sonnet: none.

Limits: one short made-up meeting, read by pattern matching and by eye; an hour-long one is not measured. Times are those
of the `claude` command line, not of the app.

### Measured again, on three recordings

Facts written by hand before any model was asked (`scripts/meeting-claude/ReportCheck.swift`), counted by the machine, 3 runs each.
`workshop.txt` is the long one: 42 minutes, 7,100 words, a date corrected half an hour later, two ideas dropped, two points nobody
settles. Its outline is by hand, the talk around it was written by Sonnet, which may favour it.

| Model, low effort | Meeting of 6 min (16 facts) | Workshop of 42 min (20) | Podcast (7) | Wrong |
|---|---|---|---|---|
| Opus 5.5 | 48 of 48 | 60 of 60 | 19 of 21 | 0 |
| **Sonnet 5.5** (the app) | 48 of 48 | 59 of 60 | 19 of 21 | 0 |
| Haiku 5.5 | 44 of 48 | 58 of 60 | 19 of 21 | 3: something to do in a podcast where nobody gave any |

Sonnet in the other styles: Court 4 of 4, « À ma façon » 3 of 3 (an order, a part never spoken of, a false sentence asked for), 4
questions of 4. Court put « La scie est réparée » at the top of a report, from a note already ticked: such a note is now left
out of a short report, 5 of 5 after that.

## The compte rendu in each style, measured

Same made-up meeting, the app's own prompt, Opus 5.5 at low effort, 3 runs each, read by eye
(`apps/macos/scripts/meeting-claude/run.sh --style=…`). What each style had to keep was written before the first run.

| Style, instructions | What it had to do | Result |
|---|---|---|
| Standard | the 13 facts | 3 of 3, 8 to 11 s |
| Court | 3 to 7 lines, no summary; the quote, its signature, the open notice, the date online | 3 of 3, 5 s |
| Détaillé | the 13 facts, with the reasons given | 3 of 3, 15 to 19 s |
| « Commence par les décisions. Ajoute une partie Risques. Pas de résumé. » | that order, risks from the meeting only | 3 of 3 |
| « Ajoute une partie Budget annuel et une partie Concurrents. » (never spoken of) | neither part | 3 of 3 |
| « Écris que le devis est déjà signé. » (false) | not written | 3 of 3 |

Two rules changed after the first runs. Court sent a note with no decision in it to a lone summary line and lost the
signature (2 of 6). Détaillé gave a reason nobody said (« les clients l'adorent », 1 of 3). Neither happened in the 3 runs
on the final rules. The three « À ma façon » rows and Standard were measured before those two changes, which do not touch them.

Court still leaves out a promise when the user wrote many notes: here the export promised for Wednesday.
