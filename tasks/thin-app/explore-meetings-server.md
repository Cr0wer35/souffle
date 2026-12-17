# Exploration: thin-app, meetings, accounts and server (read at 0ef5721, 2026-12-16)

Explorer report, worktree /Users/mfumel/perso/souffle/.worktrees/complet. Nothing was written or built. Chantier folders tasks/server and tasks/windows were not read. No project adaptation file (.claude/socle/explorer.md) was found. I stopped at the turn limit, so Q1 (partly), Q3, Q8, Q9 and Q10 are only partly answered; the gaps are listed in section 6.

Paths are relative to the worktree. S = apps/macos/Sources. R = server/src.

## 1. Where it lives

### Meeting, first second to the finished compte rendu

1. Start. `Notetaker.startRecording` (S/Souffle/Meetings/Notetaker.swift:108-116) opens settings if `Credentials.access` is not ready. Otherwise it calls `MeetingRecorder.start` (S/Souffle/Meetings/MeetingRecorder.swift:86-112). A call can also be offered first: `CallWatcher` (S/Souffle/Meetings/Detection/CallWatcher.swift:11-40) polls every 2 s.
 - Detection reads the audio server (micro use) and window titles through Accessibility (S/Souffle/Meetings/Capture/CallSignalReader.swift:1-30). That is macOS API.
 - `CallDetector` and `CallOfferPolicy` (S/SouffleCore/Notetaker/) are the pure part.
2. Row creation. `RecordingStart.begin` creates the meeting row (status `recording`) in SQLite before any capture starts (MeetingRecorder.swift:98-111). Captures begin only after that row exists.
3. Decision. `RecorderMachine` (S/SouffleCore/Notetaker/RecorderMachine.swift) is pure. It sets a maximum duration of 3 h (line 63) and emits actions. `MeetingRecorder.perform` runs them (MeetingRecorder.swift:139-175).
4. Capture, per span (MeetingRecorder.swift:247-294). Micro and system sound are each captured and each transcribed by its own session.
 - Micro: `AudioCapture` (S/Souffle/Dictation/Audio/AudioCapture.swift:9). That is macOS (AVAudio).
 - System sound: `SystemAudioCapture` (S/Souffle/Meetings/Capture/SystemAudioCapture.swift) uses a CoreAudio process tap, `CATapDescription(stereoGlobalTapButExcludeProcesses:)` (line 276) and `AudioHardwareCreateProcessTap` (line 282). That is macOS.
 - While a dictation is running, the micro stream is replaced by silence of the same length (MeetingRecorder.swift:270).
 - `AudioTimeline` and `SourceRoute` (S/Souffle/Meetings/Capture/CaptureSpan.swift:60-110, S/SouffleCore/Notetaker/AudioTimeline.swift) place the audio on the meeting clock. They are pure, in-process computation.
