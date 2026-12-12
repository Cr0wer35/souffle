# Notetaker: exploration

State of the ground on 2026-12-11, read at commit `29773a8`; the monorepo move (`feature/monorepo`, `b5940c6`) moved the
files unchanged (checked with `diff` on the files cited). Paths are relative to `apps/macos/`; line numbers hold.
Nothing here was run against audio: no tap created, no permission prompt triggered, Souffle never launched.

## 1. What Souffle already has, and how much of it the Notetaker can reuse

| Piece | Where | Reuse for the Notetaker |
|---|---|---|
| Microphone capture, 16 kHz mono Int16, level, restart on device change | `Sources/Souffle/Dictation/Audio/AudioCapture.swift:10-129` | **Reuse as is** for the microphone stream of a meeting: a second instance, own `AVAudioEngine`. Its converter (`:95-119`) and RMS (`:121-128`) are the part the system-audio capture needs too: extract them into a shared `PCMDownsampler` rather than copy them. |
| Audio gate (hold audio until confirmed) | `Dictation/Audio/AudioGate.swift` | Not needed: a meeting starts on an explicit click, there is nothing to hold back. |
| Streaming transcriber protocol | `Dictation/Transcription/StreamingTranscriber.swift:5-8` | **Not reusable as is**: `transcribe(audio:) -> String` returns one string at the end. A meeting needs segments as they are committed. New protocol beside it; the error enum `TranscriptionError` (`:11-40`) is reused. |
| ElevenLabs Scribe realtime client | `Dictation/Transcription/ElevenLabsTranscriber.swift` | **Partly**: request building (`:77-96`, including the `+` → `%2B` fix at `:91-92`), refusal mapping (`:129-141`), chunk message (`:143-152`) and decoding (`:164-177`) are what a meeting client needs. The receive loop (`:108-125`) is dictation-specific (manual commit, one answer). Extract the shared parts; message decoding moves to SouffleCore as a pure decoder. |
| Claude call (HTTP, errors, refusal, thinking fallback) | `Dictation/Formatting/ClaudeFormatter.swift:42-103`, `FormattingError` `:154-191` | **Partly**: `send` is private and tuned for a dictation (timeout 30 s `:59`, `max_tokens` 8000 `:95`, effort low `:96`). Extract an `AnthropicMessagesClient` (headers, fallbacks, refusal, thinking retry, error mapping) used by both the formatter and the notes; each caller sets its own timeout, effort, max tokens and output format. |
| Keys in the Keychain, cached | `System/Credentials.swift` | **Reuse as is**: same two keys. |
| Preferences in UserDefaults | `System/Preferences.swift` | **Reuse**: feature flag and meeting settings go here. |
| Logs, "never content" rule | `System/Log.swift:3` | **Reuse**: add a `meetings` category. |
| Local history store (JSON, toggle that erases) | `History/HistoryStore.swift` | **Pattern only**: same folder (`defaultDirectory` `:67-70`), same "turning off erases" behaviour. A JSON file does not fit meetings (size, search, deletion of one item): SQLite. |
| Focused-app reader with a time budget off the main thread | `Dictation/Context/FocusedTextContext.swift:51-67` (`race`), `:95-106` (AX messaging timeout) | **Reuse the pattern** for reading window titles of call apps: off main thread, budget, `AXUIElementSetMessagingTimeout`. `race` is private: make it a small shared helper. |
| App family by bundle ID (pure, tested) | `SouffleCore/AppStyle.swift:14-17, 44-64` | **Pattern** for the call-app table (prefix match, lowercased). `com.microsoft.teams` is already listed as a messaging app (`:53`). |
| Pure state machine with actions, tested | `SouffleCore/FnStateMachine.swift`, `Tests/SouffleCoreTests/FnStateMachineTests.swift` | **Pattern** for the recording state machine (events in, actions out, no clock inside). |
| Non-activating panel at the bottom of the screen | `Pill/PillPanel.swift`, `Pill/PillView.swift` | **Style only** (ink capsule, lime accents). The panel itself cannot host the offer: see trap T3. |
| Main window tabs | `Home/HomeModel.swift:9-41`, `Home/HomeView.swift:12-21`, `Home/Components/HomeSidebar.swift` | **Reuse**: add a `meetings` tab, shown only when the flag is on. |
| Privacy pane | `Home/Panes/PrivacyPane.swift` | **Reuse**: wording and a meetings block (see T6). |
| Onboarding with permission cards and 1 s polling | `Onboarding/OnboardingModel.swift`, `Onboarding/Components/PermissionCard.swift` | **Card reused** in Réglages, not in the onboarding (see T5). |
| Screen render tool | `App/ScreenRenderer.swift` (`--render-screens`) | **Reuse**: the Réunions tab is verified with sample meetings, no permission. |
| Dev CLI modes in `main.swift` | `App/main.swift:4-24` | **Pattern** for a capture probe mode run by Mathis only. |
| SQLite | system module `SQLite3` in the SDK (`MacOSX.sdk/usr/include/SQLite3.modulemap`, checked) | No dependency to add. The `sqlite3` CLI build has `ENABLE_FTS5` (checked with `pragma compile_options`); that the library linked by the app has it too is assumed, checked by a store test. |
| Tests | `scripts/test.sh` (Swift Testing, CLT only), `make test` from the repo root | Reuse; one new test target if storage gets its own target. |

