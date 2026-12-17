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


## Review of the fixes (d0ec915, d97aca5)

2026-12-13, fresh context. Both commits read with their callers; the current Swift files compiled in a copy of the replay
harness (127.0.0.1 only), with a network delay added to the fake token server. No test suite run, app not launched, real
ElevenLabs not called. Later commits on the branch (up to `c6bccd5`) were not reviewed; they do not touch the files of
findings 1 to 4.

### Findings

1. **[critical] `SouffleCore/API/TranscriptionTokens.swift:52`: two sessions of the same stream waiting for the same old
   socket still stop the meeting on « Limite du jour atteinte ».** The refusal is checked against our own tokens only the
   first time (line 45). After the wait, the second request throws its `daily_limit_reached` as is, even when the token
   that now holds the day is the one the other waiter has just received. `endsTheMeeting` then closes the recording as
   interrupted, without notes. The test title « final only when no token of ours still counts » is false on this path.
   - Scenario: trial or paid account, meeting running, AirPods plugged in, then pause and resume within 4 s: this is live
     check 6.4 of `tasks/complet/tests.md`. Also two pauses and resumes, or two capture restarts, within 4 s.
   - Replayed with the real session, connector and tokens: 3 of 15 runs lost a microphone session with
     `dailyLimitReached` (`RecorderMachine.swift:114` then closes the meeting; that step read, not run). On the token
     actor alone, two waiters one second apart: 30 to 62 of 100, with a one-way delay of 5 to 100 ms. The earlier replay
     had a single waiter and no delay.
   - Same cause, much narrower: the old token is reported between the server's refusal and its arrival in the app, so
     line 45 finds nothing of ours and takes the refusal for final. Read, not replayed.
   - Way out: a refusal is final only if no token of ours counted before the request nor counts after it, for every
     request; otherwise wait again until the deadline, then `rateLimited`. Test: two waiters, a server with a delay.

2. **[major] `Meetings/Transcription/ScribeLiveSession.swift:87`, reached through the new `rateLimited`: what was said
   between two close restarts can be lost without a trace.** The waiter that does not get the token is told to retry, but
   its audio has ended, so `run` returns before sending it and before yielding `connectionLost`: no text, no gap.
   - Scenario: as above, when the latest session gets the token first: the words said between the AirPods and the pause
     (4 s at most) are missing, and the transcript does not show it.
   - Replayed: three restarts 1.5 s apart, two tokens per stream for three sessions; one session of each stream ends
     normally with nothing sent.
   - Way out: serve the waiters in order; when the audio has ended unsent, record the gap.

3. **[minor] `TranscriptionTokens.swift:124-126`: the second of two sockets closed together can be reported with an old
   count.** The loop runs over a copy of `seconds` taken before the first report, but reads `open` live.
   - Scenario: a meeting stops, its two sockets close a few ms apart. Replayed: 59 s on each stream, 59 and 30 reported.
     Up to 30 s too few per stop, 0 for a meeting under 30 s. In the user's favour; was there before d0ec915.
   - Way out: read `seconds[id]` when sending.

4. **[minor] `TranscriptionTokens.swift:128-130`: a report that overtakes its own late request is dropped**, and that
   token then counts in full (600 s, or the day of meetings, which stops the recording). Already written as « Left »; not
   replayed. Way out: for an id whose answer was lost, keep it after `invalid_request` and send it once more later.

5. **[minor] `App/AppDelegate.swift:148` since d97aca5: the sign-in link opens the Réglages on the last tab used (Dictée
   after a launch), not on Compte.** The comment above it says they open « pour la montrer ».
   - Scenario: own keys saved, sign-in link asked for, Souffle relaunched or another tab chosen, link clicked: Dictée
     opens, and neither the success nor « Ce lien a expiré » is visible. Before, Compte was the first block of the page.
     Without keys the guided setup opens instead: not affected.

6. **[minor] `DictationController.swift:265` with `AppDelegate.dictationRefused`: a trial that ends between the
   transcription and the formatting opens the main window right after Cmd+V is posted.** `AppWindow.show()` takes the
   keyboard (`makeKey`, `activate`), so the paste could land in Souffle instead of the target app. Once per account at
   most; order of calls read, not tried.

7. **[minor] Leftovers of the move.** `LiveCorrection/RecentApp.swift:3` still says « Plume › Correction ». Several moved
   texts keep ordinary spaces before « : », « ; » and inside « », against the typography rule of `AGENTS.md`; they were so
   before.

### The earlier findings