5. Live transcription. `ScribeLiveSession.outputs` (S/Souffle/Meetings/Transcription/ScribeLiveSession.swift:35-58) uses `ScribeConnector.withSocket` (S/Souffle/Dictation/Transcription/ScribeSocket.swift:24-55). This is the network part: a token from the Souffle server (HTTP), then a websocket opened directly to ElevenLabs. See Q9.
6. Assembly. `TranscriptAssembler.apply` (S/SouffleCore/Notetaker/TranscriptAssembler.swift) is pure. `EchoFilter` (S/SouffleCore/Notetaker/EchoFilter.swift) removes the micro's echo of the other voices when turns are read (`MeetingRecord.turns`, S/SouffleCore/Notetaker/MeetingRecord.swift:58-60). The full transcript stays on disk.
7. Disk writes (SQLite, local, `MeetingRecorder.swift:377-391` and `ActiveMeeting.swift`):
 - every 5 s, `appendPending` and `saveNotes` (the user's own notes);
 - on stop, `close` (MeetingRecorder.swift:179-203) waits up to 10 s for the last words (`closeBudget`);
 - then the final write through `ActiveMeeting.finish` (ActiveMeeting.swift:99-118).
8. Report request. `requestNotes` calls `Notetaker.writeNotes(afterRecording:)` (Notetaker.swift:120-126). That calls `MeetingsModel.writeNotes` (S/Souffle/Meetings/MeetingsModel.swift:314-326), then `MeetingNotesWriter.write` (S/Souffle/Meetings/Notes/MeetingNotesWriter.swift:33-57), which does:
 - `store.load` (SQLite);
 - `MeetingNotesPrompt.make` (pure);
 - `AnthropicClient.stream` (network): HTTPS to Anthropic with the user's own keys, or `POST /v1/messages` on the Souffle server;
 - `MeetingNotesParser.parse` (pure);
 - `NotesUpdate.after` (pure, S/SouffleCore/Notetaker/NotesUpdate.swift:17-28);
 - `store.saveNotes` plus a title rename (SQLite).
9. Display. Drafts are shown while the answer is written, at most every 80 ms (MeetingNotesWriter.swift:96-103, `draft`). Once the notes are written, the "Compte rendu prêt" card appears (Notetaker.swift:125).

### Question during or after a meeting

- `MeetingConversation.ask` (S/Souffle/Meetings/Questions/MeetingConversation.swift:80-99) builds the request with `MeetingQuestion.request` (S/SouffleCore/Notetaker/MeetingQuestion.swift:52-65, pure).
- `MeetingAnswerer.answer` (S/Souffle/Meetings/Questions/MeetingAnswerer.swift:13-29) calls `AnthropicClient.stream` (network).
- The answer is shown piece by piece through `MeetingAnswer(reply, isWriting:)` (S/SouffleCore/Notetaker/MeetingAnswer.swift, pure).
- A finished answer is saved to SQLite by `MeetingConversations` (S/Souffle/Meetings/Questions/MeetingConversations.swift:20-30, `saveQuestion`).
- During the call the meeting is the live `LiveCall`; after it, the record.
- Shortcuts (MeetingQuestion.swift:17-21):
- live: `.missed` and `.openPoints`;
- after: `.followUpMail`, `.myActions`, the suggestions written with the report, and `.threeLines` (at most 4, minus those already asked).

### « Écrire le mail de suivi »

This is the shortcut `MeetingQuestion.followUpMail`, labelled « Mail de suivi » (MeetingQuestion.swift:31, wording at 77-83). It is an ordinary question to the model, with no dedicated pipeline. `.shorter` ("Plus court") rewrites the previous mail.

### Styles

- `ReportStyle` has `standard`, `short`, `detailed` and `custom` (S/SouffleCore/Notetaker/ReportRecipe.swift:4-12).
- `custom` takes the user's instructions, capped at 600 characters (ReportRecipe.swift:17, 26). `ReportChoice` also truncates them at 600 (S/Souffle/Meetings/Notes/ReportChoice.swift:12). The user's choice is stored in `Preferences.reportStyle` and `reportInstructions`.
- Empty instructions with `custom` become `standard` (ReportRecipe.swift:24-28).
- Choosing a style in the menu: `MeetingsModel.show(_:of:)` (MeetingsModel.swift:329-336). If a report with that recipe is already stored in `meeting_reports`, it comes back with no model call (done boxes kept through `keepingDone`). Otherwise a new call is made.

### Q1 table

| Step | File | Lines | Network, pure or macOS | Data it needs |
|---|---|---|---|---|
| Offer or detect a call | Meetings/Detection/CallWatcher.swift, Capture/CallSignalReader.swift | 11-40; 1-30 | macOS (audio server, Accessibility) | bundle ids, window titles |
| Pure detection policy | SouffleCore/Notetaker/CallDetector.swift, CallOfferPolicy.swift | whole files | pure | signals |
| Access choice | SouffleCore/API/ServiceAccess.swift | 3-25 | pure | key bundle or session |
| Create meeting row | Meetings/MeetingRecorder.swift | 86-112 | local SQLite | store |
| State machine | SouffleCore/Notetaker/RecorderMachine.swift | 61-100 | pure | events, clock |
| Micro capture | Dictation/Audio/AudioCapture.swift | 9 | macOS | permission |
| System sound capture | Meetings/Capture/SystemAudioCapture.swift | 26-340 | macOS (CoreAudio tap) | permission |
| Place audio on clock | Meetings/Capture/CaptureSpan.swift; SouffleCore/Notetaker/AudioTimeline.swift | 60-110 | pure | chunks, uptime |
| Token mint | SouffleCore/Notetaker/ElevenLabsRequest.swift; SouffleCore/API/TranscriptionTokens.swift; System/SouffleAPIClient.swift | 63-71; 49-61; 41-47 | network (Souffle server) | session, purpose, token id |
| Websocket to ElevenLabs | Dictation/Transcription/ScribeSocket.swift; Meetings/Transcription/ScribeLiveSession.swift | 24-55; 83-226 | network | url, token or key, pcm 16 kHz |
| Reconnect, replay last 20 s | ScribeLiveSession.swift; SouffleCore/Notetaker/ConnectionRules.swift | 83-151; 29-51 | network plus pure rules | replay buffer |
| Assemble turns, echo filter | SouffleCore/Notetaker/TranscriptAssembler.swift, EchoFilter.swift | whole | pure | scribe events |
| Append to disk every 5 s | Meetings/ActiveMeeting.swift; SouffleStorage/SQLiteMeetingStore.swift | 50-56; 87-95 | local SQLite | segments, gaps |
| Final write | ActiveMeeting.swift | 99-118 | local SQLite | record |
| Build report prompt | SouffleCore/Notetaker/MeetingNotesPrompt.swift | 14-21 | pure | turns, names, user notes, platform, start date, language, recipe |
| Call Claude, streamed | System/AnthropicClient.swift; SouffleCore/AnthropicRequest.swift | 28-102; 61-77 | network | access, body |
| Partial JSON draft | SouffleCore/PartialJSON.swift; MeetingNotesParser.swift | 5-32; 26-30 | pure | partial text |
| Final parse | SouffleCore/Notetaker/MeetingNotesParser.swift | 18-23 | pure | complete text |
| Decide what to store | SouffleCore/Notetaker/NotesUpdate.swift | 17-28 | pure | result, re-read record |
| Save report | SQLiteMeetingStore.swift | 184-210, 258-265 | local SQLite | notes json |
| Question prompt and call | SouffleCore/Notetaker/MeetingQuestion.swift; Meetings/Questions/MeetingAnswerer.swift | 52-65; 13-29 | pure, then network | turns, notes, last 6 exchanges |
| Question display and save | SouffleCore/Notetaker/MeetingAnswer.swift; MeetingConversations.swift | 20-66; 20-30 | pure, then local SQLite | reply text |

### Q2: instruction texts for meetings

The prompts live in the app. The server only allow-lists (R/relay/allowlist.rs:1-2).

**Report system prompt**
- Where: `MeetingNotesPrompt.system(for:)` (S/SouffleCore/Notetaker/MeetingNotesPrompt.swift:37-39) = `rules(...)` (lines 99-142) + `shape(recipe)` (68-97).
- Approximate sizes in characters, my own count by script (± a few):
- `rules` ≈ 3,700 (about 3,550 without the interpolations);
- summary rule ≈ 174 (standard, custom and detailed) or 118 (short; I did not count this one precisely);
- sections rule ≈ 510;
- short shape ≈ 517;
- detailed shape ≈ 175;
- custom shape ≈ 906 plus the user's instructions (≤ 600).
- A standard system prompt is therefore about 4,400.
- Variables in the system prompt: `summary` and `sections` (by style) and `recipe.instructions` (custom only).
- User message (lines 16-19): `<meeting platform= started_at=ISO-8601 language= />`, then `<transcript>` with lines `[mm:ss] label: text`, then `<user_notes>` if any.
- platform: `platform.displayName` or "unknown".
- language: `languageCode` or "auto".
- Speaker names enter through `SpeakerTurn.label(names:)`.
- Schema (`schemaJSON(for:)`, lines 152-173), `additionalProperties:false`, passed in `output_config.format` as type `json_schema`:
- always: title, summary, decisions, actions, open_questions, suggestions;
- adds `sections` for every style except short;
- adds `order` for custom;
- decisions and open_questions are `{text, at, from_note}`; actions are `{text, owner, due, at, from_note}`.
- My count of the schema JSON: 1,341 characters standard, 965 short, 1,341 detailed, 1,400 custom.

**Question system prompt**
- `MeetingQuestion.system` (S/SouffleCore/Notetaker/MeetingQuestion.swift:101-127), ≈ 2,230 characters.
- The question text (wording, 67-98) is French:
- missed ≈ 110 + 3-character timestamp;
- mail ≈ 323;
- shorter ≈ 104;
- open points ≈ 109.
- The meeting block is `<meeting state="in progress|over"/>` plus the transcript and notes (the same `content()` function, MeetingNotesPrompt.swift:25-30).
- Then comes `<earlier>` (the last 6 exchanges, `earlierCount`, line 49) and `<question>`.
- No schema: the answer is free text. The prompt asks for lines starting with "- " or "# ", and `MeetingAnswer` reads them.

**Model and parameters**
- Report: `.careful` = `claude-sonnet-5-5`, `maxTokens` 16,000, timeout 120 s, 2 attempts, stream (MeetingNotesWriter.swift:9-14, 65). Effort is the default `.low` (AnthropicClient.swift:42). `Effort.medium` is never used (grep found nothing).
- Question: `.careful`, `maxTokens` 4,000, timeout 60 s (MeetingAnswerer.swift:7-8, 20). When the meeting is over, `cachedContext` is the meeting, with `cache_control: ephemeral` (AnthropicRequest.swift:79-83). While it is live, the meeting goes in the user message and nothing is cached (MeetingAnswerer.swift:15-19).
- Models are defined in `FormattingModel` (S/SouffleCore/FormattingModel.swift:2-45):
- `fast` = `claude-haiku-5-5`, cap 8,000;
- `careful` = `claude-sonnet-5-5`, cap 16,000.
- `body` clamps `max_tokens` to the model cap (AnthropicRequest.swift:68).
- Only `careful` sends `fallbacks:"default"` and the beta `server-side-fallback-2026-07-01` (AnthropicRequest.swift:10, 74).
- Anthropic version header: 2026-10-21 (AnthropicRequest.swift:8). The server sets its own copy (R/relay/anthropic.rs:13).
- The `thinking` parameter is only disabled for `.fast` (FormattingModel.swift:26-28).
- The request has no temperature, no `top_p`, and no `metadata` (the server adds `metadata.user_id` = account id, R/relay/allowlist.rs:58).

### Q3: processing of the model's answer

- Streaming (S/SouffleCore/AnthropicStream.swift):
- It reads SSE bytes. Only `text_delta`, `message_delta.stop_reason` and `message_stop` matter.
- `max_tokens` gives `.cutOff`, `refusal` gives `.refused`, anything else gives `.complete`.
- A mid-stream `error` event becomes `AnthropicError` (`overloaded_error` and `rate_limit_error` give overloaded; `authentication_error` and `permission_error` give keyRejected; the rest give server 500).
- A byte stream that ends without `message_stop` throws `URLError(.networkConnectionLost)` (AnthropicClient.swift:96).
- Partial JSON (S/SouffleCore/PartialJSON.swift:5-32): it closes the open string and brackets, or falls back to the last comma or open bracket. `MeetingNotesParser.draft` uses the first closing that parses (MeetingNotesParser.swift:26-30).
- Final parse (MeetingNotesParser.swift:18-23): `ParseError.notJSON` or `.empty` (`parts.isEmpty` or `isBlank`).
- `isBlank`: no line has more than one word (MeetingNotes.swift:102-105).
- It drops empty items. Strings pass through `Typography.french`.
- Suggestions: 2 at most, 44 characters at most (lines 12-13).
- `from_note` is kept only if the text contains it as written (line 76), and only when user notes exist.
- `at` becomes milliseconds through `MeetingClock.milliseconds(fromLabel:)` (MeetingClock.swift:14-22), which accepts mm:ss or h:mm:ss. **I found no check that the timestamp exists in the transcript or lies within the meeting's length.** An invalid format gives nil; a valid but invented time is kept.
- I found no other fact check (owner, quotes) in the code I read.
- Retries and failures (MeetingNotesWriter.swift:59-81):
- Two attempts for an unreadable or blank answer. Any end other than `.complete` (cut off or refused) fails at once as "Souffle n’a pas pu écrire ce compte rendu". Network errors fail with `error.meetingReason` (MeetingAnswerer.swift:34-42).
- `AnthropicClient.withoutThinking` (AnthropicClient.swift:48-61) retries once with thinking enabled when the API refuses to disable it, and remembers that for the process (lines 12, 58). That only applies to Haiku.
- There is no model fallback in the app. The `fallbacks` field is a server-side Anthropic feature.
- A failure keeps the old report if there is one (NotesUpdate.swift:24-27). Otherwise status becomes `notes_failed` with `notes_failure` text (a short label, never content).
- Question answers (MeetingConversation.swift:119-139):
- `.refused` or an empty `MeetingAnswer` removes the exchange, and a typed question goes back into the input field.
- Otherwise `isCut = ending != .whole`, and the exchange is saved.
- Storage: `meetings.notes_json` plus the `meeting_reports` row (S/SouffleStorage/Schema.swift:167-189).
- Pure or Mac-tied: the parsing and decision logic is in `SouffleCore` and pure. The streaming reader, the `thinking` retry state and the writes are in `Souffle/` (they use `URLSession`, `os`, SQLite).

### Q4: storage

- One SQLite file, `~/Library/Application Support/Souffle/souffle.db` (S/Souffle/System/SouffleDatabase.swift:8-17). Format notes are in S/SouffleStorage/Schema.swift:1-6 (UUIDs as text, UTC milliseconds, WAL, `secure_delete`). The schema version is `PRAGMA user_version` and there are 7 migrations (Schema.swift:9).
- Tables for meetings:
- `meetings` (id, started_at_ms, ended_at_ms, platform, title, status, notes_json, notes_version, updated_at_ms, notes_failure, user_notes);
- `segments` (meeting_id, source, speaker_index, start_ms, end_ms, text, updated_at_ms);
- `gaps` (meeting_id, source, start_ms, end_ms, kind);
- `speaker_names` (PK meeting_id, source, speaker_index);
- `meeting_questions` (id, meeting_id, asked_at_ms, question, answer, is_cut, updated_at_ms);
- `meeting_reports` (PK meeting_id, style, instructions; notes_json, notes_version);
- `deleted_meetings` (id, deleted_at_ms), kept for a possible sync;
- the FTS tables `segments_fts` and `notes_fts`.
- Format of the notes: JSON `MeetingNotes`, `formatVersion = 4` (S/SouffleCore/Notetaker/MeetingNotes.swift:10). Version 1 to 3 still decode.
- Versions of a report: the recipe-keyed rows in `meeting_reports`.
- Retention: `RetentionPolicy` (S/SouffleCore/Notetaker/RetentionPolicy.swift:3-33), with choices unlimited, 30, 90 or 365 days. The purge repeats every 24 h.
- No audio is kept (S/Souffle/Meetings/MeetingRecorder.swift:10-11; PrivacyPane.swift:147).
- Does anything reach the server? The server can see meeting data in two ways.
- The relay carries the transcript and the user's notes as text inside `/v1/messages`, in transit only. The server stores no body: `usage_events` has no column for text (R/usage/record.rs:1; migrations/20261212100000_usage_events.sql). It stores numbers: model, token counts, cost, duration, status.
- `POST /v1/transcription/token` and `/usage` carry a purpose (`meeting_mic` or `meeting_system`), a token id and seconds.
- `souffle.db` is not synced anywhere (the code comments mention a "future sync" only: Schema.swift:1-6).

## 2. What depends on it

- `AnthropicClient`, `AnthropicRequest` and `AnthropicStream` are shared by dictation formatting, live correction and meetings (AnthropicClient.swift:5-7; AnthropicRequest.swift:3-5). `.claude/socle.json` lists `AnthropicClient.swift` as a sensitive file.
- The `ServiceAccess` choice (S/SouffleCore/API/ServiceAccess.swift:13-21) applies to dictation, correction and meetings alike. Own keys win only when both keys are present.
- `TranscriptionTokens` and `ScribeConnector` serve dictation and meetings. `ScribeSocket` is in `Dictation/`. Both are cited as bench-covered in apps/macos/AGENTS.md (Commands).
- A change to a prompt string or to the schema touches stored format `MeetingNotes` (decoded by `NotePoint`/`ActionItem` with version tolerance) and the UI that reads `parts` and `order`.
- `FormattingModel.maximumTokens` is hard-coded in Swift and must match `R/relay/allowlist.rs:14` (see Q7).
- Calls by name that no compiler checks:
- route strings `"v1/messages"`, `"v1/transcription/token"`, `"v1/transcription/usage"`, `"v1/me"`, `"v1/billing/..."` in Swift (AnthropicRequest.swift:39; SouffleAPIClient.swift:45, 51; AccountClient.swift);
- purpose strings `meeting_mic` and `meeting_system` (TranscriptionToken.swift:13-15 versus R/usage/record.rs:26-31);
- JSON field names, snake_case through `SouffleAPIRequest.encode` and `decode`;
- error codes (see Q7).
- `X-Souffle-Version` is attached to every `/v1` call by `SouffleAPIRequest.urlRequest` (S/SouffleCore/API/SouffleAPIRequest.swift:34-49).

## 3. Constraints

- Server `/v1` stays readable by old builds. A new field is optional; a removed one keeps being sent until `SOUFFLE_MIN_APP_VERSION` moves (server/AGENTS.md, Rules).
- Migrations are additive and never edited. The migrator ignores migrations it does not know (server/AGENTS.md).
- The relay's allow-list is strict. It refuses unknown fields, unknown models, `max_tokens` over the cap, non-text content and bodies over 512 KiB (R/relay/allowlist.rs:8, 28-78). Any new field the app sends must be added there first, or the call is `invalid_request`.
- A body limit of 512 KiB (`MAX_BODY_BYTES`) is the comment's estimate for a 3 h meeting at about 220 KB.
- The server logs no body, no query string, no e-mail and no text (server/AGENTS.md, Rules; R/relay/mod.rs:1-3).
- Root AGENTS.md rules: no dictated content in logs; nothing read from or dictated into password fields; claims in the legal texts must stay true; French typography and vouvoiement.
- The app's own AGENTS.md: tests are mandatory for sensitive files, which include `AnthropicClient.swift` (.claude/socle.json). Run `./scripts/meeting-bench/run.sh` after changes in `Meetings/`, `TranscriptionTokens` or `ScribeSocket` (apps/macos/AGENTS.md, Commands).
- Do not relaunch Mathis's running app to test (apps/macos/AGENTS.md, Traps).
- The notes format carries a version, and old versions must still decode (MeetingNotes.swift:5-7). The SQLite file is on version 7 and an older app refuses a newer schema (`SQLiteError.newerSchema`, Schema.swift:29).
- The server decides access only in `usage::access::Access::of` (R/usage/access.rs:1-2, 43-65, 6 dates, first rule wins), and `Standing::read` serializes all decisions through one advisory lock (R/usage/budget.rs:50-60).

## 4. Known traps

- Own server address: `SouffleAPIRequest.releaseBaseURL` is `https://api.souffle.invalid` (S/SouffleCore/API/SouffleAPIRequest.swift:15-17). The comment says it is provisional until deployment, and `reachesServer` returns false for any host ending in `.invalid`. So in this worktree the account features are off for anyone who has not set `serverURL` (SouffleServer.swift:7-11). **Check this before acting: I did not find whether main or the deploy already differs.** deploy/vps/ contains test hosts such as `api.souffle.test`, not a production host.
- `X-Souffle-Version` gate comment: "No auto-update exists, so old builds must get a readable answer, not a crash" (R/http/version.rs:1-2).
- A missing or unreadable header counts as too old (R/http/version.rs:24).
- Thinking: Sonnet refuses to disable thinking, Haiku accepts. Haiku has no server-side fallback and gets HTTP 400 if `fallbacks` is sent (FormattingModel.swift:19-28).
- Haiku mis-attributes speakers in answers; Opus was no better for twice the price (comments at MeetingAnswerer.swift:4 and FormattingModel.swift:5-6, pointing to `scripts/meeting-claude`).
- Echo filter: without a headset the micro hears the speakers and doubles the other voices (S/SouffleCore/Notetaker/EchoFilter.swift:3-6).
- Hard-coded `+` in the websocket query string: "URLComponents leaves + as is; server side it reads as a space" (S/SouffleCore/Notetaker/ElevenLabsRequest.swift:58).
- Unreported tokens count in full: 10 min for a dictation, 30 min for a meeting (S/SouffleCore/API/TranscriptionTokens.swift:10-13). A lost report therefore costs quota.
- Usage rows: "an answer cut on the way may be billed, so it counts as long as it was allowed to be" (server/AGENTS.md; R/relay/answer_usage.rs:1-2, 43-61).
- In `tasks_dir` (the other chantier folders, not tasks/server or tasks/windows), I did not open any plan or note. I only listed the names: `meeting-quality`, `meeting-transcript`, `meeting-window`, `notetaker`, `v1-hardening`, `sovereign`, `made-in-france`, and others. Nothing was read for traps.

## 5. Patterns

**To follow**
- Pure logic goes in `SouffleCore` with Swift Testing suites in `apps/macos/Tests/SouffleCoreTests` (apps/macos/AGENTS.md, Layout). Example: `MeetingNotesParser` (S/SouffleCore/Notetaker/MeetingNotesParser.swift) and `NotesUpdate` (decision in a pure function, writer only executes it, MeetingNotesWriter.swift:42-48).
- Server-side: pure decision modules (`usage::access`, `usage::quota`) with `Result<_, Refusal>`, and handlers that map refusals through `http::error` (R/relay/standing.rs:95-103, R/relay/messages.rs:61-82).
- Errors: one `{code, message}` type with a closed list; the app maps each code to French once (`SouffleAPIError`, S/SouffleCore/API/SouffleAPIError.swift:1-60). An unknown code falls back to the HTTP status (same file, 42-60).
- Logs carry durations and states only, never text (`Log.meetings.notice("Notes written, notes=...")`, MeetingNotesWriter.swift:51).

**To avoid**
- Format 1 notes decoding (decisions as plain strings) remain readable for old data (MeetingNotes.swift:5-7, 162-172). Do not add new fields as required.
- `AnthropicRequest.Effort.medium` is defined (AnthropicRequest.swift:53-54) with a comment "Rédiger les notes d'une réunion" but the notes writer does not use it, so the comment is out of date (MeetingNotesWriter.swift:4 says "effort bas").
- `SouffleServer.baseURL` can be overridden by `defaults write ... serverURL`. This is a development aid (SouffleServer.swift:7-8), not something to build on.

## Q5: `/v1` surface and relay

All routes sit under `/v1`, behind the version gate except the admin, windows (waitlist) and `leaving_site` routes (R/http/mod.rs:58-66). `/health`, `/live`, `/auth/open`, `/billing/*` pages and `/stripe/webhook` are outside `/v1` (R/http/mod.rs:72-79).

| Route | App sends | Server checks | Stores |
|---|---|---|---|
| POST /auth/link (R/auth/routes.rs:51-73) | `{email, device_name}` (the server ignores `device_name`, only `email` is read) | address parse (R/auth/address.rs:11-26), limits per mailbox, IP and day (R/auth/limits.rs) | `login_tokens`: hashes of link and code, `request_id`, expiry (migrations/20261212000000_accounts_and_sign_in.sql:30-44). The answer is always 202 with `request_id` |
| POST /auth/session (R/auth/routes.rs:118-149) | `{token}` or `{request_id, code}`, `device_name`, `app_version` | 64-hex token or 6 digits, name 1 to 100 characters, version 1 to 32, IP limits, new-account limits | `accounts` (email, mailbox, trial_ends_at 15 days, free_until, blocked_at, created_at, free_week_started_at, source, source_detail), `sessions` (token_hash, device_name, app_version, last_seen_at) |
| DELETE /session | none | session | removes the session |
| GET /me | none | session | nothing written. It returns email, trial_ends_at, plan, free_week |
| PUT /me/source (R/auth/source.rs) | `{source, detail?}` | 6 codes, detail ≤ 80 characters and only for "other" | `accounts.source`, `accounts.source_detail` |
| POST /transcription/token (R/relay/transcription.rs:41-97) | `{purpose, token_id}` | caller limit 120 per minute (R/relay/caller.rs:13), quota and budget in one locked transaction, duplicate `token_id` refused | `usage_events` row: kind, seconds_allowed, cost_microdollars, unpaid_microdollars, budget, status |
| POST /transcription/usage | `{token_id, seconds}` | finite and non-negative; first report wins; capped to allowed seconds (R/usage/record.rs:128-165) | `seconds_reported`, corrected cost |
| POST /messages (R/relay/messages.rs:22-59) | JSON body + optional `anthropic-beta` | see allow-list below | `usage_events` row of kind `messages` (model, input and output tokens, cost, duration_ms, status); never the text |
| POST /feedback (R/feedback/routes.rs) | `{kind, message, heard?, written?, expected?, app_version, os_version}` | lengths: message 2,000; dictation texts `DICTATION_MAX`; versions 32 | feedback record (with or without account) |
| Billing: GET /billing, POST /billing/{checkout, portal, stop, resume, stay, withdraw}, DELETE /me (R/billing/routes.rs:24-32) | offer, reason | Stripe state | not read in detail |

Items I did not read for the billing, feedback and sign-in rows: table columns for `feedback`, the Stripe tables, and `session.rs`/`magic_link.rs` expiry values (the app text says 15 minutes, S/SouffleCore/API/SouffleAPIError.swift:93).

**Never stored or logged**
- No text in `usage_events` (R/usage/record.rs:1).
- Request log is one line per request with no body, no query string, no token or e-mail (server/AGENTS.md, Rules).
- Provider errors keep only their status (R/relay/error.rs:7).
- The relay never passes the provider's 401, 403 or 429 (server/AGENTS.md). 400, 404, 413 and 422 become `invalid_request`. Anything else becomes `upstream_unavailable` (R/relay/error.rs:21-60).

### `/v1/messages`, the relay

- Allowed (R/relay/allowlist.rs:28-78):
- top-level fields exactly: `model`, `max_tokens`, `system`, `messages`, `output_config`, `thinking`, `fallbacks`, `metadata`, `stream`;
- models `claude-haiku-5-5` (cap 8,000) and `claude-sonnet-5-5` (cap 16,000), line 14;
- messages: non-empty list of `user`/`assistant` with text only, either a string or `{type:text, text, cache_control?:{type:ephemeral}}` blocks (lines 98-134);
- `output_config` only `effort` (string) and `format` of type `json_schema` (lines 137-150);
- `thinking` must be an object; `fallbacks` only `"default"`; `anthropic-beta` only `server-side-fallback-2026-07-01`.
- The server overwrites `metadata` with `{user_id: account_id}`.
- Body limit 512 KiB (R/relay/allowlist.rs:8; R/relay/routes.rs:12, 16).
- Concurrency: at most 2 calls in flight per account and model (R/relay/in_flight.rs:12). A third gets `TooManyCalls`.
- Cost counting (R/relay/answer_usage.rs and R/usage/price.rs):
- before the call: `at_most_microdollars`, a ceiling, counting the whole body's bytes as cache-written tokens plus `max_tokens` of output (answer_usage.rs:66-73);
- after the call: the real `usage` read from the answer, or the streamed `message_start`/`message_delta`/`content_block_start` events (`StreamMeter`, 115-184);
- missing counts: input is estimated at body length ÷ 3; output is `max_tokens` (lines 45-62);
- `fallback` events switch the model, and `iterations` are priced too, taking the larger of the two costs (line 53);
- prices (price.rs:38-82): Haiku 0.10 / 0.50 dollars per million, above 100k prompt tokens 0.50 / 2.50; Sonnet 5.5 and 5 at 2 / 10; unknown model priced as Fable (10 / 50). Cache write costs ×1.25 and cache read is divided by 10 (20 for Sonnet 5.5);
- transcription: 0.27 dollars per hour (price.rs:104).
- Quotas (R/usage/access.rs and R/config.rs:148-170):
- Trial per day: dictation 60 min, meeting 180 min per stream, text 500,000 microdollars, 300 transcription tokens, 30 meeting tokens, 3 active meeting tokens.
- Friend and subscriber/lifetime (same limits): 4 h and 8 h, 3,000,000 microdollars, 600 tokens, 48 meeting tokens, 6 active.
- Free, per week: 8 min dictation, 30 min meeting, 150,000 microdollars, 400 tokens, 15 meeting tokens, 3 active.
- Shared daily budgets (default 10 dollars each for trials, testers, free), computed in Paris time (R/usage/budget.rs:62-91). Two refusals: `FreeBudgetReached` (this day's budget used up) and `BudgetHeld` (calls running hold the rest).
- The `messages` quota check is `used.text_microdollars >= limit` (R/usage/quota.rs:117-122).
- Sequence: reserve under the account lock and the global advisory lock, write a `running` row at the ceiling, release the lock (R/relay/messages.rs:63-82), then call Anthropic. `text_ended` replaces the ceiling with the true cost (R/usage/record.rs:206-232).
- Streaming (R/relay/text_call.rs:67-84, 118-144): Anthropic's bytes go through an `mpsc` channel (32 pieces) to the app as `text/event-stream`. Pieces are not rewritten; a `StreamMeter` reads them on the side.
- If the app goes away mid-way: the call runs in its own task (`tokio::spawn`, line 52) to its end, so the slot stays taken until the call is counted. When the listener stops reading for 60 s (`APP_PATIENCE`) or drops, the server stops sending but keeps reading Anthropic to count tokens (lines 121-141). On a cut upstream, the app receives an error in the body stream and the row is counted at the allowed maximum. Non-streamed calls are handled the same way in `whole` (lines 56-65).
- Anthropic patience: 150 s for the whole answer or first byte, 60 s silence between pieces (R/relay/anthropic.rs:25-31).

## Q6: version

- The app sends `X-Souffle-Version` on every `/v1` call (S/SouffleCore/API/SouffleAPIRequest.swift:14, 39). The value is `CFBundleShortVersionString`, or "0.0.0" outside a bundle (S/Souffle/Account/SouffleServer.swift:24-28). The server refuses "0.0.0" too since it is below the default minimum.
- `POST /v1/auth/session` also sends `app_version` in the body, and the server stores it per session (`sessions.app_version`). Feedback sends `app_version` too.
- The server's minimum is the env `SOUFFLE_MIN_APP_VERSION`, default "0.1.0" (R/config.rs:88). The gate is `require_minimum` (R/http/version.rs:25-35): below the minimum, or a missing or unreadable header, gives `upgrade_required` with HTTP 426 (R/http/error.rs:106).
- Server parsing allows 1 to 4 dot parts (version.rs:19-20). The app's `AppVersion` takes exactly 3 numbers (S/SouffleCore/AppVersion.swift:7-12).
- What the app does with `upgrade_required`: it only maps the code to French text, "Cette version de Souffle n’est plus prise en charge. Installez la dernière version." and the pill text (SouffleAPIError.swift:100-101, 141, 167). `grep` found no other use of `upgradeRequired` in the app. So there is no forced update flow beyond the message.
- Separately, `UpdateNotice` (S/Souffle/Updates/UpdateNotice.swift:16-39) fetches `https://trysouffle.com/version.json` at launch and once a day. `AppVersion.newer` compares and shows an update row; the page opened is `SouffleSite.download` (`https://trysouffle.com/telecharger`). `version.json` is `apps/web/src/pages/version.json.ts`, and carries only a number.
- A change of API address reaching installed apps: the address is a compiled constant (`releaseBaseURL`, SouffleAPIRequest.swift:17), overridable only by a local `serverURL` default (SouffleServer.swift:9-11). **I found no mechanism, no redirect and no remote-config file that tells an installed app a new address.** `version.json` carries a version only, and the code comment says "A number, never an address" (apps/web/src/pages/version.json.ts:3-4). So an address change needs a new app build. Installed apps would keep calling the old host and, if it is gone, show `offline` ("Serveur Souffle injoignable").
- Transcription token error `upgradeRequired` has `mayPassOnRetry` false (SouffleAPIError.swift:79).

## Q7: rules written twice (Swift, Rust)

| Rule | Swift | Rust |
|---|---|---|
| Models and caps | S/SouffleCore/FormattingModel.swift:3-8, 32-37 | R/relay/allowlist.rs:14 |
| Fallback beta string | S/SouffleCore/AnthropicRequest.swift:10 | R/relay/allowlist.rs:11 |
| Anthropic API version | S/SouffleCore/AnthropicRequest.swift:8 | R/relay/anthropic.rs:13 |
| Prices of Anthropic/ElevenLabs | none (the app has none) | R/usage/price.rs:38-109 (comment: "read on 2026-12-14") |
| Meeting token duration (30 min) and dictation (10 min) | comment in S/SouffleCore/API/TranscriptionTokens.swift:11-13; replay window 20 s (ScribeLiveSession.swift:7) | R/relay/transcription.rs:21-23 (30 × 60, 10 × 60) |
| Dictation floor 120 s and "dictation token = seconds" | none | R/usage/budget.rs:37 |
| Purpose strings | S/SouffleCore/API/TranscriptionToken.swift:11-16 | R/usage/record.rs:12-36 |
| Error codes | S/SouffleCore/API/SouffleAPIError.swift:6-40 | R/http/error.rs:14-93. Rust has `forbidden`, `not_found`, `no_address` that Swift lacks (they fall to HTTP status) |
| HTTP statuses used as fallback | SouffleAPIError.swift:51-59 | R/http/error.rs:95-120 |
| Free week: 1,000 words, 30 min | S/SouffleCore/Account/FreeWeek.swift:11-13 | R/usage/access.rs:133-140 (8 min dictation, 30 min meeting); R/usage/free_week.rs:9 (125 words/min); 7 days at access.rs:129 |
| Plans | S/SouffleCore/Account/AccountPlan.swift:18-24 (strings trial, free, subscriber, lifetime) | R/usage/access.rs:68-77 (adds `blocked`, `friend`) |
| Prices of offers | S/SouffleCore/Account/Billing.swift:16-22 ("84,99 €", "8,99 €", "199 €"), detail text line 26 ("7,08 €", "22 €") | R/billing/offer.rs:64-70 (8,499, 899, 19,900 cents); also Stripe prices in server/deploy/stripe-setup.sh, which I did not read |
| Lifetime places 100 | Billing.swift:35 | R/billing/offer.rs:19 |
| Half price | no number in Swift (the screen text says it) | offer.rs:13 (450 cents off, 2 months); the Rust comment says 8,99 € becomes 4,49 € |
| Trial length 15 days | S/SouffleCore/Account/Account.swift (comes from the server), but French text in apps/web/src/content/legal/conditions.md:17 | R/auth/account.rs:87 (`interval '15 days'`) |
| Trial and friend daily limits (1 h, 3 h; 4 h, 8 h) | none | R/config.rs:149-160, R/usage/access.rs:116-123; the same numbers in conditions.md:17, 26 |
| E-mail address | S/Souffle/Account/SignInEntry.swift (not read) | R/auth/address.rs:11-36 (`+tag` removed, Gmail dots removed) |
| Sign-in token 64 hex, code 6 digits | S/SouffleCore/Account/SignInLink.swift:14, 22-31 | R/auth/secret.rs (`is_token`, not read); R/auth/routes.rs:104-110 |
| Link validity 15 minutes | SouffleAPIError.swift:93 (text) | R/auth/magic_link.rs (not read, expiry not verified) |
| Device name ≤ 100 chars, version ≤ 32 | S/Souffle/Account/SouffleServer.swift:30-35 | R/auth/routes.rs:128-129, 152-160 |
| Source list and detail 80 | S/SouffleCore/Account/HeardFrom.swift:7-18 | R/auth/source.rs:11-14 |
| Feedback 2,000 and 20,000 | S/SouffleCore/API/Feedback.swift:16-19 | R/feedback/routes.rs:47, 50; `DICTATION_MAX` in R/feedback/record.rs (not read) |
| Day in Paris | none (the app reads `resets_at`) | R/usage/budget.rs:77-80 |
| Prompt body size | MeetingNotes writes no size check | R/relay/allowlist.rs:8 (512 KiB) |
| Report instructions 600 chars | ReportRecipe.swift:17 | none (the server sees only the final text) |
| Min app version | AppVersion parse (3 parts) | R/http/version.rs:19 (1 to 4 parts) |

## Q8: texts on where text and sound go

**In-app, S/Souffle/Home/Privacy/PrivacyPane.swift**
- Line 40: "Pendant un enregistrement : votre micro et tout le son du Mac, sauf Souffle. Rien ne démarre sans votre clic. À la fin, pour le compte rendu : la transcription, vos notes et vos consignes. À chaque question : elle, la transcription et vos notes. La réponse reste sur ce Mac. Ce que vous dictez avec Souffle pendant l’enregistrement n’en fait pas partie."
- Lines 99-100, own keys: « Avec vos propres clés » / « Rien de ce que vous dictez ou tapez ne passe par nos serveurs : tout part directement chez les prestataires ci-dessous. »
- Lines 102-103, with an account: « Vos textes, par le serveur de Souffle » / « Ils le traversent pour être mis en forme ou corrigés, sans y être gardés ni journalisés, avec le numéro tiré au hasard de votre compte, jamais votre adresse. Votre voix n’y passe pas. »
- Line 108, "Votre compte, chez Souffle": « Votre e-mail, le nom de ce Mac et la version de Souffle. Un relevé de ce qui passe par votre compte : date, durée des dictées et des réunions, modèle et taille des textes. Les avis que vous nous envoyez, gardés 12 mois. Une dictée que vous signalez comme fausse : ses textes, effacés dès que c’est réglé, au plus tard 30 jours après. Le compte est relu au lancement et à l’ouverture de la fenêtre. »
- Lines 115-116: « Deux sociétés américaines : vos données peuvent quitter l’Union européenne. La voix et sa transcription : ElevenLabs, ses filiales et ses prestataires. Les textes : un service d’intelligence artificielle. »
- Line 147: « Transcription, notes et questions, … Aucun enregistrement audio n’est gardé. »
- Line 79: « … n’est dicté dans un champ mot de passe : ni audio envoyé, ni texte collé. »
- Elsewhere in the app:
- S/Souffle/Home/Settings/AdvancedSettings.swift:78: « Vos clés sont utilisées : Souffle parle directement à ElevenLabs et Anthropic, qui vous facturent. Rien de ce que vous dictez ne passe par nos serveurs. »
- S/Souffle/Home/Settings/MeetingsSettings.swift:23: « Transcription et notes, sur ce Mac. Aucun enregistrement audio n’est gardé. »
- S/Souffle/Account/AccountSection.swift:48: « Votre adresse et vos sessions sont effacées de nos serveurs … ».
- S/Souffle/Feedback/FeedbackModel.swift:31 comment: without an account (own keys), a feedback still goes to the server, without an address.

**Site, apps/web/src/content/legal/confidentialite.md** (dated 2026-12-15; docs/privacy-notice.md says this is the only copy)
- Line 7: « Nous ne gardons ni votre voix, ni vos réunions, ni vos textes, sauf une dictée que vous nous signalez. »
- Line 19: « Vos réunions, seulement pendant un enregistrement que vous avez lancé : votre micro et le son du Mac. Puis la transcription et vos notes, pour écrire le compte rendu et répondre à vos questions. »
- Line 26: « La voix et sa transcription passent par ElevenLabs, ses filiales et ses prestataires. Les textes passent par notre serveur, qui ne les garde pas, puis par un service d’intelligence artificielle, qui reçoit avec eux le numéro tiré au hasard de votre compte, jamais votre adresse. Avec vos propres clés, rien ne passe par notre serveur : tout part directement chez ces deux sociétés. Ce sont deux sociétés américaines … ». It continues: « Le service d’intelligence artificielle efface les textes dans les 30 jours … ElevenLabs garde l’audio et sa transcription … »
- Line 32: « … Pour chaque usage, des nombres : la date, son genre (dictée, micro ou son d’une réunion, texte), s’il a abouti ou été refusé, les secondes de transcription, le modèle, la longueur des textes, le temps de réponse et le coût. Donc quand et combien, jamais quoi. »
- Line 38: « Chaque appel à notre serveur laisse une ligne dans son journal technique : l’heure, l’adresse appelée, la réponse, sa durée et le numéro tiré au hasard de votre compte. Jamais un texte. »

**Terms, apps/web/src/content/legal/conditions.md**
- Line 17: the trial is 15 days, no card, up to 1 h dictation and 3 h meeting per day, with caps on connections and texts.
- Line 18: free is 8 min of dictation per week (about 1,000 words) and 30 min of meeting per week.
- Line 22: trial and free have a daily budget shared by everyone.
- Line 26: paid plans have a guard-rail of 4 h of dictation and 8 h of meeting per day.
- Line 20: lifetime is 199 €, for the first 100 people.
- None of the lines I grepped in the terms speaks about the route of texts or audio. I only grepped; I did not read the whole terms file.

**Which sentences depend on how the call is made**
- "n'a pas de serveur": « Avec vos propres clés, rien ne passe par notre serveur » (confidentialite.md:26) and « Rien de ce que vous dictez ou tapez ne passe par nos serveurs » (PrivacyPane.swift:100). These hold for texts and sound. The account is still read and a feedback or a reported dictation still goes to the server (FeedbackModel.swift:31).
- "qui ne les garde pas" and « sans y être gardés ni journalisés »: true as long as the relay stays a pass-through (R/relay/mod.rs:1-3, R/relay/text_call.rs:1-3).
- « avec le numéro tiré au hasard de votre compte »: set by `allowlist::check` (R/relay/allowlist.rs:58, `metadata.user_id`). Own keys send no `metadata` (AnthropicRequest.swift:61-77).
- « Votre voix n'y passe pas »: audio goes to ElevenLabs directly; only the token and the seconds go through the server (ScribeSocket.swift:34-36; R/relay/mod.rs:2).
- A statement of "nos serveurs" and "hébergé" claims: AGENTS.md forbids "hébergé en France". I did not find one in the files I grepped.

## Q9: live sound connection

- The app asks for a token: `POST /v1/transcription/token` `{purpose, token_id}`, with a 15 s timeout for meetings and 3 s for dictation (S/Souffle/System/SouffleAPIClient.swift:41-47). The app chooses the `token_id` (TranscriptionToken.swift:6).
- The server mints it at ElevenLabs: `POST {base}/v1/single-use-token/realtime_scribe?max_session_duration_seconds={max}` with `xi-api-key` (R/relay/elevenlabs.rs:30-54). It answers `{token_id, token, expires_at (15 min), max_seconds}` (R/relay/transcription.rs:32-62).
- `max_seconds` is decided by the server: the remaining allowance, up to 30 min for meetings (10 min for dictation) (R/relay/transcription.rs:21-23; R/usage/quota.rs:91-113). A meeting gets what is left, a dictation always gets 10 min.
- The websocket is opened by the app, `wss://api.elevenlabs.io/v1/speech-to-text/realtime` (S/SouffleCore/Notetaker/ElevenLabsRequest.swift:36). Query parameters, all decided by the app:
- `model_id=scribe_v3_live`;
- `audio_format=pcm_16000`;
- `language_code` when set;
- one `keyterms` parameter per dictionary word (`PersonalDictionary.keyterms`, S/SouffleCore/PersonalDictionary.swift, not read);
- `no_verbatim=true` only when `removesFillers` is set (not set by the meeting session, ScribeLiveSession.swift:42);
- for the meeting micro: `commit_strategy=vad` and `include_timestamps=true`;
- for the meeting system sound: `commit_strategy=vad` and `diarize=true`;
- `token=` for the Souffle path. The token goes in the URL and is never logged (ElevenLabsRequest.swift:69-72).
- With own keys the header `xi-api-key` is used instead (lines 63-67).
- Two sockets for a meeting: one per source (micro and system), each its own `ScribeLiveSession.outputs` call with its own token (MeetingRecorder.swift:255-262; ScribeLiveSession.swift:35-58). Streams are served in order so reconnections do not steal each other's token (TranscriptionTokens.swift:24-35, 49-61).
- Reconnection (ScribeLiveSession.swift:20-31, 83-151):
- a failed or silent connection reopens, for up to 10 min (`maximumOutage`);
- a refusal for 30 s ends the stream (`maximumRefusal`, `isRefusal`);
- a socket whose token is used up reopens at once, with no outage counted (`tokenUsedUp`);
- three missed pings (3 s apart) or 9 s of silence count as a loss (lines 205-209);
- the last 20 s of audio are replayed (comment at line 7; `ReplayBuffer`, S/SouffleCore/Notetaker/ReplayBuffer.swift), 1 s chunks, confirmed in blocks of 5;
- waits are `RetryPace` (ConnectionRules.swift:29-51): `1 << attempts` seconds up to 8, then 8 s after 8 quick attempts, and 30 s when a token is used;
- two attempts where all audio was received but no words came back stop the stream (line 123).
- After closing, the app reports the seconds used: `POST /v1/transcription/usage` (`TranscriptionTokens.closed`, lines 111-115, 167-186). Unreported tokens are saved in `UserDefaults` under `transcriptionSecondsToReport` (SouffleServer.swift:47-59) and sent at launch.
- Own keys: no token, no `/v1` call, no limit on socket duration (ScribeSocket.swift:29-33, 86-87).

## Q10: benches and tests (partly done)

- `apps/macos/scripts/meeting-bench/` (`run.sh`, `main.swift`, `Scenarios.swift`, `FakeMac.swift`, `FakeServers.swift`, `Verdict.swift`): according to apps/macos/AGENTS.md, it runs the real meeting recorder against a fake microphone, fake system sound and fake ElevenLabs, with cuts, silent network, pauses, headphones, quota and crash scenarios; `run.sh soak 3600` is an hour of random trouble. I did not read these files. It covers the recorder and the socket code, which is Swift. Whether `FakeServers.swift` can run against the real Rust server instead of a fake: not established.
- `apps/macos/scripts/meeting-claude/` (`run.sh`, `main.swift`, `Check.swift`, `ReportCheck.swift`, `ReportProviders.swift`, `meeting.txt`, `podcast.txt`, `workshop.txt`): the model benches cited by code comments (FormattingModel.swift:5-6, MeetingAnswerer.swift:4). It uses three recorded meetings. Not read; it likely calls the providers with the prompts, but I did not check whether it imports `SouffleCore` or has its own copy of the prompt.
- Other scripts present and not read: `apps/macos/scripts/transcript-bench/`, `models/`, `web-fields/`, `live-correction/`.
- `server/bench/load.mjs` and its README (server/bench/README.md:1-25): `bun server/bench/load.mjs <postgres url> 5,20,50,...` runs the real API and Postgres against a fake ElevenLabs and fake Claude. Measured 2026-12-16: about 5 to 14 ms added at 5 to 100 dictations a second, and queueing past about 150 a second because decisions are serialized by `one_decision_at_a_time`. It measures latency and capacity only, nothing about prompt contents. It already runs against a server.
- Test suites seen by name (not read):
- apps/macos/Tests/SouffleCoreTests has `AnthropicRequestTests`, `AnthropicResponseTests`, `AnthropicStreamTests`, `AnthropicThinkingTests`. The `ls | grep` filter only showed these four for my patterns, so other meeting test files may exist under other names.
- server/src/http/tests/ has `abuse.rs`, `auth.rs`, `billing.rs`, `budget.rs`, `deletion.rs`, and more; R/relay/tests.rs is 275 lines. According to server/AGENTS.md, `http::tests::upstream` is a local fake that checks what leaves for ElevenLabs and Anthropic, and `http::tests::logs` asserts nothing sensitive is logged at TRACE.
- Could they run against a server rather than Swift code? Established: `load.mjs` and the Rust HTTP tests already hit the server through HTTP. Not established: the Swift benches' ability to point at a server (the app can be pointed at a local server with `defaults write ... serverURL`, S/Souffle/Account/SouffleServer.swift:7-11, but that is for the whole app).

## 6. Not established

- Q1: I did not read the question UI (QuestionBar, ConversationView), the call window, `LiveCall`, `TranscriptSegment`/`SpeakerTurn.label`, `ScribeEvent` parsing, `AudioCapture`, `RecordingStart`, or `CallDetector`/`CallOfferPolicy` bodies. The "pure or macOS" labels for those rest on file headers and location (SouffleCore versus Souffle).
- Q2: the sizes are my count with a script on string literals, ± some characters, and I did not count the final concatenated request. `PersonalDictionary.keyterms` was not read.
- Q3: I found no check of `at` timestamps against the transcript, but I did not read the UI that displays them (for example `MeetingsModel.show(passageAt:)`, MeetingsModel.swift:253) or search tests for such a check. "Refusal" in the stream path is handled as an end state; I did not check what the UI shows for `.refused` on a report.
- Q4: `SQLiteMeetingStore` bodies, the format of `speaker_index` and `source` values, and `markInterruptedRecordings` at launch were not read. No sync code was found, but I did not grep the whole Swift tree for any upload of `souffle.db`.
- Q5: not read: R/auth/session.rs, magic_link.rs, secret.rs, open_page.rs, R/billing/*, R/feedback/record.rs, `used.rs`, R/relay/tests.rs, migrations other than the three read. Billing and feedback columns are therefore not listed. The 15-minute link and the 90-day session life come from texts, not from the code I read (session expiry from server/AGENTS.md).
- Q6: `Credentials`/session handling in the app after an `upgrade_required` (for example whether it signs out) was not read. Deployment state of the production API host is unknown: `releaseBaseURL` is `.invalid` in this tree.
- Q7: not read, so the pairs are unchecked: S/Souffle/Account/SignInEntry.swift (e-mail rule), `Typography.swift`, R/auth/secret.rs, R/auth/magic_link.rs, server/deploy/stripe-setup.sh, R/feedback/record.rs (`DICTATION_MAX`), `Euros`/`FrenchDay` (Swift formatting versus R/email/french.rs). The "weeks/free-week" pair is established only for the numbers cited.
- Q8: the terms (conditions.md) were only grepped, not read in full; `mentions-legales.md`, `reunions.astro`, `tarifs.astro`, `telecharger.astro` and the onboarding steps (SignInStep, key steps) were not read. I did not look for the exact sentences about meeting question answers in the terms.
- Q9: `ScribeEvent` parsing, `ScribeSocket` lines 100 onward (ping, `waitForSessionStart`, send, receive, `usedUpItsToken`), and dictation's own use of the socket were not read.
- Q10: the content of every script and test listed above is unread.
- `docs/architecture.md` (57 lines) and the `tasks/` plans were not read, so I know of no architecture decision or note beyond what code comments and the two AGENTS.md say.

FILES READ: about 75 (including targeted line ranges and the two AGENTS.md files)
CONFIDENCE: 0.65 for Q1 to Q7 as far as stated; 0.4 for Q8; 0.3 for Q9 beyond the socket opening; 0.2 for Q10.
QUESTIONS FOR THE USER:
- Is the production API address (the app's `releaseBaseURL` is still `https://api.souffle.invalid` in this worktree) already decided, and is a first signed build with the final address planned before the one that will need a later change? Code cannot tell this, and it determines whether "a changed address reaching installed apps" is a real case.
- Is the default `SOUFFLE_MIN_APP_VERSION` of 0.1.0 (R/config.rs:88) the value in production, or is it set in the deploy environment? That decides which builds already get `upgrade_required`.
- For the server-side move of the meeting prompts: should the 600-character custom instructions and the user's own notes be treated as user content the server may not log, as today's rules say for the relay's text? The code settles what is logged, not what should be.