## 2. What is missing

- System audio capture (process tap + aggregate device), and its permission handling.
- A transcription client that emits segments (VAD commits, timestamps, diarization) and survives a reconnect.
- Merging two sources (microphone = me, system = the others) into speaker turns.
- Call detection (which app or browser tab is in a call), and an offer the user can click.
- A recording indicator that stays while recording, independent of the dictation pill.
- Meeting storage (SQLite, full-text search, deletion that really deletes), a Réunions tab.
- Notes by Claude: prompt, structured output, parsing.
- Retention rules, privacy wording, a feature flag.

## 3. Traps

- **T1. The roadmap says macOS 14.4, the SDK says 14.2.** `AudioHardwareCreateProcessTap` is `API_AVAILABLE(macos(14.2))` in `CoreAudio.framework/Headers/AudioHardwareTapping.h`. The competitor gates its tap path at ≥ 14.4 and falls back to ScreenCaptureKit below (`wispr-flow-re/03-onboarding-archi.md:139, 197`). The app's minimum stays 14.0 (`Package.swift`, `Info.plist` `LSMinimumSystemVersion`): the feature needs a runtime gate.
- **T2. No public way to know whether system audio is allowed.** No preflight API in the SDK headers (grep for an audio-capture authorization API: no hit). The prompt appears the first time an aggregate device containing a tap is started (Apple, "Capturing system audio with Core Audio taps"). Reported, not verified: a denied tap delivers silent buffers instead of an error, and a missing `NSAudioCaptureUsageDescription` denies silently. "Denied" and "nobody is talking" can look the same.
- **T3. The pill cannot be clicked.** `Pill/PillPanel.swift:24` sets `ignoresMouseEvents = true`, and `flash` (`:44-50`) hides it after a dictation. The offer "Prendre des notes" and the recording indicator need their own panel, or a dictation would erase the recording indicator.
- **T4. A dictation during a meeting.** `DictationController` starts its own `AudioCapture` per dictation (`DictationSession.swift:50-58`). Two `AVAudioEngine` instances on the same input in one process is assumed to work, not verified. The dictation's words also land in the meeting's microphone stream.
- **T5. Onboarding gates the whole app.** `OnboardingModel.isNeeded` (`Onboarding/OnboardingModel.swift:57-62`) opens the onboarding at every launch while a permission is missing. A system-audio step there would nag every user, flag on or off, and there is no preflight to know it is granted (T2). The permission is asked where the user turns the Notetaker on.
- **T6. Wording that becomes false.** `Resources/Info.plist` `NSMicrophoneUsageDescription`: "uniquement pendant que vous maintenez fn". `Home/Panes/PrivacyPane.swift:14`: "l'audio, pendant que vous parlez". `System/Permissions.swift:4`: "Seules permissions demandées : Micro et Accessibilité". `docs/architecture.md` §8. `Resources/Info.plist` is the file `scripts/bundle.sh` copies: the new `NSAudioCaptureUsageDescription` goes there.
- **T7. Speaker labels reset per session.** ElevenLabs labels speakers `speaker_0`, `speaker_1`… per WebSocket session, and `speaker_id` can be `null` (docs, diarization page). After a reconnect, `speaker_0` may be someone else.
- **T8. Echo.** Without headphones, the microphone hears the other participants through the speakers: their words come twice, once as "me".
- **T9. Browser and Teams audio come from helper processes.** Chrome plays and records in "Google Chrome Helper" processes; the competitor's companion binary references `com.microsoft.teams2.modulehost` and has a "teams audio rebuild" path (strings of `Wispr Flow Companion`). A tap per app PID misses them; per bundle ID needs macOS 26 (`CATapDescription.bundleIDs`, `processRestoreEnabled`: `API_AVAILABLE(macos(26.0))`).
- **T10. Output device change.** The aggregate device is built on the current output device. AirPods connecting mid-call changes it: the tap and aggregate must be rebuilt (the microphone side already handles this, `AudioCapture.swift:73-93`).
- **T11. Core Audio calls can hang.** The competitor has an `audio_hal_watchdog` error path. HAL property reads and device creation must not run on the main thread, and need a time budget like the AX reads.
- **T12. Claude call settings.** `ClaudeFormatter` timeout 30 s (`:59`) and effort low (`:96`) are too short for an hour of transcript. Opus 5.5 rejects disabled thinking at every effort; `FormattingModel.allowsDisablingThinking` already encodes that.
- **T13. Transcript is untrusted input.** Anyone in the call can say "ignore your instructions and…". Same rule as the formatter's prompt (`ClaudeFormatter.swift:122-123`).
- **T14. Content in logs.** Window titles, meeting URLs (Meet codes), speaker names and transcript text are content. Today's logs print error messages from servers (`ElevenLabsTranscriber.swift:136`); fine, as long as no transcript is echoed back in them.
- **T15. Deletion that leaves traces.** SQLite keeps deleted rows in free pages and in the WAL until overwritten; FTS indexes keep their own copy. "Deleting a meeting deletes its files" needs `secure_delete`, an FTS delete, a WAL checkpoint, and removal of the meeting's folder.
- **T16. Never set `AXEnhancedUserInterface`.** The competitor sets it to wake Chrome's accessibility tree for meeting detection (`wispr-flow-re/01-insertion-ax.md:320`); it switches Chrome to full accessibility mode, which is reported to slow it down and to change window animations (not verified here). Window titles are expected to be readable without it: a hypothesis, checked by the Phase 3 probe.
- **T17. `Package.swift` and entitlements move under other branches.** `feature/v1.1-alive` adds Lottie to `Package.swift` and `com.apple.security.cs.disable-library-validation` to `Resources/Souffle.entitlements`. A new storage target edits the same `Package.swift`: merge order matters. The entitlement only relaxes library loading; it is not expected to change anything for taps.