| # | Closed? | How checked |
|---|---|---|
| 1 | **No.** One restart: yes. Two within 4 s: no (finding 1 above) | replayed |
| 2 | Yes: closed right after the flush or the cancel, also during the handshake, with an account and with own keys | replayed |
| 3 | Yes for a lost answer; the overtaking report stays (finding 4 above) | replayed, server side read |
| 4 | Yes for a dictation, network failures of the relay included; command mode still fails, as written | read |
| 5 | Yes: sound given back, microphone stopped, key state reset; a release at the same moment is shown once, by the pipeline | read |
| 6 | Yes, the three texts | read |
| 8 | Yes: the message is private, and `TranscriptionError.server` carries only the type | read |

### Checked, nothing to report
- Server: an id already used is refused before ElevenLabs is called, whoever owns the row; the report still needs the
  right account; `token_not_minted` only runs on a row this request has just inserted; the quota is decided under the
  account lock as before. Its two new tests check the new rule. The `.sqlx` hashes match their queries.
- Password field: the gate opens only after the field is checked; a transcription that fails first sends and pastes nothing.
- Quit, relaunch, two accounts: an id noted before the call is reported at the next launch, or dropped when another
  account is signed in (its own account then counts it until midnight, as before).
- d97aca5: every setting of the old page and of Plume › Correction is in one tab; Compte is hidden from the page and the
  search without a server.

### Not verified
- Live checks 6.1 to 6.7, and how real AirPods announce themselves (one hole or several).
- The screens were not rendered.
- Duplicates by tool: `socle-quality` has no `quality` section for this repo. By hand: none found.

### For Mathis to confirm (plan)
- `tasks/server/plan.md`: the app now chooses `token_id`, a change of the validated API made after the review and marked
  « to be confirmed by Mathis ».
- `tasks/complet/plan.md`: live correction moved from Plume to Réglages, marked « to confirm ». The tabs themselves were
  asked for by Mathis.

The verdict rests on finding 1.

VERDICT: ship: no
Ship allowed: no

## After the review of d0ec915 and d97aca5: what was fixed (not a verdict)

Fixed in f0d7c89, tests first, then the reviewer's own replay built again on fa4d277:

| Finding | Now | Checked |
|---|---|---|
| 1, false « limite du jour » | Requests of a stream are served in order, and a refusal is final only when none of our tokens counted before or after it | `airpods 25`: 0 session lost in 15 runs. `waiters` at 5, 25 and 100 ms: 0 `daily_limit_reached` in 300; the second request gets `rate_limited`, which a meeting retries, because the first never gives its token back in that scenario. `servedInOrder`, `refusalOvertaken`, `limitStillHeld` are permanent tests |
| 2, words never sent without a gap | What was not sent is written as a gap | `stop-offline` and `pause-offline` of `make meeting-bench` |
| 3, old count | The seconds are read again just before each report | `stale 5`: 59 and 59; `lastSeconds` |
| 4, overtaking report | Left, as before: counts against the user until midnight, at most one token | not replayed |
| 5, sign-in link | Opens Réglages › Compte | read |
| 6, end of trial at the paste | The window opens 1 s after the paste | read, to try live |
| 7, texts | « Plume › Correction » gone; non-breaking spaces held by a test | `InterfaceTypographyTests` |

No new independent verdict on these lines yet: the review of c6bccd5..76c6ee3 covers f0d7c89.

## Review before going live (2026-12-14, fresh context, Opus, whole `server/` at 5e21cd2)

Replayed by tests in a copy of the server, not in the repo (« proved »), or read in the code (« read »).

