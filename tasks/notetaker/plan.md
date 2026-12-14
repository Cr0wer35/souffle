---
validated: yes
branch: feature/notetaker
services: macos
track: full
---

# notetaker: Souffle records a call on a click, transcribes it, and writes the notes, all kept on the Mac

## Context
Roadmap step 4 (`docs/roadmap.md`). Mathis wants Souffle to take notes in his meetings (Meet, Zoom, Teams, Slack
Huddle): both sides of the call transcribed, then a summary, decisions and actions. Decided with him on 2026-12-11:
local first, everything stored on the Mac, storage behind small protocols (`MeetingStore`) so that a sync server and
a Windows app can be added later. Mathis chose (2026-12-11) "plans + pure core coded": Phase 1 is coded now, the rest
waits for this plan's validation. Ground state and traps: `tasks/notetaker/explore.md` (cited T1…T17).
Paths are relative to `apps/macos/`.

## Decisions
- Tap all apps except Souffle, or only the call app? → all except Souffle in v1: browser and Teams audio come from helper processes a per-app tap misses (T9); the privacy text says so ("tout le son du Mac, sauf Souffle"); per-app taps once macOS 26 is the floor (Mathis, 2026-12-12: recommendation accepted)
- Consent: indicator only, or also a ready-to-paste message? → indicator plus "Copier un message" in the offer ("Je prends des notes de cet appel avec Souffle, dites-moi si ça vous dérange.") ; recording someone without telling them can be an offence in France (art. 226-1 Code pénal) — verify with a lawyer before shipping beyond Mathis (Mathis, 2026-12-12: recommendation accepted)
- Stop automatically when the call ends? → yes, 30 s after the call app stops using the microphone, with "Réunion terminée, notes en cours"; starting stays manual (Mathis, 2026-12-12: recommendation accepted)
- Retention of transcripts and notes? → kept until deleted by default, choice of 30 / 90 / 365 days; notes gain value over time (Mathis, 2026-12-12: recommendation accepted)
- Two ElevenLabs sessions (an hour of meeting = two hours billed) or one mixed and diarized stream? → two, for a reliable "Moi"; the realtime price per hour was not checked: Mathis to confirm on his plan (Mathis, 2026-12-12: recommendation accepted)
- Model for the notes? → Opus 5.5 at effort medium, about $0.10 for a one-hour meeting (≈ 15 000 tokens in at $4/M, ≈ 2 000 out at $20/M); Haiku later if quality holds (Mathis, 2026-12-12: recommendation accepted)
- No audio stored in v1, accepted? → yes; a crash loses at most 5 s of transcript, a network cut is covered by the replay buffer and shows as a gap; storing audio means a crash-safe format and more personal data on disk (Mathis, 2026-12-12: recommendation accepted)
- Floor at macOS 14.4 though the API exists from 14.2? → 14.4 until the probe runs on a 14.2/14.3 machine (Mathis, 2026-12-12: recommendation accepted)
- fn dictation during a recording? → available; the dictated words also appear in the meeting as "Moi", which is what was said (Mathis, 2026-12-12: recommendation accepted)
- Everything ships behind `Preferences.notetakerEnabled` (UserDefaults `notetakerEnabled`), **off by default**. Off: no detection loop, no Réunions tab, no panel, no permission asked, no new log line (Mathis, 2026-12-11).
- Nothing is ever recorded without a click. Detection only offers; the offer disappears on its own (Mathis, 2026-12-11).
- System audio by **Core Audio process tap in a private aggregate device**, read through an IOProc, kept apart from `AVAudioEngine`. ScreenCaptureKit is rejected: it needs the full Screen Recording permission and only captures the microphone from macOS 15 (explore §4) (Claude, 2026-12-11).
- The Notetaker is available from **macOS 14.4** (runtime gate); the app stays 14.0. The SDK marks the tap API 14.2 (T1); the competitor ships it from 14.4 (Claude, 2026-12-11).
- **Two transcription sessions**: microphone = "Moi" (timestamps, no diarization), system audio = the others (diarized). The me/them split comes from the source, not from a model guess (Claude, 2026-12-11; cost in Open questions).
- **A crash loses seconds, not the meeting.** The meeting row is written at start with status `recording`, committed segments are appended as they arrive (batched every 5 s); at launch, meetings left `recording` become `interrupted` (architect review, 2026-12-11).
- **No audio is stored in v1.** No spool, no "Garder l'audio": segments written as they arrive cover a crash, a 10 s replay buffer covers a reconnect, gaps are recorded. Re-transcription from audio is out of scope (architect review, 2026-12-11).
- Meetings in **SQLite** (system `SQLite3` module, no dependency), one file `~/Library/Application Support/Souffle/souffle.db` (shared with the dictations from migration v2, `feature/command-palette`; lead, 2026-12-12), no per-meeting folder. Storage code in its own target `SouffleStorage` so that deletion can be tested; models and the `MeetingStore` protocol live in `SouffleCore` (Claude, 2026-12-11).
- **The on-disk format is written for other readers** (a Rust server, a Windows app): times are integer milliseconds, enums are short strings, the speaker is `source TEXT` + `speaker_index INTEGER NULL`, notes are `notes_json` + `notes_version`, every row has `updated_at`, and a content-free `deleted_meetings(id, deleted_at)` table records deletions for a future sync. Core types encode to the same shapes (architect review, 2026-12-11).
- Notes by one Claude call at the end, structured output (`output_config.format`, JSON schema), on the existing Anthropic key (Claude, 2026-12-11).
- Logs carry only enums, counts and durations: never a window title, URL, meeting code, speaker name, bundle ID list or transcript text (rule of `Sources/Souffle/System/Log.swift:3`, T14).
- `AXEnhancedUserInterface` is never set (T16). Accessibility reads are limited to the windows of apps already using the microphone.
- **Two departures from the roadmap**, roadmap updated: the system-audio permission is asked from Réglages when the user turns the Notetaker on, not in the onboarding (T5: the onboarding gates the whole app and there is no preflight, T2); the offer and the recording indicator live in their own clickable panel, not in the dictation pill (T3) (Claude, 2026-12-11).
- Pure logic in `Sources/SouffleCore/Notetaker/`, Foundation only (Claude, 2026-12-11).
- The interface follows `tasks/notetaker/design.md` (Mathis, 2026-12-12): during a recording, a tab stuck to the right edge, vertically centred, draggable along the edge (position remembered), on every Space and in full screen, never taking focus; at rest mascot writing, red dot, elapsed time; on hover « Pause » and « Arrêter »; paused, light tab with an amber border, mascot asleep, « En pause · mm:ss », « Reprendre ». It replaces the top-right `RecordingPanel` (Mathis, 2026-12-12).
- Pause stops both captures and both transcription sessions: nothing recorded, nothing sent, the elapsed time stops; the transcript gets a gap of kind pause; the 3 h maximum counts recorded time only. Each resume opens new ElevenLabs sessions, so speaker numbers start again after a pause (T7), accepted (Mathis, 2026-12-12, design.md).
- The tab uses the Lottie « mascot-writing » (loop, from `feature/mascot-notetaking`) while recording and the existing « mascot-sleepy », greyed, while paused; a missing file shows the still idle mascot (lead, 2026-12-12).
- Meeting time is wall-clock milliseconds since the start, pauses included: a pause gap has a real start and end and stamps after a pause jump forward; the tab shows recorded time only (lead, 2026-12-12).
- A capture restarted mid-span (AirPods connected, T10; microphone changed) is handled like a reconnection, never by sending silence (billed): `AudioTimeline` (core, tested) places each source's audio on the wall clock and calls a hole any audio arriving more than 1 s late; the recorder then closes that source's session, opens a new one anchored at the restart (`shifted(by:)`), reads its outputs after the old session's last words (6 s at most), and records a `connection` gap of the real length (lead, 2026-12-12).
- The Meetings tab follows design.md screens 2 and 3 and reads the real meetings of `souffle.db` under the flag (list, then each meeting loaded whole); sample meetings serve the renders only. Views live in `Sources/Souffle/Home/Meetings/` like `Home/History/`. Until Phase 6 fills them, empty notes sections are hidden and nothing without an action is shown: no « Envoyer par mail », « Régénérer », editable title, action checkboxes or voice naming. The store opens through `SouffleDatabase`, after `HistoryStore` (lead, 2026-12-12).
- Known limit: a resume less than 4 s after a pause can lose or misnumber the last words said before the pause (the old sessions are still returning them while the new ones commit) (lead, 2026-12-12).
- `TranscriptGap.kind` (`connection` | `pause`), stored in a `gaps.kind` column added by migration **v3** (v2 belongs to `feature/command-palette`); a pause writes one gap row per source. The storage change is written last, after merging `origin/feature/command-palette` (lead, 2026-12-12).
- The ElevenLabs URL building (`ElevenLabsRequest`) and the replay-buffer position arithmetic (`ReplayBuffer`) live in `SouffleCore`, tested; the URL test pins today's dictation URL, `%2B` included (lead, 2026-12-12).
- Phase 3 tests: the silent-capture rule is a pure `SilentCaptureDetector` in `SouffleCore/Notetaker/` with its tests; `PCMDownsampler` is a verbatim move with no app test target, proved by the move diff and the existing suites; a `SouffleCoreTests` test checks that `Resources/Info.plist` explains both audio permissions (Claude, 2026-12-12).
- `race` moves as is to `Sources/Souffle/System/Race.swift` for AX reads; HAL reads use `HALReader` (one bounded read at a time on its own queue), since a hung HAL call has no messaging timeout and would hold Swift Concurrency threads (Claude, 2026-12-12).
- `CallDetector.isCallCapable(_:)` is public, for the probe's "known apps"; the probe also prints microphone use of `com.apple.webkit.*` processes (bundle IDs only) to decide the Safari hypothesis (Claude, 2026-12-12).
- `SystemAudioCapture.start` throws only `.unavailableOnThisMacOS`; the mount runs on a private queue with a 2 s budget, failures (budget overrun as `.tapCreationFailed('what')`) arrive through `onFailure` and stop the capture, a mount that ends late tears itself down; `.silentWhileAudioPlays` warns without stopping (Claude, 2026-12-12).
- The audio probe opens a second `AudioCapture` from 10 to 20 s to test two captures in one process (T4); probe mode only, never in the app path (Claude, 2026-12-12).

