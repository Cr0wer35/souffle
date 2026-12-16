---
validated: no
branch: feature/thin-app
services: server, macos, web
track: full
---

# thin-app: the server holds the intelligence, the apps stay light

## Context
Asked by Mathis on 2026-12-16: « L'application gère le moins possible de requêtes vers des serveurs externes. C'est tout le
serveur Rust qui doit gérer ça. […] L'idée, c'est que l'application macOS soit la plus légère possible […], que tout Rust le
fasse, comme ça ce sera plus rapide de faire l'application Windows. » Then: « regarde tout ce qu'on peut déléguer au serveur
pour que l'app soit la plus légère possible ».

Today the calls to Claude pass through the server, which holds the key, the limits and the cost, but the app writes the whole
request: instructions, model, schema, and the reading of the answer. That choice (Claude, 2026-12-12: « the prompts stay in the
app ») made sense for one app. A Windows app would write it all a second time.

It starts after « complet » is merged and online, and before Windows. Code read at 4c1418c; explorations in
`explore-dictation.md` and `explore-meetings-server.md`.

## The shape

**The server owns each job from end to end**: instructions, model, parameters, retries, reading the answer. The app sends facts
(what was said, the text around the cursor, the style, the choices made in Réglages) and gets a result. It no longer knows
that Claude exists. The voice still goes straight to ElevenLabs.

| Home | Verdict | Why |
|---|---|---|
| **Server** | Everything that speaks to a text model | Written once for every app; a better instruction reaches everybody the same day, while updates are made by hand; the text model can change without a new app (`sovereign`, phase 2) |
| **Rust library shared by the two apps** | Not now | It works: a Rust library linked into a Swift package with the Command Line Tools alone (tried 2026-12-16). The price is Rust in the Mac's build, CI and benches, `unsafeFlags`, a C boundary and its wrappers, to rewrite Swift that is written and tested. It would spare Windows about 220 lines in its first version. Looked at again when Windows gets live correction and meetings: about 1,500 lines of guards and transcript assembly would then be common |
| **App** | What touches the machine, what must work without an answer, what must not leave the Mac | Each piece has its reason below |

Until that library exists, the two apps share **test cases, not code**: the rules that stay local are written out as JSON cases
that the Swift tests read now and the Windows tests will read.

### What « light » buys, and what it does not
- About 1,500 of the app's 34,794 lines of Swift go (4 %), and some 250 come (estimate). It is the 4 % that decides what is
  written, and the part that changes most often.
- It does not make the app faster, smaller to download or lighter on the battery. It gives nothing offline.
- Windows still has its own hard part to write: key, reading the field, paste, sound, screens. It is spared the prompts, the
  parsing, the models, the retries and their benches, not the interface (about 13,800 lines on the Mac).
- Changing the **transcription** provider still needs a new app: the socket's protocol lives there.
- One server on one VPS becomes necessary to everybody. With an account it already is: no token, no dictation.

## Piece by piece
Lines counted with `wc`; « ~ » when only a part of a file is concerned. `C/` = `SouffleCore`, `S/` = `Souffle`.

The same cost for every « Server » row, not repeated there: **delay**, the same single round trip as today; **offline**, nothing works, but
nothing did, since these jobs already go through the server with an account; **privacy**, the same texts reach it, now read
in memory, never kept; **load**, building and reading a little JSON, held by the speed gate. Only meetings cost more: their stream is read.

