# Review: keyless app (phases 2 to 4, app side)

Diff `b36d521..bd2a7a6`, 2026-12-13, fresh context. Read in full, against `server/src`. The real `TranscriptionTokens`,
`ScribeSocket`, `ElevenLabsTranscriber` and `ScribeLiveSession` were also compiled in a scratch folder against a silent
local WebSocket server and a fake token server applying the rule of `usage/quota.rs` and `usage/today.rs`.
No test suite run, app not launched, real ElevenLabs not called.

## Findings

1. **[critical] `Meetings/MeetingRecorder.swift:287-291` with `ScribeConnector`: headphones plugged in during a meeting
   stop the whole recording.** `reopen` opens the new session while the old one is still in its 4 s flush. The first
   token holds all that is left of the day (the cap is 4 h, the allowance 3 h), so the second is refused with
   `daily_limit_reached`, which `endsTheMeeting`; `sourceFailed` then closes the meeting as interrupted, without notes.
   - Scenario: AirPods connected (a hole over 1 s), or pause then resume within 4 s, or a new meeting within 4 s of the
     last one. Independent of finding 2: the overlap is in the app,
     whatever ElevenLabs does.
   - Replayed: token refused 2.1 s after the start, « Limite du jour atteinte jusqu'à minuit ».
   - What was transcribed before is kept. Plan `friend` is not affected, so Mathis's own account will not show it.
   - Way out: report the old socket before asking for the next token of the same stream, or have the server not hold the
     whole allowance for one token.

2. **[major, critical if ElevenLabs leaves idle sessions open] `Meetings/Transcription/ScribeLiveSession.swift:113-135`, `Dictation/Transcription/ScribeSocket.swift:95-96`:
   the socket of a meeting that stops normally is not closed until the other side closes it; until then its token is
   not reported and holds the whole day's meeting allowance.** `URLSessionWebSocketTask.receive()` does not return when its task is cancelled. After the
   4 s flush, `group.cancelAll()` waits for the receive loop; `socket.close()` and `tokens.closed` come after it.
   - Scenario: trial account, 10 min meeting, stop. The token stays "open" in the app, unreported on the server, where it
     counts 10 800 s. Until ElevenLabs closes the session or Souffle is relaunched, another meeting or a resume after a
     pause gets « Limite du jour atteinte jusqu'à minuit ».
   - Replayed against a server that stays silent: 100 s after the stop, still no close and no report; the second meeting is refused. A dictation cancelled
     while speaking has the same hang and keeps 600 s.
   - Limit: if ElevenLabs closes an idle session by itself, the report leaves at that moment. Not verified.
   - The hang was already there with own keys (a leaked socket); the token accounting makes it serious.
   - Way out: make `ScribeSocket.receive()` cancel the WebSocket in a `withTaskCancellationHandler`.

3. **[major] `System/SouffleAPIClient.swift:39-46`, `SouffleCore/API/TranscriptionTokens.swift:57-66`: a token answer
   that is late or lost costs 600 s of dictation, or the whole day of meetings.** The app gives up after 3 s, the server
   waits up to 10 s for ElevenLabs and has already committed the row. The app never learns the id, so cannot report it.
   - Scenario: ElevenLabs slow for a few minutes: 6 tries, and dictation is refused until midnight with nothing dictated.
     In a meeting, a Wi-Fi cut during the answer makes the next attempt `daily_limit_reached`, which stops the recording.
   - Replayed for dictation. The comment « chacun est donc noté dès qu'il existe » is false on this path.
   - Way out: an id chosen by the app and sent with the request, noted before the call.

4. **[major] `Dictation/DictationPipeline.swift:66`: text already transcribed is thrown away when the relay refuses the
   formatting.** Nothing is pasted, and the history is only written after a paste. The loss exists with own keys, but the
   refusals are new and ordinary: 0.50 $ of text a day, 2 calls in flight.
   - Scenario: the Opus notes of a 3 h meeting cost about 0.50 $; every dictation after it is transcribed, then lost, until
     midnight. Or: notes being written and two quick dictations: the third call is `rate_limited`, its text is lost.
   - Way out: paste the transcript unformatted on a relay refusal.

5. **[major] `Dictation/DictationController.swift` (`confirm`, `finish`): a refusal known at the start is said only at
   the release.** The token is refused about 100 ms after the press (trial over, daily limit, server down), but
   `session.transcription` is awaited only in `pipeline.process`. The pill goes on listening.
   - Scenario: trial over, the user speaks for two minutes, releases, reads « Essai terminé »: everything said is lost.
   - The plan asks for « Serveur Souffle injoignable » in under 3 s.