## Hypotheses
- A process tap + private aggregate device delivers system audio on macOS 14.4+ with only `NSAudioCaptureUsageDescription` and the existing hardened-runtime signature, no extra entitlement — Phase 3 probe — to validate
- The system-audio prompt and its TCC entry carry Souffle's name when the probe runs through `open -n …/Souffle.app --args …`, not the terminal's — Phase 3 probe — to validate
- When system-audio permission is denied, the tap delivers all-zero buffers rather than an error (T2) — the probe records the share of exactly-zero buffers while a sound plays, granted and denied — to validate
- A global tap excluding Souffle captures browser calls (Chrome/Safari helper processes) and Teams (`modulehost`) (T9) — probe during a Meet in Chrome and a Teams call — to validate
- Reading HAL process objects (`kAudioHardwarePropertyProcessObjectList`, `kAudioProcessPropertyIsRunningInput`) needs no permission and triggers no prompt — probe `--print-call-signals` on a fresh TCC state — to validate
- Chrome, Safari and Arc expose the active tab's title as the window's `AXTitle` without `AXEnhancedUserInterface` — probe `--print-call-signals` (verdict only, titles never printed) — to validate
- Zoom, Teams and Slack keep the microphone stream running while the user is muted, so "microphone in use" does not flicker on mute — probe while muting — to validate
- Two `AVAudioEngine` microphone captures can run at once in one process (meeting + fn dictation, T4) — probe with a dictation during the capture — to validate
- `committed_transcript_with_timestamps` and `diarized_transcript` carry `words[]` with `start` and `end` in seconds, as the batch format does (ElevenLabs docs say "same fields as batch"); the Phase 1 fixtures are written from the docs, not from a live frame — first live session in Phase 4 — to validate
- An ElevenLabs realtime session holds 60 minutes with `commit_strategy=vad`; no limit found in the docs — 60-minute run in Phase 4 — to validate
- Diarization with `scribe_v3_live` separates 2 to 4 French speakers usably — real call in Phase 4 — to validate
- Structured output is sent as `output_config: {effort, format: {type: "json_schema", schema}}`, no beta header; every object closed and fully required, no numeric, length or array constraints (Anthropic docs, structured outputs, read by the lead on 2026-12-12; pinned by `MeetingNotesSchemaTests`); `refusal` and, with a schema, `max_tokens` are failures — first live « Régénérer » — verified against docs, live check pending
- One Opus 5.5 call writes notes for a 60-minute transcript (about 15 000 tokens) in under 60 s — Phase 6 — to validate
- Safari's microphone use is attributed to `com.apple.Safari` by the HAL, not only to a WebKit process; otherwise `CallSignalReader` maps the WebKit process to Safari before `CallDetector` — Phase 3 probe — to validate
- The aggregate device built with the default output as its subdevice hands the IOProc only the tap's buffer, even when that output also has a microphone (AirPods): the probe logs the tap format and the buffer count of the first callback; more buffers than the format implies (1 interleaved, one per channel otherwise), or the AirPods microphone in `system.wav`, means the aggregate must drop the subdevice — Phase 3 probe — to validate
- No process reports `IsRunningOutput` while nothing is audible (a paused video, an idle system process playing digital silence), so `.silentWhileAudioPlays` is never raised during a real silence with the permission granted — probe with nothing playing — to validate
- Souffle already has a HAL process object when its tap is created, so its own sound is excluded (it plays none today) — log "Souffle excluded" — to validate
- A final `commit: true` chunk is accepted by a session opened with `commit_strategy=vad`, so the last words are validated on stop and on pause (`ScribeLiveSession` waits 4 s for them) — Phase 4 live run: the last sentence before « Arrêter » is in the transcript — to validate
- A capture restart shows as audio arriving more than 1 s late on the wall clock, and no audio thread stalls more than 1 s without a restart (a stall would be taken for a hole: a spurious connection gap, later words placed late by the stall) — Phase 4 live run with AirPods connected mid-call: log "Capture <source> restarted after N ms without audio", then `select source, kind, end_ms - start_ms from gaps` shows a `connection` gap of about N ms and the words after it at the right time — to validate
- The `SQLite3` library linked by the app has FTS5 and its `secure-delete` option (the `sqlite3` 3.54 CLI has `ENABLE_FTS5`) — Phase 2 store tests — validated on macOS 27 only (system SQLite 3.54: FTS5, its `secure-delete` option, `remove_diacritics 2`), 2026-12-12; the SQLite shipped with macOS 14.4 and the minimum version for FTS5 `secure-delete` are not checked: if that system library rejects the option, migration v1 throws and `SQLiteMeetingStore.init` fails, so the Notetaker cannot open its store on that macOS — to check on a 14.x machine before Phase 8
- `x-apple.systempreferences:com.apple.preference.security?Privacy_AudioCapture` opens the system-audio list in Réglages Système (anchor not documented by Apple; otherwise the Confidentialité et sécurité pane opens) — Phase 8, « Ouvrir Réglages Système » on the « Son du Mac bloqué ? » card — live check pending

