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

## Review of 2026-12-13 (reliability fixes, f0d7c89 and 76c6ee3)

Reviewer: s:reviewer (Opus), fresh context. Replayed with a private copy of the bench (loopback only, the app's own files, the
app's real delays unless said otherwise). Paths are relative to `apps/macos/Sources/`. No test suite run, app not launched,
real ElevenLabs not called. The replayed files are those of 76c6ee3 (compared); only two delays were made adjustable, at their
real values for findings 1 to 4. The soak in progress was left alone, but the replays ran beside it from about 21:05 to 21:25.

### FINDINGS

1. **[critical] `Souffle/Meetings/Transcription/ScribeLiveSession.swift:93` (with `:133-134` and `:165`): a pause or a stop
   hides what the network never delivered.** `audioEnded` is believed as soon as 4 s have passed after the commit, or as
   soon as the connection falls after the end of the audio. `TranscribedPosition` is not looked at, so no gap is written.
   - Scenario A: the network goes silent, the user stops (or pauses) 6 s later. Replayed: 8.5 s lost on each side, 0 gaps,
     « Réunion enregistrée ».
   - Scenario B: the network is cut 0.1 s after a pause or a stop. Replayed: 2.5 s lost, 0 gaps.
   - Claim 2 (« never lost silently ») and the plan's line « Pause or stop while the network is away » are false there.
   - Way out: when the audio ends, compare `progress` with the end of the audio; reconnect, or yield `connectionLost`.

2. **[critical] `Souffle/Dictation/Transcription/ScribeSocket.swift:132` and `:115`: a network that goes silent in the first
   3 s of a session is never detected.** Silence counts only after a first pong, and the first ping leaves after 3 s.
   Until then `confirmedMs` is all that was sent.
   - Scenario: the session opens (start, resume, or any reconnection), the Wi-Fi goes silent 1.5 s later for 10 s.
     Replayed: the network came back, yet 51.5 s out of 51.5 s lost on both sides, 0 gaps, meeting saved as complete.
     On a real network macOS may end up closing the socket after minutes; what was sent before that is still lost
     without a trace, because `confirmedMs` counts it as received.
   - Way out: ping at once, keep « this server answers pings » across sessions, and confirm nothing before a pong once
     that is known.

3. **[critical] `ScribeLiveSession.swift:112` with `Souffle/Meetings/MeetingRecorder.swift:303`: the session from before a
   pause stops the live meeting ten minutes later.** On a plan with a daily allowance, one token holds the day. After a
   pause offline, the old session sleeps between two attempts; the resumed one asks first and keeps the token until the
   end. The old one gets `rateLimited` for 10 minutes, throws `unexpectedClose`, and `lose` closes the meeting.
   - Scenario: trial or paid account, network away 5 s, pause during it, resume when it is back. Replayed at real speed,
     3 of 3: a healthy recording stopped at 613.8 s, « Transcription interrompue », no notes.
   - « The oldest has its audio first » (`TranscriptionTokens.swift:27`) is false: a session waiting to retry is not in
     line. The bench shows the symptom: `pause-offline` takes the whole 10 s budget to close.
   - Way out: a session whose audio has ended never fails the source (it ends with a gap), and keeps its place in line or
     has a short limit.

4. **[critical] `ScribeLiveSession.swift:108`: the delay between attempts overflows.** `1 << attempts` is negative at 63 and 0
   from 64, so `min(…, 8)` gives no delay at all. With attempts that fail at once, this starts about 490 s into an outage.
   - Scenario: ElevenLabs refuses connections while Souffle's server answers. Replayed at real speed, with the server's
     default of 300 tokens a day added to the fake server: 126 tokens after 498 s, then 300 at 520 s. The meeting stops on
     « Limite du jour atteinte »; the 300 are shared with dictation (`server/src/usage/quota.rs`), refused until midnight.
   - Offline or with the user's own keys: a loop with no pause for up to 110 s, on both sides.
   - Even without the overflow, one 10-minute outage costs up to about 150 tokens, so two can use up the day.
   - Way out: bound the exponent; do not ask for a token per attempt without limit.

5. **[major] `SouffleCore/Notetaker/TranscribedPosition.swift:26` and `:40` (`case .committed`): the gap can start
   too late, and words go missing without a trace.** « Received » is taken for « transcribed », less 2 s.
   - Scenario A: after a reconnection 20 s of audio are resent and received at once. The server commits the first 3 s, then
     the connection falls again for more than 20 s. Computed with the real type: committed until 43 s, gap from 58 s; 15 s
     have neither text nor gap.
   - Scenario B: the connection falls between `committed_transcript` and its dated words, which are the ones written.
     Computed: the gap moves from 48 s to 58 s, and the sentence is lost if the outage outlasts the 20 s kept.
   - Way out: until the server has caught up, start from the last committed word; let only the dated message commit.

6. **[major] `TranscribedPosition.swift:20` (`pendingFromMs` inherited): a false gap that can cover most of the meeting.** What
   the previous session left stays « pending » until a commit, even if nobody speaks.
   - Scenario: the user only listens; one cut, then another 30 minutes later. Computed: a microphone gap from 20 s to
     29 min 45 s, shown in the transcript, though nothing was said or lost. `TranscribedPositionTests.inherited` fixes this
     behaviour. Depends on ElevenLabs sending no commit for silence: not verified.
   - Way out: drop the inheritance once the resent audio is confirmed and no partial text has come.

7. **[major] `ScribeLiveSession.swift:53`: the 10 minutes run while the Mac sleeps.** `ContinuousClock` counts sleep; the
   meeting's clock (`systemUptime`) does not.
   - Scenario: the connection falls as the lid closes, the Mac sleeps 15 minutes; the first attempt on waking fails because
     the Wi-Fi is not back, and the meeting stops, interrupted. Read, not replayed.
   - Way out: `SuspendingClock`.

8. **[major] `apps/macos/scripts/meeting-bench/Scenarios.swift:127` and `Verdict.swift:30`: the verdict can pass while the claims are false.** It does run the app's own recorder,
   sessions, connector, token rules and store. But:
   - `soak` accepts any loss (`lostAtMost: seconds`): a meeting lost whole under one gap is « ok »;
   - a gap over words that were written is never a problem, nor is a gap wider than the loss;
   - the fake Souffle is down whenever the fake ElevenLabs is, and has no limit on the number of tokens;
   - speakers are not compared; every half second is speech; no refusal (key, trial, quota) is played;
   - no scenario for findings 1 to 4: freeze then stop or pause, freeze right after opening, recording on for 10 minutes
     after a pause offline, an outage over 8 minutes. The one-hour soak never goes offline for more than 25 s.

9. **[minor] `SouffleCore/Notetaker/TranscriptAssembler.swift:100` and `:59`: voices mixed up around a pause.** A session from
   before the pause that reconnects after it restarts its numbers at 0, and no base is moved: its first voice takes the
   name of the earlier `speaker_0`. The new test expects it. Likewise a new voice in the last words that arrive after a
   quick resume gets the number of the first voice of the next session (computed: Bob 1, Carol 1).

10. **[minor] `ScribeLiveSession.swift:86` with `SouffleCore/TranscriptionError.swift:51`: refusals that will not pass are now retried for 10 minutes instead of 31 s**
    (`unaccepted_terms`, HTTP 400, 402 or 404 with the user's keys). « Reconnexion » is shown meanwhile. Read.

11. **[minor] `ScribeLiveSession.swift:106`: `openedAt` is taken before the token and the handshake.** An opening that took over
    10 s and falls at once counts as « settled » and restarts the 10 minutes. Read.

12. **[minor] `SouffleCore/API/TranscriptionTokens.swift:69`: dictation is not quite unchanged.** Day used up and a closed token
    whose report keeps failing: the refusal came at once, it now comes after 6 s. In the
    same case a meeting shows « Reconnexion » for 10 minutes instead of « Limite du jour atteinte ». Read.

### The claims

| Claim | Holds? |
|---|---|
| 1. Served in order; limit final only without a token of ours | The limit rule, yes. The order, no (finding 3) |
| 2. Silence detected, 10 minutes of retries, 8 s to open, nothing lost silently | 8 s: yes. The rest: findings 1, 2, 4, 5 |
| 3. Last words kept after a pause; final gap | Text kept, yes. Speakers: finding 9. Final gap: only if the loss was noticed (1, 2) |
| 4. Dictation unchanged | Yes for the socket (no ping, no opening limit); finding 12 for the tokens |

Nothing found (read, the doubled words also replayed) on: a ping on a closed socket (the watcher ends with its group), a token never reported after a cancel or a
time-out, the last seconds of two sockets closed together, words doubled after a reconnection, a key refused or a trial
ended (still final at once), the meeting stopped offline (cut after the 10 s budget).

### The findings of the last section of `tasks/server/review.md`

| # | Closed? | How checked |
|---|---|---|
| 1. Two waiters, false daily limit | Yes; but waiting sessions can now starve for good (finding 3 here) | read; the bench results of `pause-quick` and `headphones-pause` read, not rerun |
| 2. Words between two close restarts lost | Yes for the case described | read |
| 3. Second socket reported with an old count | Yes (`TranscriptionTokens.swift:139-141`) | read |
| 4. A report that overtakes its late request | No, unchanged and already accepted as « Left » | read |
| 5. Sign-in link opens the wrong tab | Yes | read |
| 6. Window opened right after the paste | Yes, after 1 s | read, not tried |
| 7. « Plume › Correction » in a comment | Yes | read |

### For Mathis to confirm (plan)
- 10 minutes without network before the meeting stops (marked « Claude's choice » in the plan), and 20 s of audio kept.

### ALREADY SEEN
- Finding 3: the token that holds the day until reported, third form of the same trap.
- Finding 2: an unanswered call that switches a check off instead of refusing.

### UNVERIFIED
- Real ElevenLabs: answers to pings, commits on silence, time to transcribe 20 s sent at once.
- A slow uplink: pongs delayed behind the 20 s resent could pass for silence and restart the session in a loop. Not replayed.
- Finding 7 on a real sleep; findings 10 to 12 read only.
- Result of the one-hour soak: not finished when this was written.
- Duplicates by tool: `socle-quality` has no `quality` section for this repo. By hand: none found.

The verdict rests on findings 1 to 4. 3 and 4 are regressions of this change; 1 and 2 existed before, and are now declared
closed.

MAX SEVERITY: critical
CONFIDENCE: 0.95
VERDICT: ship: no
Ship allowed: no

## Answer of 2026-12-13 to the review above (36fd92e, 66e05d3)

The network logic was redone on one fact instead of patched a third time (plan, « The rule now »). Every scenario below was
red on the old code with the stricter bench, unless said otherwise.

| # | Done | Played by |
|---|---|---|
| 1 | When the audio ends, everything must be received and settled, otherwise the session is reopened; what never comes is a gap | `freeze-stop`, `freeze-pause`, `cut-after-stop`, `cut-after-pause` |
| 2 | First ping at once; answers are expected from the start, and what is known of the server is kept across sessions (`PongHabit`) | `freeze-at-open`, `no-pong`, `no-pong-short` |
| 3 | A stream whose audio is over never throws; it keeps its place in the line of tokens, the next one waits 10 s at most | `pause-offline`, `pause-offline-10m` (the old code did not stop the meeting in my run, but left a gap over written words) |
| 4 | `RetryPace`: no shift past 8 attempts, then 30 s between attempts that use a token | `elevenlabs-down-9m` (300 tokens and the meeting stopped before) |
| 5 | Only the dated message that writes the words settles them; received audio settles nothing until 4 s of quiet | `SettledPositionTests` |
| 6 | Once heard again and quiet, what the previous connection left is settled | `listener`, `SettledPositionTests.listener` |
| 7 | `SuspendingClock` | read only |
| 8 | Bounded losses in `soak`, gaps over written words, false gaps, mixed voices, tokens (300 a day), ElevenLabs down alone | the bench itself |
| 9 | Spans named by the recorder, voices numbered when first heard | `TranscriptAssemblerTests`, `pause-quick` |
| 10 | HTTP 4xx and refused requests give up after 30 s | read only |
| 11 | Taken once the session is open | read only |
| 12 | A dictation is told at once. A meeting whose report keeps failing still shows « Reconnexion »: left | `dictationDoesNotWait` |

Found on the way by the stricter bench: the Mac's sound also receives the dated words without speakers, 0.1 s before those
that are written; taken as proof, they closed the session too early.

## Review of 2026-12-13 (rework, 36fd92e..HEAD)

Reviewer: s:reviewer (Opus), fresh context. HEAD was be41a5d. Replayed with a private copy of the bench: loopback only, the
app's own files and real delays. Only the fake server was made adjustable (time before the dated words, rhythm of the commits and
partial texts, delay of the pongs, slow uplink) and scenarios were added. Paths are relative to `apps/macos/Sources/`. App not
launched, ElevenLabs not called, no code edited, the two runs in progress left alone.

The design is right: one position, proved, kept across connections. Three of its proofs are not proofs (1, 2, 4).

### FINDINGS

1. **[critical] `SouffleCore/Notetaker/SettledPosition.swift:70` (`hasLastWords`), used in
   `Souffle/Meetings/Transcription/ScribeLiveSession.swift:181`: words said just before a stop or a pause are still lost without a
   gap.** Dated words that arrive after all the audio was received are taken for the last ones. They may belong to an
   earlier commit. `apply` also clears `isSpeaking` (`:56`), even if a partial text of the next sentence came before them.
   If the connection falls then, the stream says `.ended` and no gap is written.
   - Scenario A: stop while the previous sentence is being dated, connection cut 0.5 s later. Replayed (dated words after
     0.9 s, stop at ten different moments): 1 run of 10 fails, 1 s lost on both sides, 0 gaps.
   - Scenario B: network away 3 s, stop during it, the 19 s kept are resent, the server dates them sentence by sentence, the
     connection falls 2 to 4 s later. Replayed: 4 runs of 7 fail, w30 to w37 (4.5 s) lost, 0 gaps, « Réunion enregistrée ».
   - `cut-after-stop` passes because it cuts 0.1 s after a stop placed at one moment only. The test `lastWords` only plays
     the partial text after the dated words, not before.
   - Way out: after the end of the audio, only `isSettled` means complete. Otherwise reopen, at the cost of one token.

2. **[major] `SettledPosition.swift:41`: the silence of a dead network counts as silence in the room.** The 4 quiet seconds run
   while nothing can arrive. A live network is only declared silent after 9 s.
   - Scenario: the network goes silent just after someone starts a sentence, for longer than the 20 s kept. Replayed (45 s,
     38 moments, partial text after 0.5 s): 2 runs of 38 lose w23 and w24 (1 s) on the Mac's sound without a trace; the gap
     starts at 12.1 s instead of 11.0 s.
   - Way out: stop the 4 s at the server's last sign of life (pong or message).

3. **[major] `Souffle/Meetings/MeetingRecorder.swift:177` with `SouffleCore/Notetaker/TranscriptAssembler.swift:172`: a capture that
   is down when the meeting stops, pauses or starts leaves no gap.** A gap is only written when a later chunk arrives
   (`AudioTimeline`). At the end of a span, the stream says `.ended` for the audio it had; nothing compares that audio with the
   end of the span. At the start, the first `settled` jumps over the delay, whatever its length.
   - Scenario: AirPods removed, then « Arrêter ». Replayed: captures down for the last 3 s, then 6 s: 0 gaps. Captures that
     start 6 s late: 0 gaps.
   - Existed before this change, but contradicts the promise. The bench cannot see it: sound that is not captured is not
     counted as said.
   - Way out: at the end of a span, a gap from the end of the audio received to the end of the span, past the usual 1 s; at
     the start, the same past 2 s.

4. **[major] `SettledPosition.swift:41-45`: an ordinary stop now takes 5 to 10 s, and can end on a false gap.** The quiet 4 s run
   once for the passage already waiting, then again for the rest, and any dated text restarts them. Before, it was 4 s.
   The bench always speaks up to the stop, so it only sees the fast case.
   - Scenario: everybody is silent for 0.5 to 5 s, then « Arrêter ». Replayed: 5.5 to 8.7 s with dated words after 0.4 s; 6.3 to
     9.5 s after 1.2 s; after 2 s, two runs of four reach the 10 s budget and write a gap (0.7 and 1.7 s) where nothing was lost.
   - Quitting in silence always writes one: 1 s and 3 s of silence replayed, gaps of 1.1 and 3.0 s.
   - After a quick pause and resume on a daily plan, the old socket keeps the token longer than `releaseLimit` (6 s): a healthy
     recording shows « Reconnexion » for 1 s (replayed, `resume` 0.5 s after the pause).
   - Way out: once all the audio is received, one single wait of 4 s since the last text, for everything up to the end.

5. **[major] `ScribeLiveSession.swift:194-196`: a stop can pass a healthy network for a dead one.** Live pings are 3 s apart. At
   the stop, the limit drops at once from 9 s to 3 s, counted from the last answer, which may be just over 3 s old.
   - Scenario: one side has said nothing for a while, then stop or pause. Replayed (pongs after 100 ms, 63 moments 50 ms
     apart): 5 sessions reopened for nothing, all closed in 10 s, 3 with a false gap of about 2.3 s.
   - Way out: after the stop, count the 3 s from the first ping sent since.

6. **[minor] `SettledPosition.swift:51` and `:61`: a partial text that is taken back blocks the position.** An empty partial does not
   clear `isSpeaking`. Computed with the real type: « hum » at 20 s, taken back at 21 s, then 30 minutes of silence: settled stays
   at 10 s, so the next cut or the stop writes a 30-minute gap where nothing was lost. Depends on ElevenLabs sending no
   commit in that case: not verified. A major if it does.

7. **[minor] `SouffleCore/API/TranscriptionTokens.swift:80`: a dictation can be refused for the day when the day is not used up.** « Son
   jeton d'avant ne retenait que dix minutes » is all that is left once less than 10 of the 60 minutes remain.
   - Scenario: 5 minutes left, a second dictation starts while the first gets its last words. Replayed with the real actor and
     the server's rule: `dailyLimitReached` at once; asked again 1.5 s later: served, 295 s left. It waited before.
   - Way out: refuse at once only when no dictation socket is still open.

8. **[minor] `TranscriptionTokens.swift:57`: the place in line is lost as soon as a token is granted.** A stream cut just after a pause,
   and resumed within its 1 s wait, goes behind the new one, which holds the day's token.
   - Replayed (resume 0.2 and 0.6 s after the cut): the last words wait for the end of the meeting, which takes 9.9 s to close.
     Read: after 10 minutes of recording they are given up, and become a gap. So answer 3 (« keeps its place ») holds only before the
     first token.

9. **[minor] `ScribeLiveSession.swift:127`: a connection that falls every 11 or 12 s resets the pace each time.** Replayed, cut every
   11.5 s for 150 s: 30 tokens. At that rate the 300 of the day, dictation included, last 25 minutes.

10. **[minor] `TranscriptAssembler.swift:147-148`: what a span lost before a pause is only written as a gap at the end of the meeting.** A crash in
    between leaves no trace of it: `markInterruptedRecordings` adds no gap. Read.

11. **[minor] Comments and plan that no longer match.** `TranscriptionTokens.swift:17` (« il laisse 4 s aux derniers mots ») and
    `ScribeLiveSession.swift:211` (« quatre secondes plus tard »): see finding 4. `plan.md:46` (6 s, now 12), `:48` (the
    limit of a quick resume), `:137` (`connectionLost(atMs:)`).

### The promise

| Promise | Holds? |
|---|---|
| Nothing lost without a gap | No: findings 1, 2, 3 (and 10 after a crash) |
| A gap never covers written words | Yes in every run |
| A gap never covers minutes where nothing was lost | Seconds, often: 4 and 5. Minutes: only if finding 6 is confirmed live |
| One stream never stops a healthy meeting | Yes once its audio is over. A live stream refused for 30 s, or down for 10 minutes, still stops it, as planned |
| Tokens are not burnt | Yes in a long outage (52 for 9 minutes in your run); finding 9 otherwise |
| Dictation unchanged | Yes for the socket (read); finding 7 for the tokens |

The 12 findings of the previous review: closed, except 1 (here 1) and 12 (here 7). 3 and 11 are closed; 8 is closed for what it
listed, and the bench still lacks silence before a stop, varied moments, captures that are down, and slower dated words.

Nothing found on: an uplink slowed to 1.4, 1.7 and 2.3 times real time (replayed, 150 s, nothing lost); at 1.1 and 1.2 times, no reopening loop, and what
is late at the stop is a gap (18.5 and 33.5 s). Also read without finding: sleep and wake (silence is seen before anything is
settled), a cancelled token request, words doubled after a resend, voices around a pause, outputs of a cancelled reader.

### ALREADY SEEN
- Finding 1: « a normal end is trusted », third form. Finding 8: the token that holds the day.

### UNVERIFIED
- Real ElevenLabs: pongs, time before the dated words, a partial text within 4 s, an answer to the final commit. If
  `diarized_transcript` came without words for a text that was committed, that text would be lost without a gap (computed).
- Swift 6.3: not installed here (6.4 is). Nothing suspicious was found by reading; only the CI can tell.
- Finding 3 with real AirPods: how long the capture really stays down.
- The soak and the long outages in progress: not waited for. 8 hours of sleep, a full 3 h meeting: not played.
- Duplicates by tool: not run. By hand: none found.

Tests run: `./scripts/test.sh --filter 'SettledPosition|TranscriptAssembler|TranscriptionTokens|PongHabit|RetryPace'`, 61 tests, green. The tests that
were removed or changed go with behaviours the plan states; none was loosened.

MAX SEVERITY: critical
CONFIDENCE: 0.93
VERDICT: ship: no
Ship allowed: no

### Answer (2026-12-13)

Each finding was seen red on the bench or in a unit test first: 23 of 66 swept stops failed on be41a5d.

| # | Answer |
|---|---|
| 1 | `hasLastWords` is gone. Only `isSettled` means complete. A commit waits for its own dated words (counted, in order), so the next sentence is not settled by the previous one. An empty commit and its empty answer prove nothing |
| 2 | The quiet runs up to the server's last sign of life. Ten silent networks of 45 s, started at ten moments, in `run.sh long` |
| 3 | `AudioTimeline` keeps the arrival of the last sound; the assembler writes a gap past 1 s at the end of a span, 2 s at its start. A source that gave nothing at all is a gap too |
| 4 | One wait of 4 s for everything received. Quitting still ends on a gap: accepted, written in the plan |
| 5 | The 3 s run from the stop, not from the last answer |
| 6 | Settled by the docs: an empty partial text means nothing is waiting. It now frees the position |
| 7 | A dictation waits only for a dictation whose socket is still open |
| 8 | A stream keeps its place from one socket to the next, until it is over. A stream whose socket is open makes nobody wait |
| 9 | A connection that holds less than a minute does not reset the pace: 8 s between attempts, under the 20 s kept |
| 10 | Left, as before |
| 11 | Comments and plan brought up to date |
| + | Found while answering (the « UNVERIFIED » on an answer without words): a laugh has a text and no word. On the Mac's side it would have held the position for good (a long false gap) and its text was dropped; on both sides a text without times, placed when it arrived, made the next sentence pass for a duplicate, lost without a gap. The answer now keeps its text, and only dated words decide what is a duplicate |

## Review of 2026-12-13 (second pass, 384d1de)

Reviewer: s:reviewer (Opus). The branch moved during the review: everything below was read and replayed on 25c7de7 (384d1de plus
the texts without dated words). Private copy of the bench, loopback only, real delays. I added to the fake server what the docs
say: 1 s chunks (2 s at the start), strict order of the answers, close after 15 s without a message; also commits without any
word, a slower transcription, a check for gaps that overlap, and meetings with random trouble. App not launched, ElevenLabs
not called, no code edited, the two runs in progress left alone.

### FINDINGS

1. **[major] `SouffleCore/Notetaker/SettledPosition.swift:46-49` with `Souffle/Meetings/Transcription/ScribeLiveSession.swift:212`: a
   capture that goes down in the middle of a sentence loses the last second without a gap.** The server keeps the end of the
   audio (under 1 s, up to 2 s at the start of a session) until more comes or a commit asks for it. No partial text can come for it, so
   after 4 s the quiet settles it. When the audio ends, `isSettled` is already true: the stream closes at once, without waiting
   for the answer to its final commit, which holds those words.
   - Scenario: AirPods that take 6 s or more to come back, or sound that stops 6 s or more before « Arrêter ». Network and
     server healthy. Replayed: 13 runs of 44 lose 0.5 to 1.5 s on both sides (w18; w1 and w2 at the start of a session); none of 22 with
     2 s without sound. The gap that follows starts just after the lost words.
   - Way out: quiet proves nothing for the last 2 s received, unless the final commit was sent 4 s ago.

2. **[minor, major if the live measure is bad] `SettledPosition.swift:44`: the 4 s start when the audio is received, not when it
   is transcribed.** After a cut, up to 20 s are resent at once. If they begin with a long silence and end on a sentence, its first
   text comes after `20 s / speed`.
   - Scenario: nobody speaks, the network goes away for 4 s, someone speaks, stop. Replayed: at 3 times real time, the
     whole sentence is lost (3 s), 0 gaps, « Réunion enregistrée »; from 4 times, nothing is lost.
   - To add to « Not verified » in the plan: how fast ElevenLabs transcribes 20 s sent at once. The empty partial texts
     (`keepalive_interval_ms`) would close both 1 and 2.

3. **[minor] `SouffleCore/Notetaker/TranscriptAssembler.swift` (25c7de7, `isDated`): a text without dated words is written twice
   if it is resent.** It no longer moves `committedUntilMs`, so nothing recognises it. Computed with the real type: « (rires) »
   twice after a cut within the next 20 s. No word is lost. Accepted by the lead. Read: if only the first word
   of an answer has no time, its whole passage is placed at the arrival of the answer, so a few seconds late.

4. **[minor] `SouffleCore/API/TranscriptionTokens.swift:85`: after a pause and a resume without network, the tab shows a normal recording
   for 10 s.** The new stream waits for its turn behind the old one, and only then says that it is not connected. Replayed:
   resumed at 9.6 s, « Reconnexion » at 19.6 s. Nothing more is lost.

5. **[minor] `SouffleCore/Notetaker/ConnectionRules.swift:48`: an ElevenLabs outage with a pause in it costs more tokens than before the pause.** The
   old stream tries every second, 8 times, while the new one tries too. Replayed: 30 tokens for a 15 s outage, 37 for 40 s. If
   the old stream is then asleep for its 30 s, its last words come only at the end of the meeting, which takes 10 s to close.

6. **[minor] `TranscriptAssembler.swift:89`: « sans que rien ne soit perdu pour personne » is not true.** What the others say in up
   to 2 s at the start of a span is lost without a gap. The plan accepts the 2 s; the comment should say so.

7. **[minor] `scripts/meeting-bench/FakeServers.swift:157` (`send`): the fake server can swap two answers.** `asyncAfter` allows itself
   about 10 % of delay, and two commits close together then arrive in the wrong order, which the docs rule out. The app
   then drops the first one. In my copy, several random meetings went red for this reason alone: a red soak may come from it.

### The answers

| # | Holds? | How checked |
|---|---|---|
| 1 | Yes | no loss after a stop or a pause in 250 random meetings with cuts, outages and silent networks |
| 2 | Yes for a silent network; the same idea fails for sound that stops (1 here) | replayed |
| 3 | Yes: one gap, at the stop, at a pause, and at the start | replayed, 0 to 50 s without sound |
| 4 | Yes: 4.4 to 5 s in silence | replayed |
| 5 | Yes | read; no false gap in the stops replayed |
| 6 | Yes, on the docs' word | read |
| 7 | Yes | read, and its new test |
| 8 | Yes: last words kept when the cut comes 0.05 to 1 s after the pause | replayed, 8 runs |
| 9 | Yes | read, and its new test |
| 11 | Yes | read |

### What you asked

1. **Words lost without a gap**: finding 1, and 2 on a slow server. Nothing else in 250 random meetings without capture trouble. In 250 others
   with capture trouble, 6 lose words, all six at the end of the sound before a hole.
2. **A gap over minutes where nothing was lost**: the count could stay above zero on 384d1de (a text whose answer has no word, a
   laugh for example); 25c7de7 closes it. Replayed, 7 runs with a laugh then 4 to 30 s of silence: no gap. Another way would need
   an answer that never comes, which the docs rule out.
3. **Gaps that overlap or double**: none in 500 random meetings, pauses included. Sound missing for less than 1 s (accepted before) dates what
   follows up to 1 s too early, so twice one written word fell inside the gap after it.
4. **The line of streams**: no deadlock found by reading or replaying. A healthy recording waits 10 s at most per attempt; five quick pauses in a
   row, a cut just after a pause, and outages of 6 to 40 s around a pause lose nothing more than the outage itself.
5. **A dictation kept waiting for nothing**: no. It waits only while another dictation's socket is open, 8 s at most.
6. **The pace**: right. A second cut within a minute now waits 2 to 8 s instead of 1; the 20 s kept cover it.

More than 15 s without captured sound: the server closes, the app reopens and resends the same 20 s, again and again. Replayed
over 50 s: no word doubled, one gap, 8 tokens for both sides. Over an hour without sound that would be about 150 tokens per side
(computed).

### UNVERIFIED
- Real ElevenLabs: speed on 20 s sent at once, and whether a text can come for the next sentence before the commit of the previous one (if
  so, `SettledPosition.swift:60` forgets that someone is speaking).
- Swift 6.3: not installed here. Nothing suspicious by reading.
- Real AirPods: how long the sound stays down. Finding 1 needs more than about 4 s.
- The two runs in progress: not waited for.

Tests run: `./scripts/test.sh --filter 'SettledPosition|TranscriptAssembler|TranscriptionTokens|AudioTimeline|RetryPace|PongHabit|ScribeEvent'`, 88
tests, green. `lastWords` was removed with the rule it tested; no test was loosened.

MAX SEVERITY: major
CONFIDENCE: 0.9
VERDICT: ship: yes
Ship allowed: yes

### Answer to the second pass (2026-12-13)

The fake server now holds its last second (two at the start), closes after 15 s without audio and answers in order.

| # | Answer |
|---|---|
| 1 | Fixed as proposed, seen red first (2 of 20 moments): the last 2 s received are settled only once the server has the final commit, then 4 s of quiet |
| 2 | Left, to be measured in the first live meeting; written in the plan. The lasting answer is `keepalive_interval_ms` |
| 3 | Left: written twice rather than lost |
| 4, 5 | Left: 10 s before « Reconnexion », and 30 tokens, only when a pause falls inside an outage |
| 6, 7 | Fixed |
| + | Sound down for more than 15 s: no connection is opened until sound comes back or the stream ends. 50 s without sound: 6 tokens, no « Reconnexion » |

## Review of 2026-12-14 (third pass)

Scope: `git diff 25c7de7..HEAD -- apps/macos`; app code last changed in 6d2bb4d (19f2286, arrived during the review, changes only the bench and texts). Replayed in a private copy of the bench, loopback
only, Mac kept awake. The hole table and the first fuzz ran on a72eb33; everything marked "HEAD" ran on 6d2bb4d.

The major of the second pass is fixed: sound down for 2 to 25 s, then back or stopped, 220 runs on a72eb33 and 144 on HEAD, no
silent loss (13 of 44 before). Slowest close 8.7 s.

### Findings

| # | Severity | Where | What |
|---|---|---|---|
| 1 | minor | `TranscriptionTokens.swift:80` (the line), `ScribeLiveSession.swift:139` (`isOver`) | After about five pauses in ten seconds, a short span can wait for its token until the stop: the stop takes its whole 10 s and writes a false gap of 0.7 s [18.0-18.7]. Replayed: 2 of 4 runs on a72eb33, 1 of 8 on HEAD. The cause was found by the lead (19f2286), who accepts it. **But the plan's « Every word is kept » is true only if « Arrêter » comes soon after.** The span gives up after 10 minutes, and quitting leaves it 2 s: its words are then lost, with their gap written. Replayed on HEAD, two streams per run: stop 11 min later, 3 streams of 16 lost 1 s of speech (gap [16.6-18.8]); quit 40 s later, 3 of 16; quit 200 s later, 1 of 16; stop 40 s later, 0 of 16. Correct the sentence in the plan |
| 2 | minor | `CaptureSpan.swift:38` | The Mac is kept awake until the captures stop, not until the meeting is written. Scenario: nobody touches the Mac, the call ends by itself (or the 3 h limit is reached); if it falls asleep during the up to 10 s of closing, the last words become a gap and the meeting is only closed on waking. Nothing is lost without a gap. Read, not replayed |
| 3 | minor | `ScribeLiveSession.swift:119` | `connectionLost` is sent only after the wait for sound. If the network goes more than 2 s after the sound, the tab shows a normal recording until the sound is back. The gap is written and nothing more is lost, but nobody is told that nothing is being captured. Read; the replay (network lost 1 s after the sound) shows « Reconnexion » as expected |

### The questions

| Question | Answer |
|---|---|
| Stop or pause that never settles, or overruns | Only finding 1. Nothing went over 10.1 s. Stop right after waking: 9.9 to 10 s, all words written. Quitting: at once |
| False gap made longer by the 2 s held | Yes, by about 2 s at most, as intended: quitting in silence writes a gap of 1 to 7 s. Stopping in silence: none |
| `waitForSound` blocking a stream | No: first session without sound, 10 to 50 s; one source silent while the other is cut twice; sound and network both away, in both orders. A stream that waits leaves as soon as its audio ends, and holds only the token line of its own source |
| `waitForSound` hiding a failure | Finding 3 only |
| `isFinal` true too early | No, by reading: the mark is taken when the ping leaves, after the commit was sent, and starts again with each socket. If the server never answers pings, "sent" counts as "received": the limit already written in the plan |
| A span dropped without `close()` | Cannot keep the Mac awake: every way out of recording closes the span, and macOS ends an activity whose object is released (SDK header) |
| `RecordingClock` mixed with `systemUptime` | No: the recorder uses one clock everywhere. The other uses (silence detector, call watcher, pill) never meet it. Checked on this Mac: the clock does count the time asleep |
| 3 h limit after a long sleep | Stops by itself on waking, words from before the sleep written, one gap for the night (8 runs, HEAD) |

### Replayed on HEAD

- Sleep of 5 and 600 s while speaking, before a stop, in silence, in a pause, in an outage: 80 runs, no silent loss, no gap over
  written words, no gap for a pause.
- Earlier scenarios (laughs, late speech, pauses, cut in a pause, resume in an outage): 64 runs, all words written.
- Random meetings: 180 on a72eb33, 180 on HEAD with sleeps (135 had one): no silent loss, no overlap, nothing doubled. Reds:
  tokens not reported yet when the network is still down at the end, and passages dated 0.7 to 0.9 s off after a short hole
  (one word then falls inside a gap), both known and accepted.
- 101 unit tests of the rules touched: green. No test was loosened: the values moved by the 2 s held.

### Not verified

- A real sleep: the bench moves the clock and cuts sound and network; AirPods, Wi-Fi and the captures on waking are not covered.
- That the request to stay awake holds for hours with the screen off, on battery. The lead saw `caffeinate -i`, the same kind of
  request, fail after a background wake.
- How soon macOS sleeps once the request ends (finding 2).
- ElevenLabs itself: never called.
- Finding 1 with a crash instead of a quit: by reading, the words still waiting would be lost without a gap (1 to 2 s).

MAX SEVERITY: minor
CONFIDENCE: 0.9
VERDICT: ship: yes
Ship allowed: yes

### Answer to the third pass (2026-12-14)

| # | Answer |
|---|---|
| 1 | Left; the plan's sentence is corrected |
| 2 | Fixed: the Mac stays awake until the meeting, then its notes, are written (`StayAwake`). Seen with `pmset -g assertions`: « Recording a meeting », then « Saving a meeting »; the notes part is read only |
| 3 | Left: network and sound both away, with the sound first. The gap is written |

The fix for 2 is reviewed in the fourth pass. Run on it: 697 tests, 29 scenarios, 86 moments, release bundle.

## Review of 2026-12-14 (fourth pass, 71fde85)

Scope: `git show 71fde85 -- apps/macos`. Finding 2 of the third pass is fixed, and this commit brings no new defect.

| Question | Answer |
|---|---|
| A request that outlives its work | No path found. Saving: at most 10 s of waiting for words, then the writes. Notes: `defer` ends the request on every way out, « already being written » included; the request to Claude gives up after 120 s without data, sent twice at worst, and a timeout does not lead to the second one. Notetaker switched off: notes in progress finish, then the request ends. `Notetaker` released: the task ends at once (replayed). Quitting: no notes are asked for, and macOS ends a process's requests with it |
| The Mac asleep between two requests | No. Recording to saving: « Recording » ends and « Saving » starts in the same main-thread turn, with nothing awaited between them. Saving to notes: the notes request starts before the saving one ends. A pause holds nothing, as the plan says; stopping from a pause does hold « Saving » |
| The activity token under Swift 6 | Safe. It is created on the main actor and captured by a `Task` that stays on the main actor, so it never changes isolation and does not need to be `Sendable`. Compiled here with Swift 6.4, no error or warning. Nothing in it is newer than 6.0, but 6.3 is not installed here: the CI has the last word |

Replayed in the private bench, reading the real requests of the process with `pmset -g assertions`: recording, « Recording a
meeting »; paused, none; resumed, « Recording »; just stopped and 2 s later, « Saving a meeting »; saved, none; stopped from a
pause, « Saving »; saved, none. The notes part used a copy of the closure in `Notetaker.swift:44` with a fake wait: held during
the notes, none after, none once its owner is released.

Not verified: the real notes path (it calls Claude), a compilation with 6.3, a real idle sleep on battery. `timeoutInterval`
counts time without data, not the total: a server sending a few bytes for ever would hold the request. Nothing here does that.

MAX SEVERITY: none
CONFIDENCE: 0.95
VERDICT: ship: yes
Ship allowed: yes