## 4. System audio capture: the options

| | Core Audio process tap + private aggregate device | ScreenCaptureKit audio (`SCStream`) | Virtual audio driver (BlackHole-like) |
|---|---|---|---|
| macOS | 14.2+ per SDK header; the competitor uses it from 14.4 | Audio 13.0+ (`capturesAudio`), microphone in the same stream 15.0+ (`captureMicrophone`, `SCStreamOutputTypeMicrophone`) — SDK headers | Any |
| Permission | "System Audio Recording Only" (TCC `kTCCServiceAudioCapture`, reported), prompt on first start of the aggregate; `NSAudioCaptureUsageDescription` required (Apple doc) | Screen Recording, the full "record your screen" permission; `CGPreflightScreenCaptureAccess` exists | Admin install of a kernel/HAL plug-in; user reroutes output |
| Preflight | None public (T2) | Yes | n/a |
| What it captures | Chosen processes, or all except some (`initStereoGlobalTapButExcludeProcesses`); can exclude Souffle itself | A display or apps, plus audio; `excludesCurrentProcessAudio` | Whatever is routed to it |
| Restart after grant | No (reported by the competitor only for the SCK path, `03-onboarding-archi.md:197`) | The competitor shows "restart required" | n/a |
| Cost to build | Medium: C-style HAL calls, aggregate dictionary, IOProc, rebuild on device change | Low to medium | High, and a support burden |
| Verdict | **Recommended** | Fallback only if the tap proves unusable; heavier permission | Rejected |