6. **[minor] Wording that is not true in every state.**
   - `Home/Panes/AdvancedSettingsSection.swift:29`: « Souffle utilisera votre compte Souffle » is also shown to someone
     not signed in, who can then no longer dictate.
   - `Home/Plume/PlumeSection.swift:33`: « facturés en plus » is false with an account.
   - `LiveCorrection/LiveCorrectionController.swift:23`: without keys and without a server, the menu says
     « connectez-vous à Souffle », against the comment of `SouffleServer.isAvailable`.

7. **[minor] `SouffleCore/AnthropicThinking.swift`: the retry with thinking does not exist through the relay**
   (`.souffle(.invalidRequest)` never `mentionsThinking`). No effect while Haiku accepts `thinking: disabled`.

8. **[minor] `Dictation/Transcription/ScribeSocket.swift:123-128`: meeting logs now carry ElevenLabs' error message**,
   `privacy: .public`. The old meeting code logged only its type, and `Log.meetings` promises states and numbers only. No
   case shown where that message repeats dictated words or dictionary terms.

9. **[minor] `SouffleCore/API/SouffleAPIError.swift`, `pillMessage`**: « jusqu'à minuit » is midnight in Paris; wrong in
   another time zone (the long message says it).

10. **[minor] Files over 400 lines touched by the diff**: `App/AppDelegate.swift` (408 to 422) and
    `LiveCorrection/LiveCorrectionController.swift` (759). Both were over before.

## Checked, nothing to report
- Own keys: same request, same moment of connection, nothing added between paste and check mark, no call to our server
  except the account when there is a session; onboarding does not reopen with both keys and both permissions.
- One token per socket, opened at once, never reused. Reports are serialised, sent once, kept on disk when they fail.
- No session or token, and no dictated text seen, in the app's logs or defaults (defaults hold token ids and seconds).
- Request and response shapes, error codes and statuses, `max_tokens` caps: they match the Rust routes.
- Changed tests (`APIKeyBundleTests`, `FormattingErrorTests`, `SouffleAPIRequestTests`): they follow removed code or the
  plan; `ServiceAccessTests` covers what `hasValues` did.

## Not verified
- What ElevenLabs does with a session left idle after the last commit (decides how long finding 2 lasts).
- The measures left open in phase 2 (`mint_ms`, `relay_ms`, a real 20 s token).
- Duplicates by tool: `socle-quality` has no `quality` section for this repo. By hand: none found.

**VERDICT: ship: no**, on finding 1 alone.


## Fixes of 2026-12-13 (on `feature/souffle-complet`)

Findings 1 to 3 replayed with the review's own harness on the current files, before and after.

1. Fixed. `TranscriptionTokens` waits for the previous socket of the same stream only when the server answers
   `daily_limit_reached` while a token of ours still counts; it then reports it and asks again. Still held after 6 s: the
   error is one that passes on retry, so the meeting reconnects instead of stopping. Replay: refused at 2.45 s, old socket
   closed and reported at 6.47 s, new token at 6.51 s, all 8 s of audio sent.
2. Fixed. Cancelling `ScribeSocket.receive()` closes the WebSocket. Replay: closed right after the 4 s flush; a cancelled
   dictation is reported at 1 s.
3. Fixed. The app chooses the token's id and notes it before the call; a lost answer is reported with 0 seconds.
   Left: a report that overtakes its own delayed request is dropped, and that token counts in full.
4. Fixed for a refusal of our relay: the text is pasted as spoken, and the pill says why. Command mode still fails (the
   instruction must not be pasted). With own keys, nothing changed.
5. Fixed. A transcription that fails while listening ends the dictation at once, with its reason. With own keys too.
6. Fixed, the three texts.
7. Left: no effect while Haiku accepts `thinking: disabled`.
8. Fixed: ElevenLabs' message is private in the logs, its type stays public.
9. Fixed: the pill says « Limite du jour atteinte »; the long message names Paris time.
10. Left: both files were over before.

Tests: `TranscriptionTokensTests` (4 new, failing before), `http/tests/relay.rs` (2 new, failing before). 4 and 5 live in
the app target, which has no test target: read and built, to be tried live (`tasks/complet/tests.md`, part 6).