| Piece | Today | Lines | Home | Why, and what it costs |
|---|---|---|---|---|
| **Dictation** | | | | |
| Instructions (dictation, « améliore ce texte », voice command), message, `[REWRITE]` marker | `S/Dictation/Formatting/ClaudeFormatter`, `C/SelectionDictation` | ~120 | **Server** | Same single round trip, a smaller body sent. Same texts through the server as today |
| Words of each style and tone given to the model | `C/AppStyle`, `C/Tone` | ~20 | **Server** | The app sends `mail`, `formal` |
| Which app has which style | `C/AppStyle`, `C/AppCategory` | ~60 | App | Used without any call: statistics, terminals where ⌘C is never sent, apps never read. Windows names its apps otherwise |
| Cut-off word, « nouvelle ligne », joining with the text before | `C/CutOffWord`, `SpokenCommands`, `Typography.fit` | ~115 | App | The floor when there is no answer: server unreachable, limit reached, or formatting turned off, where no text reaches us today. Moving them would paste « nouvelle ligne » in words, or send us texts that never leave |
| Shortcuts' text | `C/Snippets` | 82 | App | The site promises it never leaves the Mac (confidentialite.md, « jamais le texte qu'ils écrivent ») |
| « Does it sound like an instruction? », hidden selection read by ⌘C | `C/SelectionDictation`, `S/…/PasteInserter` | ~40 | App | Decides on a key press in somebody's app, before any call |
| Key, microphone, reading the field, password guard, paste | `S/Dictation/{Hotkey,Audio,Context,Insertion}`, `C/FnStateMachine` | ~1,450 | App | macOS itself, and the rules that never bend |
| **Transcription** | | | | |
| Address, model and settings of the session | `C/Notetaker/ElevenLabsRequest` | ~45 | **Server** | Comes with the token that is asked anyway: no added trip. The dictionary's words are added by the app: with formatting off they never reach us today |
| Socket, reconnection, replay, tokens, reading events | `S/…/ScribeSocket`, `ScribeLiveSession`, `C/…/ScribeEvent`, `TranscriptionTokens`… | ~1,300 | App | See « The voice » below |
| **Live correction** | | | | |
| Instructions, model, reading the answer; the same for a selection | `C/LiveCorrection/CorrectionPrompt`, `CorrectionReply`, `Selection/`, `S/LiveCorrection/LiveCorrector` | ~220 | **Server** | Same round trip |
| Guards on the answer: restraint, word diff, filter | `C/LiveCorrection/CorrectionRestraint`, `CorrectionDiff`, `CorrectionFilter`, `WordCount`, `CorrectionSpan` | ~600 | App | The last check before somebody's text is touched, whatever answers. The diff also draws the underlines and feeds the machine: moving the restraint alone would write the diff twice. First candidate for the shared library |
| Learnt and refused words | `C/…/LearnedWords`, `CorrectionMemory`, `RefusedChanges` | ~190 | App | Kept on this Mac only, as said in `docs/architecture.md` |
| Machine, rules per app, keys, applying to the field | `C/LiveCorrection/`, `S/LiveCorrection/` | ~4,200 | App | Every keystroke, with no network |
| **Meetings** | | | | |
| Report: instructions, schema, second try, partial and final reading | `C/Notetaker/MeetingNotesPrompt`, `MeetingNotesParser`, `C/PartialJSON`, `S/Meetings/Notes/` | ~340 | **Server** | The server reads the answer instead of passing it through: a little processor time, nothing kept |
| Questions: instructions, wording of each shortcut | `C/Notetaker/MeetingQuestion` | ~75 | **Server** | The buttons' labels stay |
| Showing an answer | `C/Notetaker/MeetingAnswer` | 84 | App | Reads again, at display, answers already stored as text |
| Recorder, capture, assembling the turns, echo, stored format, the person's notes | `S/Meetings/`, `C/Notetaker/` | ~5,100 | App | Follows the sound; the turns are shown while people speak |
| **Common** | | | | |
| Claude client: request, stream, errors, thinking retry, models and caps | `S/System/AnthropicClient`, `C/Anthropic*`, `C/FormattingModel` | ~475 | **Server** | Goes with the last job that uses it (phase 4) |
| Own API keys | `S/Keys/`, `C/APIKeyKind`, `C/API/ServiceAccess`, branches | ~190 | **Gone** | Question 1 |
| Prices of the offers, size of the free week | `C/Account/Billing`, `FreeWeek` | ~25 | **Server** | Written twice today |
| French text of each error | `C/API/SouffleAPIError` | 181 | App | It must speak when the server does not |
| Account and payment screens | `S/Account`, `C/Account` | ~1,370 | App | The decisions are already the server's; this is interface |
| History, meetings, search, progress | `SouffleStorage`, `S/History`, `C/Progress` | ~1,650 | App | The server keeps no text (Mathis, 2026-12-12) |
| Dictionary, shortcuts, tones | `S/System/Preferences` | ~200 | App | Sent with each call that needs them, kept nowhere. Keeping them is the chantier `sync`, see « Out of scope » |
| Windows, pill, onboarding, design system | `S/Home`, `Pill`, `DesignSystem`… | ~13,800 | App | Interface |