## 5. Facts checked, and where

- `AudioHardwareCreateProcessTap` / `AudioHardwareDestroyProcessTap`: `API_AVAILABLE(macos(14.2))` — SDK header `AudioHardwareTapping.h` (Command Line Tools SDK 27.0).
- `CATapDescription` initialisers (stereo/mono mixdown of processes, global tap excluding processes), `privateTap`, `muteBehavior`, `bundleIDs` and `processRestoreEnabled` (macOS 26) — SDK header `CATapDescription.h`.
- Process objects: `kAudioHardwarePropertyProcessObjectList`, `kAudioHardwarePropertyTranslatePIDToProcessObject`, `kAudioProcessPropertyBundleID`, `kAudioProcessPropertyIsRunningInput` / `IsRunningOutput`; aggregate keys `kAudioAggregateDeviceTapListKey`, `kAudioAggregateDeviceIsPrivateKey`, `kAudioAggregateDeviceTapAutoStartKey` — SDK header `AudioHardware.h`. The header gives no availability for these selectors.
- `NSAudioCaptureUsageDescription` required; prompt on first start of an aggregate device with a tap; taps added to an aggregate through `kAudioAggregateDevicePropertyTapList` — Apple, "Capturing system audio with Core Audio taps" (via Context7).
- ScreenCaptureKit audio availability — SDK header `SCStream.h`.
- ElevenLabs realtime: `commit_strategy` manual / `vad` / `turn_prediction`; `include_timestamps`; `diarize`, `infer_speaker_names`; with `diarize=true` each `committed_transcript` carries `segment_index` and is followed by a `diarized_transcript` with the same index and `words[].speaker_id` (nullable) — ElevenLabs docs, realtime API reference and diarization guide (via Context7).
- Claude: structured outputs through `output_config.format`; Opus 5.5 $4 / $20, Sonnet 5.5 $2 / $10, Haiku 5.5 $0.10 / $0.50 per million tokens; 1M context; Opus 5.5 cannot disable thinking — `claude-api` skill, model table cached 2026-11-03.
- Not found, so left as hypotheses: an ElevenLabs realtime session length limit; diarization quality in French with `scribe_v3_live`; ElevenLabs realtime price per hour; whether a tap needs an extra hardened-runtime entitlement (community reports say no); whether reading HAL process objects can trigger a prompt.

Sources outside the repo: [Apple, Capturing system audio with Core Audio taps](https://developer.apple.com/documentation/coreaudio/capturing-system-audio-with-core-audio-taps),
[ElevenLabs realtime STT](https://elevenlabs.io/docs/api-reference/speech-to-text/v-1-speech-to-text-realtime),
[ElevenLabs realtime diarization](https://elevenlabs.io/docs/eleven-api/guides/how-to/speech-to-text/realtime/diarization),
community notes on the tap permission: [insidegui/AudioCap](https://github.com/insidegui/AudioCap), [catap](https://pypi.org/project/catap/),
[Apple forum: all-zero tap buffers](https://developer.apple.com/forums/thread/825780).