| # | Severity | Where | What happens | Fix asked |
|---|---|---|---|---|
| 1 | critical, proved | `usage/record.rs:108`, `usage/today.rs`, `relay/routes.rs:43` | Mint a meeting token, report 0 seconds, again: quota and « active » are freed while each socket may still run 3 h. 300 tokens × 3 h = 900 h, 198 $ a day for one account | Meeting tokens of 30 min (the app already renews a used-up token: `TranscriptionToken.wasUsedUp`); a separate daily cap of meeting tokens per stream, about 24 |
| 2 | critical, proved | `relay/routes.rs:193`, `225-232` | `/v1/messages` without `stream`, then hang up: axum drops the handler, no usage row, slot freed. 10 calls reached the provider, 0 rows | Run the forward in its own task, carried to its end, as streaming does |
| 3 | critical, proved | `auth/account.rs:35-44`, `68-79` | `DELETE /v1/me`, sign in again with the same address: 15 new days, counters at zero; a blocked account comes back too | `trial_history`: keyed hash (HMAC) of the canonical address, end of trial, block; kept after deletion, said in the privacy notice |
| 4 | critical, proved for aliases | `auth/account.rs:20-31`, `auth/rate_limit.rs:72-75` | `x+1@`, `x+2@`, throwaway addresses: 480 trials a day per IP, about 980 $ a day without cheating on anything else | Canonical address (no `+tag`, Gmail dots) unique; about 10 new accounts per IP and day; a global daily budget for trials, past which they stop and we are told |
| 5 | major, proved | `relay/anthropic.rs:14,24,35`, `answer_usage.rs:93-99`, `routes.rs:273-279` | The 150 s cover the whole answer, streamed or not: a long answer is cut and counted 1 output token (0 when not streamed) | Idle timeout for streams; an answer cut or timed out counts `max_tokens` out and an estimate in |
| 6 | major, proved | `auth/magic_link.rs:57,105-125`, `auth/routes.rs:97` | Five wrong codes for someone's address kill the link they just received; `/v1/auth/session` has no limit | A wrong code locks the code only; `POST /auth/link` returns a `request_id` required with the code; per-IP limit on `/auth/session` |
| 7 | major, read | `usage/quota.rs:129-142` | Haiku 5.5 costs 0.50/2.50 $ past 100,000 prompt tokens; one price in the code: counted 5 times too low | Second tier, chosen on all input tokens before the cache weighting |
| 8 | major, rows proved | `relay/routes.rs:181-216` | A finished trial writes one row per refusal, with no rate limit | In-memory limit per account before the database, about 120 a minute |
| 9 | major depending on Brevo's plan, read | `auth/routes.rs:49-54` | No global cap on e-mails; the free Brevo plan stops at 300 a day, one IP can send 480 | Cap per IP and day, and an alert |
| 10 | minor, read | `quota.rs:147-149`, `answer_usage.rs` | `fallbacks: "default"` may answer with Opus 4.8 (5/25 $), priced as Opus 5.5; `usage.iterations` ignored | Add that price, read `iterations` |
| 11 | minor, read | `deploy/compose.yaml:38-58` | `SOUFFLE_LINKS_PER_*` and `SOUFFLE_MAIL_FROM_NAME` never reach the container | Pass them |
| 12 | minor, read | `compose.yaml:32`, `http/mod.rs:46` | The API is killed 10 s after a stop; `/health` does not look at the database | `stop_grace_period`; `SELECT 1` in `/health` |

Deployment: the runbook works almost as written. To change: `main` must hold `server/` first; the repository is public, so
clone by https and drop the deploy key; say `sudo -i`; unattended security updates; fill the spend limits; restore once from
the remote, encrypted copy; be told when a backup fails.

Before the first real account, while the first migration can still change: access computed by one pure function (blocked,
free, subscribed, trial, over) instead of `accounts.plan` as the truth; an unknown plan refuses; limits per kind of access;
the cost kept on each `usage_events` row; `subscription_over` and `account_blocked` known by the app.

VERDICT: not deployable for open sign-up
Ship allowed: no

## Fixes of 2026-12-14

Nothing was deployed, so the first two migrations were edited in place; they are append-only from the first deployment on.
Findings 1 to 10 came out as one commit (a9218c0) and not one each: they rewrite the same tables and the same relay.
« Seen red »: the test failed before the fix, or fails again when the rule is taken out.