### The voice stays out of our server
One stream is 32 KB/s of sound, 43 KB/s as ElevenLabs wants it; a meeting has two. A hundred streams: 34 Mbit/s in and as much out
(computed, not measured). It would add a leg to every second of sound, cut the dictations under way at each deployment, and make
« Votre voix n'y passe pas » false. And it would spare almost nothing: an app facing our server still needs the socket, the
reconnection and the replay of the last 20 s, since it is the person's network that fails.

### What changes in what we say
Every text already goes through the server; nothing new goes there, nothing is kept.
- Phase 1: the sentences on own keys leave the app, the site, the terms and `docs/`.
- Phase 2, if question 3 is yes: « son genre (dictée, micro ou son d'une réunion, texte) » also names what the text was for.
- « sans y être gardés ni journalisés » stays true, with more care: the server now reads the texts, it no longer only passes
  them. Tests prove it in each phase.

## Decisions
- Feature asked by Mathis (2026-12-16). Everything below is proposed by Claude and becomes a decision with the validation.
- **Move, do not change.** No instruction, model or setting is improved while it moves. What leaves the server for Anthropic is
  the same, value for value, as what the Swift code sent. Improvements come after, one at a time, measured.
- **The proof is in three steps**, in each phase that moves a job:
  1. *Same request, same reading*: before anything is deleted, the Swift code writes its requests and its readings for every
     combination of choices into `server/fixtures/`; the Rust tests must find the same ones. Same request, same model: the quality
     cannot have moved.
  2. *The bench*, once, against its score taken the same week with the old code. It catches what the first step forgot.
  3. *The speed*, below.
- **The speed gate.** Baseline taken in phase 1 on the online server: the 0.7 to 1.1 s of 2026-12-16 are six dictations of one
  sentence with a server on the same Mac. Then, for each job moved, before merging:
  - server alone (`server/bench/load.mjs`, fake providers): the new route adds at most 3 ms more than `/v1/messages` at the 95th
    percentile, at 5 and 50 a second, for at most 1 ms more of processor time a call;
  - real (`server/bench/same-speed.mjs`, new): the same 40 texts, old route and new route in turn, from the Mac to the online
    server: median at most +20 ms, 90th percentile at most +60 ms;
  - whole (dictation): 20 real dictations, median release-to-paste at most 50 ms over the baseline.
  - Over one of these: the phase is not merged.
- The benches stay in Swift and need no key: they go on through the `claude` command line. They ask `souffle-api write <job>` for
  the request and `souffle-api read <job>` for the reading: the server's own code, then the app's own guards.
- A dictation bench is written in phase 2, **before** the move, on today's instructions. The move does not need it, step 1
  proves it; every later change does, since it will reach everybody the same day.
- The instructions are constants in the code of the server, reviewed and dated by git. No table, no remote settings.
- Server first, then the app: each phase deploys a server that answers the old and the new builds, then ships the app. Each build has its
  own version number (both the app and the server's minimum are at 0.1.0 today).
- `anthropic` 0.1.0 (Rust, official, public beta of 2026-12-16): not during the move, our client is 110 lines and its bytes must
  not change. Looked at once the beta ends, for the streamed answers of phase 4.

## Hypotheses
- « complet » is merged, the server runs on the VPS at its final address, the app released carries it (`releaseBaseURL` is
  `https://api.souffle.invalid` in this tree), and Mathis has dictated with it for a week — to validate
- What was read at 4c1418c is still the code after the merge of « complet »: the table is checked again before phase 1 — to validate
- Through the online server, formatting costs under 80 ms more than straight to Anthropic, and the token under 150 ms: targets of
  `tasks/server/plan.md` never measured — to validate (first task of phase 1)
- Nobody who uses their own keys today refuses an account — to validate (Mathis knows them)
- Rust can give the same results as Swift on accents, apostrophes and emojis in what moves (trimming, typography, reading of
  JSON) — to validate (fixtures of phases 2 to 4)
- Reading a report while it is written and sending it in pieces costs the VPS under 50 ms of processor time a report — to
  validate (phase 4, `load.mjs`); otherwise the server sends the raw text and the app keeps the 33 lines of `PartialJSON`
- The two cores of the VPS hold the same gates as the Mac where `load.mjs` ran — to validate (phase 1)

## Phases

### Phase 1: one way in, the account; how to transcribe is decided by the server
Services: server, macos, web
Sensitive: yes
Structure: server: `src/relay/scribe_session.rs` (pure: purpose, language and fillers → address), used by `transcription.rs`. macos:
`S/Keys/` and `C/APIKeyKind` deleted; `ServiceAccess` becomes « a session or nothing ».
Interfaces: `POST /v1/transcription/token` accepts `language?` and `removes_fillers?`, and answers also `url` (`wss://…`, all settings,
token included; never logged). Absent from the answer of an old server: the app builds nothing, it says « service indisponible ».
Old apps ignore `url`. The app adds only the `keyterms` of the dictionary and opens nothing but `wss://`.
- [ ] Baseline, before any change, written here: 20 dictations through the online server and 20 with own keys (`mint_ms`, `relay_ms`,
      `direct_ms`, release-to-paste: numbers only); `load.mjs` run on the VPS at night against its fake providers, in a throwaway
      stack, at paces that leave the other project alone
- [ ] Server: the address with its settings; the same ones as `ElevenLabsRequest` for each purpose, from fixtures
- [ ] `meeting-bench` and its fake servers give the address with the token (the script rewrites it in `ElevenLabsRequest` today)
- [ ] App: opens the address it is given; `ElevenLabsRequest` keeps only the purpose and the audio message
- [ ] App: own keys removed (Réglages › Avancé, onboarding, the branches, « ou continuez avec vos propres clés » of a blocked account).
      Somebody who had keys and no session sees the sign-in step and one sentence saying why; their keys leave the Keychain
      once they are signed in
- [ ] `POST /v1/feedback` without an account stays (older apps, and someone not signed in yet); only its comments change
- [ ] Testers who had keys get a friend's account (`server/deploy/support.sh`)
- [ ] Texts: `PrivacyPane`, `SignInStep`, confidentialite.md (« Qui traite tout cela »), conditions.md (the lifetime offer,
      question 1), `docs/install.md`, `docs/architecture.md` decisions 3 and 8, `docs/roadmap.md`
States: sign-in step for a former key user: loading and errors as today's sign-in; success: back to the app, no word of the keys.
Verification: `cd server && cargo test transcription`; `apps/macos/scripts/test.sh`; `apps/macos/scripts/meeting-bench/run.sh` (32 scenarios
pass); `grep -rniE "propres clés|ownKeys" apps/macos/Sources apps/web/src docs` finds nothing; changing `model_id` on a local server
changes it for an app not rebuilt; 20 dictations: median release-to-paste at most 50 ms over the baseline.
Out of scope: another transcription provider.

### Phase 2: your dictations are written by the server, as fast as before
Services: server, macos, web
Sensitive: yes
Structure: server: `src/writing/`: `claude.rs` (model, effort, retry with thinking), `dictation/{prompt,answer,route}.rs`; `writing →
relay::{standing,text_call} → usage`, nothing points back. `prompt` and `answer` are pure. macos: `C/API/Dictation.swift`
(request and answer), `S/Dictation/Formatting/DictationWriter.swift` in place of `ClaudeFormatter`.
Interfaces:
- `POST /v1/dictations` `{transcript, as: dictation|over_selection|command, app: {name, id}, style, tone?, quality: fast|careful,
  dictionary, snippet_triggers, before, selection, after}` → `{outcome: text|rewrite|declined, text?}`; refusals keep their `{code}`.
  Up to 128 KB; over it (a huge dictionary), `invalid_request`, and the words are pasted as said.
- `usage_events.job`, nullable, additive (question 3). `kind` stays `messages`: the quota sums it by name (`usage/used.rs`), and the
  statistics count any other kind as a transcription (`admin/stats.rs`).
- `souffle-api write <job>` (JSON in, request out) and `read <job>` (answer in, result out): no secret, no network, no database.
- `packages/cases/*.json`: the cases of the rules that stay local.
- [ ] Bench first: `apps/macos/scripts/dictation-bench/`, 60 made-up dictations with what must and must not come out (hesitations,
      « non, jeudi », a question not to answer, dictionary, shortcut left as said, middle of a sentence, list, terminal, mail and chat,
      instruction or text over a selection, command), on today's `ClaudeFormatter`; its score written here, then it asks `souffle-api`
- [ ] Fixtures written by the Swift code: every style × tone × job, with and without selection; answers refused, empty, cut, with the
      marker
- [ ] Server: the route; a body badly formed or an answer unreadable never shows its content in a log (serde's errors quote the
      value: `http::tests::logs` gets a dictated word in a field of the wrong type)
- [ ] App: the new call. The floor, the shortcuts and the password checks do not move: no answer, the words are pasted as said, as
      today. `ClaudeFormatter`, the marker and the words of styles and tones are deleted
- [ ] Cases of `CutOffWord`, `SpokenCommands`, `Typography`, `Snippets` written as JSON and read by the Swift tests
- [ ] Migration for `job`; confidentialite.md and `PrivacyPane` say it (question 3)
- [ ] `docs/architecture.md` decision 4 (it says « streaming », the code does not), `server/AGENTS.md`
Verification: `cd server && cargo test writing` (fixtures equal); `apps/macos/scripts/test.sh`; the dictation bench within 2 of 60 of its score;
the three speed gates, numbers written here; with the server stopped after the token, the text is pasted as said; one word
changed in the instructions on a local server changes the dictation of an app not rebuilt.
Out of scope: improving the instructions; streaming; the dictated instruction that replaces a selection when a limit is reached
(`DictationPipeline`, an existing fault, to fix apart).

### Phase 3: live correction and « corriger la sélection » are asked to the server
Services: server, macos
Sensitive: yes
Structure: server: `src/writing/correction/{prompt,answer,route}.rs`. macos: `LiveCorrector` keeps only the call; the guards do not move.
Interfaces: `POST /v1/corrections` `{as: line|selection, lines: [text], register: written|casual, extras: [punctuation|negation],
instructions?}` → `{outcome: right|corrected|unreadable, lines: [text], changes: [{from, to, category?}]}`. The app joins the lines to
their place by itself, as today.
- [ ] Scores of the four corpora with the old code, 3 runs each, written here
- [ ] Fixtures: the 4 choices of « Ce que Souffle corrige » × line and selection × register, with and without instructions; answers
      with a code fence, a missing list, lines lost or doubled
- [ ] Server: the route, the numbers of the lines included (`SelectionLines.answered`)
- [ ] App: the new call; `CorrectionPrompt`, `SelectionPrompt` and the reading of the raw answer deleted
- [ ] `live-correction/bench` asks `souffle-api`; same corpora, same judge, same guards
Verification: `cd server && cargo test correction`; `apps/macos/scripts/test.sh`; bench, 3 runs: on each corpus, right lines at most 3 points
under the old code's, damaged lines not more than its worst run (reference 2026-12-13: `check` 154 right, 7 missed, 1 damaged of
162); the first two speed gates; live, Mail and Slack: a mistake underlined, accepted with Tab.
Out of scope: the guards (restraint, diff, filter), the automatic mode.

### Phase 4: reports and questions come ready to read
Services: server, macos
Sensitive: yes
Structure: server: `src/writing/meeting/{transcript,report_prompt,report_answer,partial_json,question,route}.rs`. macos: `MeetingNotesWriter` and
`MeetingAnswerer` keep the call, the display and the saving.
Interfaces:
- `POST /v1/meetings/report` `{platform?, started_at, language?, turns: [{start_ms, end_ms, who, text}], notes, recipe: {style,
  instructions?}}` → events `draft {report}` (4 a second at most), `again`, `done {report}`, `failed {code}`.
- `POST /v1/meetings/answer` `{state: live|over, turns, notes, earlier: [{question, answer}], ask: {kind, text?}}` → events
  `text {piece}`, `done {ending: whole|cut|refused}`, `failed {code}`.
- Bodies up to 512 KB, as `/v1/messages`. The second try of a report is a call of its own: allowed and counted as such.
- The stored format (`MeetingNotes`, version 4) does not move: old reports open as before.
- [ ] Scores of the three recordings with the old code, 3 runs each, written here
- [ ] Fixtures: four styles, with and without notes, named voices; whole, partial, cut, blank and refused answers; each shortcut
- [ ] Server: the two routes; the app gone, the call goes to its end and is counted, as today
- [ ] App: the new calls; `MeetingNotesPrompt`, `MeetingNotesParser`, `PartialJSON`, the wording of the questions, then everything named
      `Anthropic*` deleted; `FormattingModel` becomes « Rapide » or « Soignée », without a model's name
- [ ] `meeting-claude` and `models/compare.sh` ask `souffle-api`
Verification: `cd server && cargo test meeting`; `apps/macos/scripts/test.sh`; `meeting-claude/run.sh --check sonnet 3` on the three recordings: at
least 123 facts of 129, none wrong (126 on 2026-12-14); first line shown and whole report no later than the old route by
more than 5 % (median of 5 in turn); `grep -rnE "api\.anthropic\.com|claude-(haiku|sonnet|opus)|Anthropic(Client|Request|Response|Stream|Error)" apps/macos/Sources`
finds nothing (the name stays in Confidentialité: Anthropic still reads the texts); a question and its
« Plus court » on a real meeting.
Out of scope: synthesis over several meetings, a second listening of the recording.

### Phase 5: nothing is written twice, and our key no longer answers just anything
Services: server, macos
Sensitive: yes
Structure: no new module; `relay/allowlist.rs` and `relay/messages.rs` deleted at the end. Ships in two times: the first two tasks at
once, the closing after the wait.
Interfaces: `GET /v1/billing` also gives `offers: [{offer, cents}]` and `lifetime_places`; `free_week` of `GET /v1/me` also gives `words` and
`meeting_minutes`: added fields only. `POST /v1/messages` removed once `SOUFFLE_MIN_APP_VERSION` is past the builds that use it.
- [ ] App: prices and free week read from the server; without them, the screen shows no amount rather than an old one
- [ ] `tasks/windows/plan.md` rewritten on what exists: the routes, `packages/cases/`, what it no longer has to write
- [ ] The wait: no build from before phase 4 seen for 30 days (`sessions.app_version` and `last_seen_at`), then Mathis moves the minimum
      version. It closes **every** route to those builds, dictation included: they read « Installez la dernière version »
- [ ] `/v1/messages` and its allow-list deleted: until then, any account can use our key as a free Claude within its limits
- [ ] The scripts that wrote the fixtures deleted; the fixtures stay, as the tests of the server
Verification: `cd server && cargo test` and `apps/macos/scripts/test.sh` pass; a price changed on a local server shows in an app not rebuilt;
`curl -X POST …/v1/messages` answers 404; the app of phase 4 dictates, corrects and writes a report; an older one reads that
it must be updated.
Out of scope: opening real payments.

## Out of scope
- **Keeping the dictionary, the shortcuts and the tones on the server** (chantier `sync`, opt-in, decided 2026-12-12). It is the one
  thing that would make a second computer easier, and the first time we would keep words of somebody. Confidentialité would have to
  say: which words, for how long, how to erase them, that the shortcuts' text is among them, and no longer « jamais le texte
  qu'ils écrivent ». Nothing here needs it.
- Meetings and history on the server: conversations of other people, never (2026-12-12).
- Sovereign models: this chantier gives the text half of `sovereign` phase 2, not the choice of a provider.
- The shared Rust library: when Windows gets live correction or meetings.

## Rollback
- Phases 1 to 4: the previous app works, `/v1/messages` stays. A server taken back to before a phase leaves the new app without
  its route: dictations are pasted as said, corrections and reports fail. So the server goes back only after the app, or forward
  with a fix. An instruction that turns out bad is a commit undone and a deployment.
- Phase 1: keys erased from the Keychain do not come back; their owner would paste them again.
- Phase 5: once the minimum version has moved, going back means moving it down and deploying the former image.
- The migration adds one nullable column; the former image ignores it.

## Open questions
1. Remove « Utiliser mes propres clés »? — recommended: **yes** (Mathis). Kept, the Mac app keeps every instruction and every reading: nothing
   is deleted, each change is written and measured twice, and Windows has the option to write too, or none. Sending the
   person's key through our server would be cheap, but breaks the only promise of that option. One consequence to settle with it:
   the terms promise those who buy for life that, if Souffle stops, it « reste alors utilisable avec vos propres clés ».
   Proposed: « avec votre propre serveur : le code de l'app et celui du serveur restent publics ». True, but much harder for most people. Nobody has
   bought yet (test payments only): the sentence must change before the first real payment.
2. Windows after phase 2 rather than after phase 5? — recommended: **yes** (Mathis). Its first version is dictation and the account: it needs phases 1
   and 2 and the shared cases, nothing of 3 to 5.
3. Keep, with each text call, what it was for (dictation, correction, report, question)? — recommended: **yes** (Mathis). A word, never a text: without it,
   the speed and the cost of each job cannot be told apart online. Confidentialité then says: « Pour chaque usage, des nombres : […]
   son genre (dictée, micro ou son d'une réunion, mise en forme, correction, compte rendu, question) ».