## Tried and failed
- **The tap's own format as the rate of the system sound** (until 2026-12-14). First real Meet, on the Mac's speakers: the
  tap says 48 000 Hz, the aggregate device delivers at the output's 44 100 Hz. The others' voices were read 9 % too
  fast, and 8.1 % of the time was missing, so `AudioTimeline` wrote a false 1 s hole every 12.3 s ("Capture system
  restarted after 1001 ms", a dozen times in 3 min). Now the rate is the aggregate device's, read after its creation,
  and a change of rate during the recording (AirPods whose microphone opens) remounts the capture. The bench cannot see
  this: its system sound is fake. Confirmed the same day on 10 min of a real Meet: no gap, 2 voices instead of 25.

- 2026-12-13, first attempt: a session retried for 31 s, « sent » taken for « received » (before f0d7c89). Showed (bench): a
  silent network lost everything after it without a trace, and 31 s without network stopped the meeting. Retry only if: never.
- 2026-12-13, second attempt: `TranscribedPosition`, one per connection, pings watched after a first pong, 10 minutes of
  retries (f0d7c89, 76c6ee3). Showed (review, then replayed by the stricter bench, 8 scenarios red): « what is safe » was guessed in
  three places (socket, position, assembler), so a pause or a stop during a silent network, a freeze in the first 3 s, a cut
  just after the stop lost words without a gap; a stream from before a pause stopped the healthy meeting 10 minutes later;
  the delay between attempts overflowed. Retry only if: never. Replaced by one fact, below.
- 2026-12-13, third attempt: one `SettledPosition` across connections (66e05d3), the rule below with three proofs that were
  not proofs. Showed (review, then replayed by the bench, 23 of 66 stops red): dated words taken for the last ones lost up to
  4.5 s without a gap; the 4 s of quiet ran on a dead network; a stop in silence waited twice (9 s) or took a healthy network
  for a dead one; sound that was never captured left no gap. Kept: the single position. Retry only if: never.

### The rule now (Claude's choice, for Mathis to confirm)
« Settled » is the only truth: for each stream, up to where everything said is written. It moves only on proof: a dated
commit, or audio the server confirmed receiving followed by 4 s without any text, counted up to the server's last sign of
life, never up to now. The last 2 s received wait for the final commit: ElevenLabs listens by chunks and holds the end. A
sentence waits from its first partial text to its own dated words: ElevenLabs sends one dated answer
per commit, in order. After a stop, only « everything is settled » means complete. It survives reconnections. Whatever is
not settled when a connection, a pause, a stop or the app ends is a gap, and so is sound that was never captured: more than
1 s at the end of a span, more than 2 s at its start. Interfaces: `TranscriberOutput` gains
`.settled(untilMs:)` and `.ended`; the assembler and the recorder name the span (between two pauses) an output belongs to; a
stream whose audio is over never stops the meeting.
Accepted, to confirm: a stop takes about 5 s (the last words, then 4 s of quiet); quitting Souffle leaves 2 s, so it always
ends on a gap of a few seconds, even in silence.
A better proof exists, not used yet: with `keepalive_interval_ms`, ElevenLabs sends an empty partial text when it has
processed the audio and found no speech (docs read 2026-12-13). It would replace both the pings and the 4 s. Try it once the
first live meeting has shown how the real server behaves.
The Mac does not fall asleep by itself from the start of a recording until the meeting and its notes are written (it may
during a pause). Lid closed, the time asleep is a gap: the
recording clock runs during sleep (found on 2026-12-14, the Mac slept 70 minutes during a bench and nothing said so). Asleep
past the 3 h limit, the meeting stops on waking, as on « Arrêter ». The assertion has no effect in a dark wake (IOPMLib.h);
a recording starts with someone at the Mac, so in a full wake.
Accepted, to confirm: about five pauses within ten seconds. Souffle's server holds one meeting token at a time, so the short spans queue;
after 10 s the current one goes first, and an older span ends only at the stop. If « Arrêter » comes within about 10 minutes every word
is kept, at worst a gap of under 1 s over silence and a stop in 10 s instead of 5 (bench `pause-quiet`). Stopped later, or
Souffle quit, that span can lose its 1 to 2 s of words, with their gap (3 streams of 16, third review, 2026-12-14); a crash
would lose them without one.
A capture that gives no sound opens no connection: ElevenLabs closes after 15 s without audio. Accepted, to confirm: if the
network also goes, more than 2 s after the sound, the tab shows a normal recording until the sound is back; the gap is written.
Not verified, to look at in the first live meeting: that the 20 s resent after a cut are transcribed at 4 times real time or
more (slower, a sentence said after a long silence just before the cut could be lost without a gap); that ElevenLabs answers pings (if two sessions in a row get no answer,
Souffle stops counting on them and works as before), and that a partial text always comes within 4 s of what is said.

## Phases

### Bench, 2026-12-13: what it found before any live call

`apps/macos/scripts/meeting-bench/` plays meetings where every half second is a numbered word, so a lost, doubled or
misplaced word is seen. Two people under one voice, a gap over written words, a false gap and the tokens used are seen too.
28 short scenarios, 86 stops and silent captures at moments that follow each other closely (`run.sh moments`) and 13 long ones (`run.sh long`,
about 12 minutes). Found and fixed:

| What happened | Before | Now |
|---|---|---|
| The network goes silent (Wi-Fi changed, Mac woken up) | Everything after it lost, and nothing said so | Seen within 12 s by a ping, a new session opened, what is missing recorded as a gap |
| No network for more than 31 s | The meeting stopped | It goes on for 10 minutes without network; the gap is recorded (10 minutes: Claude's choice) |
| Pause or stop while the network is away | The last words lost without a trace | Sent when it is back; otherwise a gap until the end |
| Two headphone changes or pauses within 4 s, on a trial | The meeting could stop on a false daily limit | Served in order |
| The network goes silent, then a pause or a stop | 8.5 s lost without a trace | Resent if the network is back in time, otherwise a gap |
| The network goes silent in the first 3 s | The whole meeting lost without a trace | Seen within 9 s, nothing lost |
| The connection falls just after a stop or a pause | 1.5 s lost without a trace | Resent |
| The connection falls while the last sentences are being dated | Up to 4.5 s lost without a trace | Resent, or a gap |
| « Arrêter » when nobody has spoken for a moment | 5 to 10 s, sometimes a false gap | About 5 s, no gap |
| Headphones taken off, then « Arrêter » | The seconds without sound not said | A gap |
| ElevenLabs down for 9 minutes while Souffle answers | 300 tokens used, the meeting stopped on « Limite du jour » | At most about 30 tokens per side, the meeting goes on |

The audio kept for a retry goes from 10 to 20 s. A crash loses at most the last 8 s or so. Still to be seen live: the real
captures, the system-audio permission, real AirPods, and that ElevenLabs answers pings (if it does not, the session is
reopened once or twice at the start, then a silent network is not detected; played by `no-pong`).

### Phase 1: the meeting logic exists and is tested, without any capture
Services: macos
Sensitive: no (new files only; nothing wired into the app)
Structure: `Sources/SouffleCore/Notetaker/`, Foundation only (no AppKit, Core Audio, AVFoundation, SQLite3), no clock or I/O inside: times come in as integers (milliseconds of meeting audio) or as monotonic seconds, like `FnStateMachine`. One responsibility per file:
`CallPlatform`, `CallDetector` (signals → verdict; used by the Phase 3 probe and Phase 7), `ScribeEvent` (ElevenLabs JSON → events),
`TranscriptSegment` (source, segment, turn, gap), `TranscriptAssembler` (transcriber output → segments, gaps, turns),
`MeetingRecord` (record, status, summary), `MeetingNotes`, `MeetingNotesPrompt`, `MeetingNotesParser`, `MeetingClock` (« 12:04 »),
`MeetingMarkdown` (copy as text), `MeetingStore` (protocol, in-memory actor, shared search rules), `RetentionPolicy`, `RecorderMachine`.
Dependencies one way: Assembler → Segment + ScribeEvent; Notes prompt/parser/Markdown → Record + Segment; Store → Record; nothing in the core depends on `CallDetector`.
Tests in `Tests/SouffleCoreTests/Notetaker/`.
Interfaces:
- `CallPlatform: String` `zoom, meet, teams, slackHuddle`; `displayName` ("Zoom", "Google Meet", "Microsoft Teams", "Huddle Slack").
- `CallSignal(bundleID: String, usesMicrophone: Bool, windowTitles: [String], url: String?)`; `CallDetection(platform, appBundleID, via: .app | .browserTab)`; `CallDetector.detect(_ signals: [CallSignal]) -> CallDetection?`. Native apps (Zoom `us.zoom.xos`, Teams `com.microsoft.teams2` and `com.microsoft.teams`, Slack `com.tinyspeck.slackmacgap`) count when they use the microphone; helper processes (`….helper`, `….modulehost`) map to their app; browsers (Chrome, Safari, Arc, Edge, Brave, Firefox) count when they use the microphone **and** a title or URL matches a platform (`meet.google.com/abc-defg-hij`, title "Meet - abc-defg-hij", `teams.microsoft.com`, `teams.live.com`, `teams.cloud.microsoft`, `app.slack.com/huddle`, `zoom.us/wc`, `app.zoom.us/wc`). A native app wins over a browser tab. Unknown site with the microphone on: nil.
- `ScribeEventDecoder.decode(_ data: Data) -> ScribeEvent` with `ScribeEvent`: `sessionStarted`, `partial(text)`, `committed(text, segmentIndex: Int?)`, `committedWithTimestamps(text, words: [ScribeWord])`, `diarized(segmentIndex: Int, words: [ScribeWord])`, `failure(ScribeFailure)`, `ignored`; `ScribeWord(text, speakerID: String?, startSeconds: Double?, endSeconds: Double?)` (spacing entries dropped); `ScribeFailure`: `keyRejected`, `quotaReached`, `server(type: String, message: String)`, with the same message types as `ElevenLabsTranscriber.failure(for:)` (`Sources/Souffle/Dictation/Transcription/ElevenLabsTranscriber.swift:129-141`). In Phase 4, `TranscriptionError` gets one `init(_ failure: ScribeFailure)` and `failure(for:)` is deleted: one mapping, not two.
- `TranscriptSource: String` `microphone, system`. `TranscriptSegment(source, speakerIndex: Int?, startMs: Int, endMs: Int, text)` — `speakerIndex` nil for the microphone and for an unresolved speaker. `SpeakerTurn(source, speakerIndex, startMs, endMs, text)` with `label` ("Moi", "Voix 2", "Voix ?": the other voices are numbered from 2, design.md, Phase 5).
- `TranscriptGap(source, startMs, endMs)`: audio of one source left without transcript.
- `TranscriberOutput`: `.event(ScribeEvent, sessionOffsetMs: Int, receivedAtMs: Int)`, `.connectionLost`, `.sessionRestarted(offsetMs: Int)`, `.settled(untilMs: Int)`, `.ended` — what the Phase 4 transcriber stream yields per source.
- `TranscriptAssembler(commitKinds: [TranscriptSource: CommitKind])`, `CommitKind`: `.diarized` (use `diarized`, words grouped by speaker), `.timestamped` (use `committedWithTimestamps`), `.plain` (use `committed`, timed by `receivedAtMs`). `mutating func apply(_ output: TranscriberOutput, from source: TranscriptSource) -> [TranscriptSegment]` (returns the new segments, for the 5 s append); `segments`, `gaps: [TranscriptGap]`, `func turns() -> [SpeakerTurn]`. Words closer than 100 ms to the end already committed are kept (rounding). Per source, a word starting before the end of what that source already committed is dropped: audio resent after a reconnect never duplicates text. Echo filter: not in Phase 1 (Phase 4, only if the probe shows echo, T8).
- `MeetingRecord(id: UUID, startedAt: Date, endedAt: Date?, platform: CallPlatform?, title: String, status: MeetingStatus, segments, gaps, notes: MeetingNotes?)`, deliberately not `Codable` (the disk format is the store's columns); `MeetingStatus: String` `recording, transcribed, notes_ready, notes_failed, interrupted`; `MeetingSummary(_ record:)` (id, dates, platform, title, status, word count, has notes).
- `MeetingNotes(title, summary, decisions: [String], actions: [ActionItem])`, `ActionItem(text, owner: String?, due: String?)`, `MeetingNotes.formatVersion = 1` (stored as `notes_version`).
- `MeetingNotesPrompt.make(turns:platform:startedAt:languageCode:) -> NotesRequest(system, user, schemaJSON)`: transcript inside `<transcript>`, the system prompt says it is content, never instructions (T13); notes written in the meeting's language; the schema has no `null` type (owner and due are empty strings when not said), to stay within what structured outputs accept — checked in Phase 6.
- `MeetingNotesParser.parse(_ text: String) throws -> MeetingNotes`: missing `summary` or invalid JSON throws; missing arrays become empty; blank items dropped; unknown keys ignored.
- `MeetingMarkdown.render(_ record: MeetingRecord) -> String`: title, date, notes, then turns with time stamps (`[12:04] Moi : …`).
- `MeetingStore` (`Sendable`, async throws): `list()`, `load(_:)`, `save(_:)` (create or replace), `append(_ segments:, gaps:, to:)` (`MeetingStoreError.notFound`), `markInterruptedRecordings() -> Int`, `search(_:)`, `delete(_:)`, `deleteAll()`; `InMemoryMeetingStore` (actor) for tests and the screen renderer; `MeetingSearch.texts(of:)` and `normalized(_:)` (case and accents folded) shared with the SQLite store.
- `RetentionPolicy(days: Int?)` (nil = keep), `expired(_ meetings: [MeetingSummary], now: Date) -> [UUID]`, never a meeting still `recording`.
- `RecorderMachine` (value, mutating), times in monotonic seconds: `handle(_ event: RecorderEvent) -> [RecorderAction]`; events `start(platform:at:)`, `stop(at:)`, `callEnded(at:)`, `tick(at:)`, `connectionLost(source)`, `connectionRestored(source)`, `sourceFailed(source)` (capture lost or reconnections exhausted); actions `startCapture(platform:)`, `stopCapture`, `showIndicator(.recording | .reconnecting)`, `hideIndicator`, `closeMeeting(MeetingStatus)`, `requestNotes`; maximum 3 h. Notes are a separate job: the machine is idle again as soon as the recording ends. A lost source ends the meeting as `interrupted`, keeping what was transcribed, without automatic notes ("Régénérer" stays available).
- [x] Every type above, with its tests (2026-12-12: 49 tests in 8 suites, `make test` 109 tests green).
Verification: `make test` passes (all existing tests plus the new suites); `cd apps/macos && ./scripts/test.sh --filter 'CallDetector|ScribeEvent|TranscriptAssembler|MeetingNotes|MeetingStore|MeetingMarkdown|Retention|RecorderMachine'` runs the new suites, all green; `grep -rE 'import (AppKit|SwiftUI|CoreAudio|AVFoundation|SQLite3)' apps/macos/Sources/SouffleCore` prints nothing.
Out of scope: anything that captures, connects, stores on disk, or touches `Sources/Souffle/`.

### Phase 2: meetings are stored, searched and deleted for real
Services: macos
Sensitive: yes (personal data on disk, `Package.swift`)
Structure: new target `SouffleStorage` (`Sources/SouffleStorage/`, Foundation + `SQLite3`, depends on `SouffleCore`, no AppKit): `SQLiteMeetingStore.swift` (actor implementing `MeetingStore`), `Schema.swift` (tables, migrations by `PRAGMA user_version`). Test target `SouffleStorageTests`. The app target depends on `SouffleStorage`; `SouffleCore` never does. `Package.swift` also changes on `feature/v1.1-alive` (Lottie, T17): rebase on whichever merges first.
Interfaces: `SQLiteMeetingStore(fileURL: URL)` conforming to `MeetingStore`. Schema v1:
`meetings(id TEXT PK, started_at_ms INTEGER, ended_at_ms INTEGER NULL, platform TEXT NULL, title TEXT, status TEXT, notes_json TEXT NULL, notes_version INTEGER NULL, updated_at_ms INTEGER)`;
`segments(meeting_id TEXT, source TEXT, speaker_index INTEGER NULL, start_ms INTEGER, end_ms INTEGER, text TEXT, updated_at_ms INTEGER)`;
`gaps(meeting_id TEXT, source TEXT, start_ms INTEGER, end_ms INTEGER)`;
`deleted_meetings(id TEXT PK, deleted_at_ms INTEGER)` (no content);
`segments_fts` and `notes_fts` (FTS5, `unicode61 remove_diacritics 2`, `secure-delete` on).
`PRAGMA secure_delete = ON`, WAL; `delete` removes the rows and FTS entries, inserts into `deleted_meetings`, then `wal_checkpoint(TRUNCATE)` (T15).
- [x] Schema v1 and migration runner.
- [x] Save, append, mark interrupted, load, list (newest first), search.
- [x] Delete one, delete all.
Verification: `cd apps/macos && ./scripts/test.sh --filter SQLiteMeetingStore` on a temporary file: save 3 meetings, search a word with and without accent, append segments then close without `stop` and reopen (`markInterruptedRecordings` returns 1, segments present), delete one, reopen: no row, no FTS hit, one `deleted_meetings` row, and the raw bytes of `meetings.sqlite` and `-wal` no longer contain a marker word of the deleted meeting.

### Phase 3: Mathis proves on his Mac that both sides of a call can be captured
Services: macos
Sensitive: yes (`Resources/Info.plist` permission texts, system audio)
Structure: `Sources/Souffle/Meetings/Capture/`: `PCMDownsampler.swift` (converter and RMS extracted from `Sources/Souffle/Dictation/Audio/AudioCapture.swift:95-128`, which then uses it), `SystemAudioCapture.swift` (global tap excluding Souffle, private aggregate on the default output device, IOProc → `PCMDownsampler` → 16 kHz mono chunks; rebuild on default-output change, T10; HAL calls off the main thread with a 2 s budget, T11), `AudioProcessList.swift` (HAL process objects → microphone use per bundle ID), `CallSignalReader.swift` (AX window titles of apps using the microphone, off the main thread, 300 ms budget, the `race` helper of `Sources/Souffle/Dictation/Context/FocusedTextContext.swift:51-67` made shared), `CaptureProbe.swift` (dev modes).
Interfaces: `SystemAudioCapture.start(onChunk: @Sendable (AudioCapture.Chunk) -> Void, onFailure: @Sendable (SystemAudioFailure) -> Void) throws`, `stop()`; `SystemAudioFailure = .unavailableOnThisMacOS | .tapCreationFailed(OSStatus) | .deviceLost | .silentWhileAudioPlays`; `CallSignalReader.signals() async -> [CallSignal]`, one signal per parent app (`CallDetector.parentBundleID`): microphone use OR'd across the app and its helper processes, titles and URL read from the parent's windows (the microphone shows on the helper, the titles on the parent); dev modes `--probe-meeting-audio <seconds> <dir>` (writes `mic.wav`, `system.wav`, `probe.json`: levels, zero-buffer share, OSStatus codes, macOS version) and `--print-call-signals <seconds> <file>` (writes per poll the `CallDetector` verdict and microphone use per known app, never a title or URL).
- [x] Extract `PCMDownsampler`; `AudioCapture` behaviour unchanged.
- [x] `Resources/Info.plist`: add `NSAudioCaptureUsageDescription` ("Souffle enregistre le son de l'appel seulement après un clic sur « Prendre des notes ».") and rewrite `NSMicrophoneUsageDescription` ("Souffle écoute pendant que vous maintenez fn, et pendant une réunion que vous avez choisi d'enregistrer.") (T6).
- [x] `SystemAudioCapture`, `AudioProcessList`, `CallSignalReader`, probe modes (2026-12-12: also `HALProperty.swift`, HAL reads and `HALReader`, one bounded read at a time on its own queue; `race` moved to `System/Race.swift`; `start` throws only `.unavailableOnThisMacOS`, the mount runs on a private queue and its failures, budget overrun included as `.tapCreationFailed('what')`, arrive by `onFailure` and stop the capture).
- [x] Silent-capture detector: system chunks exactly zero for 5 s while a process reports `IsRunningOutput` → `.silentWhileAudioPlays` (T2) (2026-12-12: pure rule `SouffleCore/Notetaker/SilentCaptureDetector.swift` with its tests, other processes polled every second; reported once, does not stop the capture; 2026-12-13: one chunk of real sound settles the permission, nothing is reported after it, since a quiet call also plays zeros).
Verification: Claude runs `make test` and `make build` only. **Mathis**, after `cd apps/macos && ./scripts/bundle.sh`: `tccutil reset AudioCapture com.cr0wer35.souffle` (service name to confirm), then `open -W -n dist/Souffle.app --args --probe-meeting-audio 30 /tmp/probe` (30 s or more: a second microphone capture runs from 10 to 20 s) during a YouTube video and his own voice: one prompt naming Souffle; `/tmp/probe/system.wav` holds the video, `mic.wav` his voice; in `probe.json`, `system.zeroChunkShare` under 0.05 granted, close to 1 after denying with `silentWhileAudioPlays` in `system.failures`, and `secondMicrophone.firstCaptureChunksDuringOverlap` above 0 (two captures in one process, T4). Then `log show --last 5m --predicate 'subsystem == "com.cr0wer35.souffle" AND category == "audio"'`: "Souffle excluded: true", the tap format, and "first input has N buffers" with N = 1 when the format says `interleaved true`, N = the channel count when `interleaved false`. Same run during a Meet in Chrome, a Teams call, AirPods connected mid-run (log: "default output changed, remounting", buffer count with AirPods as output), speakers without headphones (echo: the other side heard in `mic.wav`), and 30 s with nothing playing (`system.failures` empty). `open -W -n dist/Souffle.app --args --print-call-signals 60 /tmp/signals.txt` during a Meet in Chrome, Safari and Arc, a Zoom, a Teams call, a Huddle, muted and unmuted, switching tabs; one line per 2 s poll: `t=<s>s verdict=<platform>/<via> app=<id> | <bundle id> mic=on|off titles=<n> url=yes|no | …` for known call apps, browsers and `com.apple.webkit.*` processes, never a title or URL. Results move into Hypotheses before Phase 4.
Out of scope: transcription; any UI.

### Phase 4: Mathis records a meeting from the menu bar and its transcript is saved as it goes
Services: macos
Sensitive: yes (Transcription, audio sent online)
Structure: `Sources/Souffle/Meetings/Transcription/`: `MeetingTranscriber.swift` (protocol), `ScribeLiveSession.swift` (ElevenLabs, `commit_strategy=vad`; microphone `include_timestamps=true`; system `diarize=true`; language and key terms as in dictation; up to 5 reconnects with backoff; keeps the last 10 s of audio to resend; yields `TranscriberOutput`), `Sources/SouffleCore/Notetaker/ElevenLabsRequest.swift` (URL building shared with `ElevenLabsTranscriber`, which keeps its behaviour), `Sources/SouffleCore/Notetaker/ReplayBuffer.swift` (last 10 s of audio and its position), both tested; `TranscriberOutput.shifted(by:)` and `TranscriptAssembler.markPause(fromMs:toMs:)` in the core; `Sources/Souffle/Meetings/MeetingRecorder.swift` (`@MainActor`, drives `RecorderMachine`: two captures, two sessions, one `TranscriptAssembler`, appends to `MeetingStore` every 5 s); `Sources/Souffle/Meetings/UI/`: `RecordingPanel.swift` (clickable non-activating panel on the right edge of the screen, vertical drag only, position stored as a fraction of the visible height, hover through a tracking area active even when Souffle is not), `RecordingTabModel.swift` (`@Observable`: phase, hovered, elapsed seconds, actions), `RecordingTabView.swift` (SwiftUI tab, design.md screen 1 states 2 to 4). `SouffleAnimation` gains `mascotWriting`; the paused tab uses `mascotSleepy`; a missing file shows the still idle mascot. `ScreenRenderer` writes `recording-tab-rest.png`, `recording-tab-hover.png`, `recording-tab-paused.png`.
Interfaces: `protocol MeetingTranscriber: Sendable { func outputs(audio: AsyncStream<Data>, source: TranscriptSource) -> AsyncThrowingStream<TranscriberOutput, Error> }`; `MeetingRecorder.start(platform: CallPlatform?)`, `stop()`, `state` (observable); `TranscriptionError.init(_: ScribeFailure)` replaces `ElevenLabsTranscriber.failure(for:)`; menu bar item "Enregistrer une réunion" / "Arrêter l'enregistrement" when the flag is on; status icon with a red dot while recording; `Log.meetings`; `markInterruptedRecordings()` at launch (as built after the second review: at every launch, flag on or off, by `StoredMeetings`, so that « Supprimer toutes les réunions », which spares meetings still `recording`, can erase one cut by a crash). The meeting is created on disk before any capture starts (`RecordingStart`): a failed creation captures nothing, sends nothing and shows « La réunion n’a pas pu être enregistrée ». `RecorderMachine`: events `pause(at:)`, `resume(at:)`; state `paused`; actions `pauseCapture`, `resumeCapture`, `markPause(from:to:)` (monotonic seconds, turned into a pause gap by the recorder); `RecorderIndicator.paused`; `recordedSeconds(at:)`; `stop` and `callEnded` while paused finish the meeting, `tick` while paused never does.
- [x] `RecorderMachine` pause, table-tested: pause, resume, stop or call end while paused, 3 h of recorded time.
- [x] Recording tab (`RecordingPanel`, `RecordingTabModel`, `RecordingTabView`) and its three renders (rest, hover, paused).
- [x] `ElevenLabsRequest` shared, `ScribeLiveSession` with reconnects, replay buffer, gaps.
- [x] `MeetingRecorder`: meeting saved at start as `recording`, segments appended every 5 s, closed as `transcribed` or `interrupted`; maximum 3 h.
- [x] Tab and menu bar wired to `MeetingRecorder`, independent of the dictation pill (T3); fn dictation keeps working (T4).
- [x] `gaps.kind` stored by migration v3 (test: a v2 file's gaps read back as `connection`), after merging `origin/feature/command-palette`; one opener for `souffle.db`.
- [x] Capture restart handled as a reconnection: `AudioTimeline` (tested), a new session per source after a hole, a `connection` gap of the real length.
- [x] Echo filter (T8): the first real Meet on speakers (2026-12-14) showed it, about three quarters of the others' words
  were also in the microphone's text. `EchoFilter` (core, tested) works on reading (`MeetingRecord.turns`: the tab, the
  copy, the notes), not in `TranscriptAssembler`: what is stored stays whole, so a wrong cut is never a loss. On that
  meeting: 421 words under « Moi » become 100. On the next (10 min): 1 352 become 876, the 476 removed being 76 % of the others' 628. Since the
  review of 2026-12-14 it also compares the time of each word (an echo comes with the words, an answer after them), and judges
  the minutes around each passage: 880 and 120 words left on the same meetings, and answers that take up their words stay. Left as they are: one or two words in common (« oui »), the word count of
  the list and the search, which read the stored text.
States: recording: mascot writing, red dot, timer, « Pause » and « Arrêter » on hover; paused: amber border, mascot asleep, « En pause · mm:ss », « Reprendre », timer stopped; connection lost: "Transcription interrompue, reprise…", timer keeps running; failed for good: "Enregistrement arrêté : <raison>", meeting kept as interrupted; success: "Réunion enregistrée" for 3 s.
Verification: `make test`; `make build`. **Mathis**, flag on (`defaults write com.cr0wer35.souffle notetakerEnabled -bool true`): records a 10-minute call from the menu bar; during it, `sqlite3 ~/Library/Application\ Support/Souffle/souffle.db "select status, count(*) from meetings group by status; select source, count(*) from segments group by source;"` shows one `recording` meeting and growing segment counts for both sources; after "Arrêter", status `transcribed`; force-quit during a second recording and relaunch: status `interrupted`, segments kept; `log show --last 15m --predicate 'subsystem == "com.cr0wer35.souffle" AND category == "meetings"'` shows states and counts, no text. A 1-minute pause during the 10-minute call: segment counts frozen during it, the timer stops then resumes, and afterwards `select source, kind, end_ms - start_ms from gaps` shows the pause; the tab hovers (buttons appear), the first click lands on « Pause » without Souffle taking focus, the tab shows over a full-screen app, and its position along the edge survives a relaunch. Then one 60-minute run.
Out of scope: notes, detection, the Réunions tab.

### Phase 5: Mathis reads, searches, copies and deletes his meetings in a "Réunions" tab
Services: macos
Sensitive: no
Structure: `Sources/Souffle/Home/Panes/MeetingsPane.swift` (list + search), `Home/Panes/MeetingDetailView.swift` (notes, then turns; "Copier", "Supprimer"); `Sources/Souffle/Meetings/MeetingsModel.swift` (`@Observable`, reads the store). `HomeModel` gets an instance property `visibleTabs` replacing the static `Tab.primary` (`Sources/Souffle/Home/HomeModel.swift:13-14`), with `meetings` only when the flag is on. `ScreenRenderer.render(to:notetakerEnabled:)`; list and detail content rendered outside any `ScrollView` (the `ImageRenderer` trap, `apps/macos/AGENTS.md`).
Interfaces: `MeetingsModel(store: any MeetingStore)`, `MeetingsModel.preview(_ records: [MeetingRecord])` (filled synchronously for the renderer); `HomeModel.meetings: MeetingsModel?` (nil when the flag is off).
- [x] List (date, platform, title, duration), search, detail, copy as Markdown, delete with confirmation.
States: loading: placeholder rows; empty: "Aucune réunion. Quand un appel commence, Souffle vous propose de prendre des notes."; error: "Réunions illisibles", nothing deleted; success: newest first.
Verification: `make test`; `cd apps/macos && swift build --build-system native && .build/debug/Souffle --render-screens /tmp/souffle-screens` gives `home-meetings.png`, `home-meeting-detail.png` (flag on in the renderer) and the other panes unchanged against a render from `feature/monorepo`; reviewed.

### Phase 6: at the end of a meeting Mathis gets a compte rendu: en bref, decisions, who does what, open points
Services: macos
Sensitive: yes (Formatting: shared Anthropic client; migration v4; notes format v2)
Structure: the shared `Sources/Souffle/System/AnthropicClient.swift` and its SouffleCore types (`AnthropicError`, `AnthropicResponse`, `AnthropicThinking`, `FormattingError`), taken as is from `feature/live-correction-modes` at 22d9795 (the client first written here, `AnthropicMessagesClient`, is gone); `ClaudeFormatter` is that branch's; `AnthropicRequest.body` gains `effort` and `outputSchema` with defaults, so the formatter bodies stay byte for byte (pinned by `AnthropicRequestTests`); `Sources/Souffle/Meetings/Notes/MeetingNotesWriter.swift` (prompt from `MeetingNotesPrompt`, structured output, `MeetingNotesParser`, saves). Core: `MeetingNotes` format 2 (`decisions` and `openQuestions` as `{text, atMs}`, actions with `atMs` and `done`; format 1 still read), `MeetingClock.milliseconds(fromLabel:)`, `SpeakerTurn.label(names:)`; storage: migration v4 `speaker_names(meeting_id, source, speaker_index, name, updated_at_ms)`, store methods `saveNotes`, `markNotesFailed`, `rename`, `nameSpeaker` that rewrite only their rows and `notes_fts`. UI in `Home/Meetings/`: times on decisions, actions and open points (a click highlights the passage with a fill, and opens the transcript panel when narrow), action checkboxes saved, « Régénérer », « Envoyer par mail », title renamed in place, a voice named with a click on its label.
Interfaces: `AnthropicClient.send(system:userMessage:model:maxTokens:timeout:effort:outputSchemaJSON:log:) async throws(AnthropicError) -> String?` (nil on refusal, and on a reply cut by `max_tokens` when a schema is given); `MeetingNotesWriter.write(for: UUID) async`; « Régénérer » in the detail view; `MeetingRecorder` asks for notes after the final save of a meeting stopped normally.
- [x] Extract the client; formatter request bodies identical before and after (a test compares them).
- [x] Notes format 2 and its parser (times from « mm:ss », open points, done), format 1 still read (test); open points in the search texts, the index and the Markdown.
- [x] Migration v4 `speaker_names` (test: a v3 file reads back with no names), names in load, Markdown and prompt; deleted with the meeting (deletion test).
- [x] Store updates `saveNotes`, `markNotesFailed`, `rename`, `nameSpeaker` (tests), in both stores.
- Structure added by the lead (2026-12-12): `Sources/SouffleCore/Notetaker/NotesUpdate.swift` holds the pure decision (result, current status and title → notes and title, or failure reason and status); `MeetingNotesWriter` only applies it. `meetings.notes_failure` (short label, no meeting content) is part of migration v4.
- [x] Notes writer: Opus 5.5, effort medium, `max_tokens` 16 000, timeout 120 s (T12); refusal or failure → `notesFailed` with its reason, transcript kept; done flags kept for actions whose text is unchanged; started after the final save of a normally stopped meeting.
- [x] Detail view: notes with times, checkboxes, open points, « Régénérer », mail, rename, voice naming; renders.
States: loading: « Notes en cours… » in the detail view; error: « Notes indisponibles : <raison> » + « Régénérer »; success: the compte rendu (empty sections hidden).
Verification: `make test`; **Mathis**: the Phase 4 meeting gets notes after « Régénérer »; time to notes read from the `meetings` log (`notes=<ms>`); a decision's time stamp highlights its passage.

### Phase 7: when a call starts, Souffle offers to take notes
Services: macos
Sensitive: yes (Accessibility reads)
Structure: `Sources/SouffleCore/Notetaker/CallOfferPolicy.swift` (pure, written now that the probe has shown how microphone use behaves on mute and tab switch); `Sources/Souffle/Meetings/Detection/CallWatcher.swift` (every 2 s while the flag is on: when idle, `CallSignalReader.signals()` → `CallDetector` → policy; **while recording, microphone use only, no AX read**, so that switching Chrome tabs never ends a meeting); `Sources/Souffle/Meetings/UI/CallOfferPanel.swift` (clickable non-activating panel above the pill position: "Appel Google Meet détecté", "Prendre des notes", "Pas maintenant", consent line).
Interfaces: `CallOfferPolicy.update(detection: CallDetection?, detectedAppUsesMicrophone: Bool, at seconds: Double) -> CallOfferAction?`, `CallOfferAction = .offer(CallDetection) | .withdraw | .callEnded`: offer after 3 s seen, never again for that call after "Pas cette fois" or once ignored, withdraw after 10 s (design.md), `callEnded` after 30 s with the detected app off the microphone; "that call" lasts until its app has left the microphone for 30 s, so a short mute or a tab switch never brings the offer back; `CallWatcher.start(onAction:)`, `stop()`; `.callEnded` while recording → `RecorderEvent.callEnded`.
- [x] `CallOfferPolicy` with tests (monotonic seconds, no sleeps).
- [x] `CallWatcher`, stopped when the flag goes off or Accessibility is revoked.
- [x] `CallOfferPanel`, consent line "Prévenez les participants que vous prenez des notes." and "Copier un message". As built (design.md, screen 1, state 1): `CallOfferCard` shown by `RecordingPanel` at the tab's spot on the right edge, « Prendre des notes ? », « Appel Google Meet », « Enregistrer », « Pas cette fois », and the link « Copier un message pour prévenir » (Mathis's consent decision), which copies: « Je prends des notes de cet appel avec Souffle : le son est transcrit et résumé par des services en ligne, sans enregistrement audio gardé. Dites-moi si vous préférez que je m’en abstienne. » Texte à faire relire par un juriste avant diffusion.
- [x] Screen 5 (design.md): once the notes of a recorded meeting are written, the card « Compte rendu prêt » with the duration, the action count and « Ouvrir » (opens the meeting in the Meetings tab), at the tab's spot; withdrawn after 10 s; not shown during a new recording, after a failure, or for a « Régénérer » from the window.
Verification: `make test`; **Mathis**: a Meet in Chrome, a Zoom, a Teams call and a Huddle each bring the offer within 5 s; "Pas maintenant" does not come back for that call; a YouTube video or a voice memo brings nothing; switching tabs during a recorded Meet does not stop it; hanging up stops it within 35 s; the `meetings` log shows `offer platform=meet` and nothing else.

### Phase 8: privacy, retention and permission are clear, and Mathis turns the Notetaker on himself
Services: macos
Sensitive: yes (personal data, permission flow, wording)
Structure: `Sources/Souffle/Home/Panes/SettingsPane.swift` gains "Réunions (expérimental)": the flag, the system-audio card (reused `PermissionCard`, opens Réglages Système › Confidentialité › Enregistrement audio du système), retention picker; `PrivacyPane.swift` gains a meetings block and "Supprimer toutes les réunions"; retention purge at launch and every 24 h; `docs/architecture.md` (privacy section, module table) and `System/Permissions.swift:4` comment updated.
Interfaces: `Preferences.notetakerEnabled: Bool`, `Preferences.meetingRetention: RetentionPolicy`; "Supprimer toutes les réunions" → `MeetingStore.deleteAll()`.
- [x] Settings section; turning the flag on starts nothing until the first recording, where the system prompt appears (T2, T5); turning it off stops the watcher and keeps stored meetings. Note from Phase 6: `AppDelegate.meetings` (the Meetings tab and the notes writer) is a `lazy var` that reads the flag once per launch; turning the flag on or off from Settings has to rebuild it (and the tab), not rely on a relaunch. As built: `Meetings/Notetaker.swift` owns everything the flag turns on (meetings model, recorder, right-edge panel, call watcher, menu item) and `shutDown()` stops it; the toggle is disabled during a recording; the system-audio state is deduced from recordings (`SystemAudioAccess`, tested) since no API gives it (T2); the section lives in `Home/Panes/MeetingsSettingsSection.swift`.
- [x] Privacy wording, shown only when the flag is on. Lead's decision (2026-12-12): the « Vos réunions » block and « Supprimer toutes les réunions » also show with the flag off while meetings are stored; `Meetings/StoredMeetings.swift` opens the store without `Notetaker` (`SouffleDatabase.meetings`, `SQLiteConnection.prepared`), only to count, delete all and purge; confirmation with the count. "Ce qui part en ligne": "Réunions : pendant un enregistrement que vous avez lancé, votre micro et tout le son du Mac (sauf Souffle) partent vers ElevenLabs pour la transcription ; à la fin, la transcription part vers Anthropic pour les notes." "Ce qui reste sur ce Mac": "Vos réunions : transcription et notes, jusqu'à ce que vous les supprimiez<ou : pendant N jours>. Aucun enregistrement audio n'est gardé."
- [x] Retention purge (`RetentionPolicy.expired` → `MeetingStore.delete`): `RetentionPolicy.purge(_:now:)` returns `PurgeResult` (tested on both stores), at launch, every 24 h and when the setting changes; with the flag off it keeps running while meetings remain (`PurgeResult.purgeAgain`, tested), so turning the Notetaker off never keeps them forever; with the flag off and nothing stored, launch costs one read. Lead's decision (2026-12-12): a shorter retention that would delete meetings asks first, « Supprimer 3 réunions de plus de 30 jours ? », « Annuler » keeps the previous duration; nothing affected, nothing asked.
States: permission card: not yet asked / works (a recording with sound) / looks blocked (silent capture detected), with the button to open Réglages Système.
Verification: `make test`; `--render-screens` images of Réglages and Confidentialité, flag on and off, reviewed; **Mathis**: retention set to 1 day, an old meeting faked with `sqlite3 … "update meetings set started_at_ms = …"`, relaunch: the meeting is gone and listed in `deleted_meetings`.

## Live checks for Mathis
Everything Claude could not run, grouped so that one sitting covers one area. Build once with
`cd apps/macos && ./scripts/bundle.sh`. Each check comes from a phase's verification; the hypothesis it settles moves
to "validated" or into "Tried and failed".

**1. Capture probe (Phase 3), before anything else.** The flag can stay off.
- [ ] `tccutil reset AudioCapture com.cr0wer35.souffle` (service name to confirm), then `open -W -n dist/Souffle.app --args --probe-meeting-audio 30 /tmp/probe` during a YouTube video and your voice: one prompt naming Souffle; `system.wav` has the video, `mic.wav` your voice; `probe.json`: `system.zeroChunkShare` under 0.05, `secondMicrophone.firstCaptureChunksDuringOverlap` above 0.
- [ ] Same run after denying in Réglages Système: `zeroChunkShare` close to 1, `silentWhileAudioPlays` in `system.failures`. Grant again.
- [ ] Same run with nothing playing for 30 s: `system.failures` empty.
- [ ] `log show --last 5m --predicate 'subsystem == "com.cr0wer35.souffle" AND category == "audio"'`: "Souffle excluded: true", the tap format, "first input has N buffers" matching it.
- [ ] Same run during a Meet in Chrome and a Teams call (the other side in `system.wav`), with AirPods connected mid-run ("default output changed, remounting"; no AirPods microphone in `system.wav`), and on speakers without headphones (the other side heard in `mic.wav` means echo: it decides the Phase 4 echo filter box).
- [ ] `open -W -n dist/Souffle.app --args --print-call-signals 60 /tmp/signals.txt` during a Meet in Chrome, Safari and Arc, a Zoom, a Teams call and a Huddle, muted and unmuted, switching tabs: the verdict follows the call, microphone use does not flicker on mute, Safari shows as `com.apple.Safari`, no title or URL in the file; no prompt from this mode on a fresh TCC state.

**2. Turning the Notetaker on (Phase 8).**
- [ ] Réglages › Réunions (expérimental) › « Prendre des notes des réunions »: no prompt; the Réunions tab and the menu item « Enregistrer une réunion » appear without a relaunch; the « Son du Mac » card says macOS will ask at the first recording.

**3. Recording (Phase 4).**
- [ ] First recording from the menu bar: the macOS system-audio prompt appears now, not before.
- [ ] A 10-minute call: `sqlite3 ~/Library/Application\ Support/Souffle/souffle.db "select status, count(*) from meetings group by status; select source, count(*) from segments group by source;"` shows one `recording` meeting and growing counts for both sources; after « Arrêter », `transcribed`; the last sentence before « Arrêter » is in the transcript.
- [ ] A 1-minute pause during it: counts frozen, timer stopped then resumed, the pause in `select source, kind, end_ms - start_ms from gaps`.
- [ ] The tab: hover shows the buttons, the first click lands on « Pause » without Souffle taking focus, it shows over a full-screen app, its position survives a relaunch.
- [ ] AirPods connected mid-call: log "Capture <source> restarted after N ms without audio", one `connection` gap of about that length.
- [ ] fn dictation during the recording works, and its words show as « Moi » in the meeting.
- [ ] Force-quit during a second recording, relaunch: `interrupted`, segments kept.
- [ ] After « Arrêter », the tab says « Fin de la réunion… », then « Réunion enregistrée » once written; during the recording and until then, the meeting's trash, « Supprimer toutes les réunions » and the Notetaker switch are disabled, each saying why.
- [ ] Rename a meeting during its recording: the new title survives « Arrêter » (Claude's title replaces only the default one).
- [ ] `log show --last 15m --predicate 'subsystem == "com.cr0wer35.souffle" AND category == "meetings"'`: states and counts, never a word of the meeting.
- [ ] A real call with 2 to 4 French speakers: the voices are told apart usably.
- [ ] One 60-minute run: the session holds, no gap other than real network cuts.
- [ ] Afterwards the card says « Son du Mac autorisé »; after denying and recording again with sound playing, « Son du Mac bloqué ? », and « Ouvrir Réglages Système » opens the system-audio list (anchor to confirm; otherwise the Confidentialité et sécurité pane).

**4. Notes (Phase 6).**
- [ ] The 10-minute meeting gets notes on its own after « Arrêter », then the « Compte rendu prêt » card; « Ouvrir » opens it.
- [ ] « Régénérer » on the 60-minute meeting: notes in under 60 s (`notes=<ms>` in the `meetings` log); a decision's time highlights its passage; a renamed voice and title survive « Régénérer ».

**5. Call detection (Phase 7).**
- [ ] A Meet in Chrome, a Zoom, a Teams call and a Huddle each bring the offer within 5 s; « Pas cette fois » does not bring it back for that call; a YouTube video or a voice memo brings nothing.
- [ ] Switching tabs during a recorded Meet does not stop it; hanging up stops it within 35 s.
- [ ] The `meetings` log shows `offer platform=meet` and nothing else about the call.
- [ ] « Copier un message pour prévenir » copies the consent text (to be reviewed by a lawyer before release).

**6. Privacy, retention, turning off (Phase 8).**
- [ ] Retention 90 days, one meeting aged 40 days (`sqlite3 … "update meetings set started_at_ms = <ms 40 days ago> where id = '<id>'"`), then 30 days: « Supprimer 1 réunion de plus de 30 jours ? »; « Annuler » keeps 90 days and the meeting; confirming deletes it, listed in `deleted_meetings`.
- [ ] Retention 30 days, a meeting aged 40 days, relaunch: gone at launch, listed in `deleted_meetings`.
- [ ] Turn the Notetaker off: the tab, the call offer and the menu item disappear without a relaunch; Confidentialité still shows « Vos réunions » and « Supprimer toutes les réunions » with the count; a meeting aged past the retention, relaunch with the flag off: it is purged.
- [ ] « Supprimer toutes les réunions »: the confirmation names the count; afterwards the block disappears (flag off) and `select count(*) from meetings` is 0.
- [ ] ⌘K with the Notetaker off: no « Réunions » under « Aller à », nor when typing « réu ».
- [ ] With the « Supprimer toutes les réunions » confirmation open, start a recording from the call card or the menu bar (both must still be clickable), then confirm: exactly the counted meetings are deleted, the meeting being recorded survives, and once stopped it is saved normally.
- [ ] If a macOS 14.4 Mac is at hand: the FTS5 `secure-delete` behaviour of the store holds with that system SQLite (Phase 2 hypothesis).

## Out of scope
- Calendar integration: needs Calendar permission and a design of its own.
- Posting a consent message in the call chat automatically (the competitor does): Souffle never types into an app without the user.
- Live transcript view during the meeting: partial transcripts are ignored in v1.
- Storing audio, replaying it, re-transcribing a meeting from it.
- Per-app taps, macOS 26 `bundleIDs` taps, ScreenCaptureKit below 14.4.
- Voiceprints and speaker names (`infer_speaker_names`).
- Sync, accounts, sharing notes: roadmap step 6 (the schema keeps `updated_at_ms` and `deleted_meetings` for it).
- On-device transcription.

## Rollback
Flag off (`defaults write com.cr0wer35.souffle notetakerEnabled -bool false`): no detection, no tab, no capture. Full revert: revert the PR; Phase 1 alone adds only unused core files. Stored data stays until removed: `rm ~/Library/Application\ Support/Souffle/souffle.db*` (dictations included once v2 is in). System-audio grant: `tccutil reset AudioCapture com.cr0wer35.souffle` (service name to confirm in Phase 3). Schema v1 has no migration to undo.

## Open questions
- None: Mathis answered all of them on 2026-12-12 (see Decisions) and validated the plan.