| # | Fixed how | Test | Commit |
|---|---|---|---|
| 1 | Meeting tokens of 30 min; 30 a day per stream, not the 24 asked: a nine-minute ElevenLabs outage alone uses 26 (`elevenlabs-down-9m`). In the app, a renewal no longer says « Reconnexion » | `abuse::an_app_that_reports_nothing_still_runs_out_of_meeting_tokens`, `quota::a_meeting_stream_that_reports_no_second…`; bench `token-used-up` (seen red), and `renewal`: one hour, two renewals, 7,320 words out of 7,320 on each stream | a9218c0, a12e972 |
| 2 | Every text call runs in its own task to its end, holding its slot (`relay/text_call.rs`) | `abuse::an_app_that_hangs_up_before_the_answer_is_still_counted` (seen red) | a9218c0 |
| 3 | `trial_history`: HMAC of the mailbox, end of trial, block, random id. Coming back finds the same trial, the same block and the same day | `deletion::*` (5; no new trial and no new allowance seen red) | a9218c0 |
| 4 | One account per mailbox (no `+tag`, no Gmail dots); 10 new accounts per IP and day (an IPv6 /64 is one IP); shared daily budget of 20 $ for all the accounts that do not pay, one e-mail a day to the admins | `abuse::the_aliases_of_a_mailbox_share_one_account`, `abuse::one_network_opens_ten_accounts_a_day…`, `budget::*`, `price::saying_a_socket_was_not_used…` (seen red) | a9218c0 |
| 5 | Streams are cut after 60 s of silence, no longer for their length; the 150 s hold for a whole answer or the first byte. Cut or late: `max_tokens` out, the prompt seen or estimated | `stream::an_answer_that_keeps_coming…`, `stream::a_stream_gone_silent…`, `stream::a_whole_answer_that_comes_too_late…`, `abuse::an_answer_cut_on_the_way…` (seen red) | a9218c0 |
| 6 | A code belongs to a `request_id` that only the app that asked knows; five errors lock that code, never the link; 60 sign-ins per IP and hour. App changed with it | `abuse::wrong_codes_for_someone_s_address…` (seen red), `sign_in_rules::five_wrong_codes_lock_the_code_and_never_the_link`, `abuse::one_network_tries_so_many_sign_ins_an_hour` | a9218c0, b81e869 |
| 7 | Second price, chosen on the whole prompt, cache included and unweighted | `price::a_long_prompt_moves…`, `price::the_second_price_looks_at_all_the_prompt…` (seen red) | a9218c0 |
| 8 | 120 relay calls a minute per account, in memory, before anything is written | `abuse::refused_calls_stop_writing_rows_past_120_a_minute` (seen red) | a9218c0 |
| 9 | 40 links per IP and day, 280 e-mails a day for everyone, then one e-mail to the admins | `rate_limits::the_e_mails_of_the_day_run_out_for_everyone`, `budget::the_admins_hear_that_no_sign_in_e_mail_is_left` (seen red) | a9218c0 |
| 10 | Every model that may answer has its price, an unknown one counts at the dearest Anthropic sells (Fable 5), `usage.iterations` added up. Since 58037d0 the reports are by Sonnet 5.5 and Opus is refused. Not checked: the shape of `iterations`, and that `fallbacks: "default"` picks Sonnet 5 | `relay::every_attempt_behind_an_answer_is_charged`, `price::each_model_has_its_price…`, `relay::only_our_two_models_pass` (the last two seen red with the change of model) | a9218c0, 58037d0 |
| 11 | Every setting passed; `test.sh` compares what the server reads with what compose passes | `test.sh`: « compose passes every setting the api reads » | d0ec5e2 |
| 12 | `stop_grace_period: 3m`, and the server counts its last text calls before it exits; `/health` reads the database, 503 without it | `relay::the_server_stops_only_after_its_last_text_call`, `auth::health_answers…`, `test.sh`: « the api says it lost its database » | d0ec5e2 |

| Deployment | State |
|---|---|
| `main` must hold `server/` first | Said at the top of the runbook, checked at step 5; the merge is Mathis's |
| https clone, no deploy key; `sudo -i`; security updates | Done (c4a7f70) |
| Spend limits | Values suggested (100 $ a month each to start), to be set by hand in the consoles |
| Restore once from the remote copy | Commands written in step 10, to be run on the VPS |
| Told when a backup fails | `alert.sh`, proved by `test.sh` with a fake Brevo. A backup that never starts still says nothing |

| Before the first real account | State |
|---|---|
| Access by one pure function, unknown refused | `usage/access.rs`, `accounts.plan` is gone; `usage::tests::access` |
| Limits per kind of access | `Allowances`: trial (settings), free (constants) |
| Cost on each row | `cost_microdollars`, and `unpaid_microdollars` for the shared budget |
| `subscription_over`, `account_blocked` in the app | Done, plus `free_budget_reached` (b81e869) |
| Support | `support.sh` with `admin_actions`, proved by `test.sh` |

Worst case of one lying trial account: about 16.75 $ a day, 22 $ with text made up for it; a free account 33 $ and 38 $.
All the accounts that do not pay together: 20 $ a day as counted, about 100 $ at most in reality
(`server/deploy/README.md`, « What it can cost »).

Left, and why: the privacy notice (`docs/privacy-notice.md`) is a first draft, without a duration for the fingerprint; a
stalled app that keeps its connection open without reading holds its two slots, and its calls are counted only once it
leaves; `plan.md` still says `friend`, 4 h and 30 $, this section replaces it on those points.

These fixes have not been reviewed by fresh eyes: the verdict above stands until they are.

## Review of 2026-12-14, the cost fixes (`88bb794..3a6cc72`) and the Coolify setup

One critical, four major, each fixed the same day with a test that failed first or a replay:

| Finding | Fix |
|---|---|
| critical: text calls still running were invisible to the shared budget | Each call is written before it leaves at the most it can cost, one decision at a time (`relay::messages::reserve`) |
| major: audio counted at 0.22 $ an hour, 0.27 $ with the personal dictionary | Counted at 0.27 $ |
| major: a few throwaway trials shut every tester out | Two budgets: trials, testers |
| major: `postgres` is also Coolify's database on the shared network; commands that assume Caddy | `COOLIFY.md`, `ship.sh`, replayed against a decoy database |
| major if Coolify's traffic analytics is on: sign-in links in the proxy's log | Off on the VPS (read on 2026-12-14); checked by step 2 of `COOLIFY.md` |
| minor: slots, sleeping app, simultaneous meeting tokens, health check, deleted accounts, removed image | Fixed |

Left as is: 30 meeting tokens a day per stream can run out after two long provider outages in one day.

MAX SEVERITY after the fixes: minor
