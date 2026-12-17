---
validated: yes (Mathis, 2026-12-17)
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
| **Rust library shared by the two apps** | Not in the Mac now | Windows writes the local rules of dictation once in Rust either way, about 900 lines (below); what the library would add is that the Mac drops its own. Those 900 lines of Swift are written and tested. Against: Rust in the Mac's build, CI and benches, a C boundary and its wrappers, and two of the pieces are awkward across it (`TranscriptionTokens` is an actor that calls the network, `SouffleAPIError` is mostly French sentences) |
| **App** | What touches the machine, what must work without an answer, what must not leave the Mac | Each piece has its reason below |

Until then the two apps share **test cases, not code**: the rules that stay local are written out as JSON cases in
`packages/cases/`, read by the Swift tests now and by Windows later. Windows writes its rules in **a crate of its own,
`apps/windows/core/`, without Tauri and without network**, tested on those cases. Linking it into the Mac later is then an
adoption, not a rewrite: looked at when Windows gets live correction and meetings, some 1,500 more lines of guards and assembly.

The 900 lines: the floor (`CutOffWord`, `SpokenCommands`, `Typography`, `Snippets`) 222, `TranscriptionTokens` and
`TranscriptionToken` 243, `SouffleAPIError` 181, `FnStateMachine` 173, `ScribeEvent` 102.

The trial of 2026-12-16 (Swift 6 tools, Command Line Tools alone, toolchain 1.100.1), which printed `5 é🙏 ok`, was: a crate
`crate-type = ["staticlib"]` with `serde_json` and `unicode-segmentation`, one `#[unsafe(no_mangle)] pub extern "C" fn
rules_fit(*const c_char) -> *mut c_char` and its `rules_free`; a SwiftPM target `CRules` with a header and an empty `shim.c`; an
executable with `.unsafeFlags(["-L../rules/target/release", "-lrules"])`. It shows that it links, nothing on signing, Intel Macs or CI.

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
| « Does it sound like an instruction? », hidden selection read by ⌘C, « paste it as said? » without an answer (`pastesAsSpoken`, dbf14d3) | `C/SelectionDictation`, `S/…/PasteInserter` | ~45 | App | The first two decide on a key press in somebody's app, before any call; the last one when no answer came |
| Key, microphone, reading the field, password guard, paste | `S/Dictation/{Hotkey,Audio,Context,Insertion}`, `C/FnStateMachine` | ~1,450 | App | macOS itself, and the rules that never bend |
| **Transcription** | | | | |
| Model and settings of the session | `C/Notetaker/ElevenLabsRequest` | ~35 | **Server** | Come with the token that is asked anyway: no added trip. The host stays written in the app: see « The voice ». The dictionary's words are added by the app: with formatting off they never reach us today |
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
| Own API keys | `S/Keys/`, `C/APIKeyKind`, `C/API/ServiceAccess`, branches | ~190 | **Gone** | Decided by Mathis (2026-12-16). Unused after phase 1, erased from the Keychain in phase 5 |
| Prices of the offers, size of the free week | `C/Account/Billing`, `FreeWeek` | ~25 | **Server** | Written twice today, and a third time by hand on the site (phase 5) |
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

For the same reason **the server never tells the app where to send the voice**: it gives settings, and the app connects to
`api.elevenlabs.io`, written in its code. Otherwise « Votre voix n'y passe pas » would rest on our server's word alone.

### What changes in what we say
With an account, every text already goes through the server; nothing new goes there, nothing is kept.
For those who use their own keys it is the opposite: **their texts start going through our server**, after the app told them
« Rien de ce que vous dictez ne passe par nos serveurs ». They are told, and asked, before the first call (phase 1).
- Phase 1: the sentences on own keys leave the app, the site and `docs/`; the one of the terms becomes the one decided below.
- Phase 2: « son genre (dictée, micro ou son d'une réunion, texte) » also names what the text was for.
- « sans y être gardés ni journalisés » stays true, with more care: the server now reads the texts, it no longer only passes
  them. Tests prove it in each phase.

## Decisions
- Started before the server is online (Mathis, 2026-12-17: « Lance le plan »). What only the online server can tell (the baseline, the speed
  gate, the load on the VPS) is measured before each app part ships, no longer before its code starts. Nothing of it ships before « complet ».
- « Utiliser mes propres clés » is removed (Mathis, 2026-12-16). Kept, the Mac app would keep every instruction and every reading, each change
  would be written and measured twice, and Windows would have the option to write too.
- « À vie », if Souffle stops (Mathis, 2026-12-16): « Si Souffle s'arrête, nous publions avant l'arrêt une dernière version qui fonctionne avec
  vos propres clés, sans compte », on condition that the prototype of phase 1 works. It then goes into the terms, and `souffle-api local` is
  merged with one test per route, extended by phases 2 to 4: left aside, it would no longer work the day it is needed. The sentence is settled
  before the first real payment; if payments open before phase 1, today's sentence still holds, and the new one keeps what it promised.
- Windows starts after phase 2 (Mathis, 2026-12-16): its first version needs phases 1 and 2 and the shared cases, nothing of 3 to 5.
- Each text call keeps what it was for, one word, never a text (Mathis, 2026-12-16). Confidentialité then says: « Pour chaque usage, des
  nombres : […] son genre (dictée, micro ou son d'une réunion, mise en forme, correction, compte rendu, question) ».
- Feature asked by Mathis (2026-12-16). Everything below is proposed by Claude and becomes a decision with the validation.
- **Move, do not change.** No instruction, model or setting is improved while it moves. What leaves the server for Anthropic is
  the same, value for value, as what the Swift code sent. Improvements come after, one at a time, measured.
- **The proof is in three steps**, in each phase that moves a job:
  1. *Same request, same reading*: before anything is deleted, the Swift code writes its requests and its readings for every
     combination of choices into `server/fixtures/`; the Rust tests must find the same ones. Same request, same model: the quality
     cannot have moved.
  2. *The bench*, once, against its score taken the same week with the old code. It catches what the first step forgot.
  3. *The speed*, below.
- **The speed gate measures what we add, not the providers.** The server says in each answer, in `Server-Timing`, the provider's
  time and its own (numbers only, nothing more kept). The app's side does not change: one call before, one call after.
  - *Blocks the app's PR*: `server/bench/load.mjs`, at 5 and 50 a second, three routes taking turns in the same run: the old one, the old
    one again, the new one. The new one adds at most 2 ms to the old one's median. If the two old ones differ by more than 1 ms, the
    run proves nothing and is done again on a quieter machine (whether the bench is that steady is not known: the baseline says, and
    these two limits move with it, written here before phase 2). Processor time, one route at a time: at most 1 ms more a call.
  - *Blocks too*: online, once the server's PR is deployed, 100 calls of each route in turn from a test account: the server's own
    time (`Server-Timing`) has a median at most 5 ms over the old route's.
  - *Reported, does not block*: the 95th percentiles; the whole time of 40 texts by each route; 20 real dictations before and after.
    Two identical routes compared on 40 texts under the former limits (+20 ms median, +60 ms at the 90th percentile) were refused 21 to
    45 % of the time in a simulation (550 ms, spread 15 to 35 %, assumed).
  - The whole time blocks as well if the baseline allows it: to see 20 ms, each route needs about `2 × (1.25 × spread ÷ 10)²` calls,
    200 for a spread of 80 ms, 1,100 for 190 ms. Up to 200 a route, it blocks, median at most +20 ms; above, it is only reported.
- The benches stay in Swift and need no key: they go on through the `claude` command line. They ask `souffle-api write <job>` for
  the request and `souffle-api read <job>` for the reading: the server's own code, then the app's own guards.
- A dictation bench is written in phase 2, **before** the move, on today's instructions. The move does not need it, step 1
  proves it; every later change does, since it will reach everybody the same day.
- The instructions are constants in the code of the server, reviewed and dated by git. No table, no remote settings.
- **Two PRs a phase**, since `deploy.yml` deploys only `main`: the server's first, a route that no app calls yet; the measure online; then the
  app's, the one the gate blocks. An exception to « one chantier = one PR » of `AGENTS.md`, taken with the validation of this plan.
  The new route bothers nobody, **its deployment does**: the api stops before the new one starts (`deploy/vps/apply.sh`, `start_api`), up to 3
  minutes for the answers under way, and no token is given meanwhile. Mathis approves each run: at a quiet hour, no meeting on.
- Each build of the app has its own version number (both the app and the server's minimum are at 0.1.0 today).
- **What an account can ask is ours in three ways: the model, the instructions, the size.** Not the subject: a voice command and a free question
  still write what is asked, and that is their job. Each route has its own limits, above what the app sends.
- `anthropic` 0.1.0 (Rust, official, public beta of 2026-12-16): not during the move, our client is 110 lines and its bytes must
  not change. Looked at once the beta ends, for the streamed answers of phase 4.

## Hypotheses
- « complet » is merged, the server runs on the VPS at `https://api.trysouffle.com` (the app's address since 1e7ac3b, on that branch), and
  Mathis has dictated with it for a week — to validate
- What was read at 4c1418c is still the code after the merge of « complet »: the table is checked again before phase 1 — to validate
- Through the online server, formatting costs under 80 ms more than straight to Anthropic, and the token under 150 ms: targets of
  `tasks/server/plan.md` never measured — to validate (first task of phase 1)
- Nobody who uses their own keys today refuses an account — to validate (Mathis knows them)
- `souffle-api` can run on a Mac without PostgreSQL, started by the app, signed inside its bundle, on the person's two keys: nothing like it
  exists, and sessions, limits and counting all go through the database today — to validate (prototype of phase 1)
- Rust can give the same results as Swift on accents, apostrophes and emojis in what moves (trimming, typography, reading of
  JSON) — to validate (fixtures of phases 2 to 4)
- Reading a report while it is written and sending it in pieces costs the VPS under 50 ms of processor time a report — to
  validate (phase 4, `load.mjs`); otherwise the server sends the raw text and the app keeps the 33 lines of `PartialJSON`
- The two cores of the VPS hold the same gates as the Mac where `load.mjs` ran — to validate (phase 1)

## Phases

### Phase 1: one way in, the account; how to transcribe is decided by the server
Services: server, macos, web
Sensitive: yes
Structure: server: `src/relay/scribe_session.rs` (pure: purpose, language and fillers → settings), used by `transcription.rs`. macos: the
form of `S/Keys/` deleted, `S/Keys/KeysRetired.swift` (the screen, and whether it was accepted); `ServiceAccess` becomes « a session or nothing »;
`C/APIKeyBundle` still reads the keys, to know whom to tell.
Interfaces: `POST /v1/transcription/token` accepts `language?` and `removes_fillers?`, and answers also `settings: [[name, value]]` (model,
format, silence, language…, never a host). The app writes `wss://api.elevenlabs.io/v1/speech-to-text/realtime`, adds the settings, the token
and the `keyterms` of the dictionary; the bench puts its own host in its copy of the file, as today. Old apps ignore `settings`.
The address is first, the removal of the keys is last.
- [x] `load.mjs` made able to run on the VPS: a binary or an image given to it instead of `cargo build`; a database elsewhere than
      localhost only with an explicit « throwaway » flag, still refused if not empty; processor time read as `[[DD-]HH:]MM:SS` (Linux
      prints hours, read as minutes today); tenths of a millisecond (it rounds to one today); the three routes in turn.
      Done with two changes: on Linux that time comes from `/proc`, in hundredths, since `ps` there says whole seconds; each way has its own
      api, so its processor time is measured in the same run instead of one route at a time
- [x] Server: `Server-Timing` on the two existing routes, deployed first: the baseline needs it (written on 2026-12-17; the deployment waits for the
      server to be online, and is the first step of the baseline)
- [ ] Baseline, before any other change, written here with its spread: 20 dictations through the online server and 20 with own keys; `Server-Timing`
      of both existing routes; `load.mjs` on the VPS, run by Mathis at night, fake providers, throwaway database, at paces that leave the
      other project alone.
      **Local figures, not the baseline** (2026-12-17, the M-series Mac, busy, load average 10 to 18): the server of 54af548 against
      the one that gives `Server-Timing` and the settings, 3 runs of 40 s at each pace, the three ways in turn (67 dictations each
      at 5 a second, 667 at 50). Medians, the lowest and the highest of the 3 runs:

      | What the server adds, ms | Old | Old again | New | Old again − old | New − old |
      |---|---|---|---|---|---|
      | Token, 5 a second | 5.8 to 8.3 | 5.4 to 8.2 | 5.3 to 8.3 | −0.3 to 0.2 | −0.5 to 0.1 |
      | Token, 50 a second | 5.3 to 9.0 | 5.6 to 9.2 | 5.6 to 9.1 | 0.1 to 0.2 | 0.0 to 0.3 |
      | Text, 5 a second | 8.4 to 12.0 | 8.7 to 13.1 | 7.5 to 11.9 | −0.4 to 1.0 | −0.9 to −0.1 |
      | Text, 50 a second | 7.4 to 13.4 | 7.7 to 12.5 | 7.7 to 12.6 | −0.9 to 0.3 | −0.9 to 0.3 |
      | Processor time of a dictation | 2.3 to 3.0 | 2.4 to 3.0 | 2.4 to 3.0 | 0.0 to 0.2 | −0.3 to 0.2 |

      From one run to the next a median moves by 3 to 6 ms; inside a run the two old ones never differ by more than 1.0 ms, so the
      gate's two limits (1 and 2 ms) hold here, and only within a run. The 95th percentiles say nothing: 9 to 47 ms at 5 a second, 31 to
      503 ms at 50, on the three ways alike, the whole Mac stalling now and then
- [x] Server: the settings; the same ones as `ElevenLabsRequest` for each purpose, from fixtures
- [x] App: connects with the settings it is given; `ElevenLabsRequest` keeps the host, the purpose and the audio message;
      `meeting-bench`'s fake server gives the settings with the token
- [ ] **Prototype of the last version** (« À vie », decided below), on a branch, two routes only: `souffle-api local`, two keys, no account, no limits, no
      database, on 127.0.0.1, started by a signed app on a Mac that has never seen Souffle. It dictates: written here, with what it
      took and what is missing. Too costly: written here too, and the promise goes
- [x] The screen, shown to whoever has both keys in the Keychain, session or not, before anything leaves through our server (dictation, live
      correction, meetings): « Vos clés ne servent plus. Vos textes passent maintenant par notre serveur, qui ne les garde pas,
      puis par Anthropic. Votre voix va toujours directement chez ElevenLabs. Les limites de votre formule s'appliquent. »
      « Continuer avec mon compte », « Pas maintenant »
- [ ] Testers who had keys get a friend's account (`server/deploy/support.sh`) before the build is sent to them
- [ ] Texts: `PrivacyPane`, `SignInStep`, « Ajoutez vos clés API » of `SouffleServer`, « Clés API » of `OnboardingModel`, the blocked account of
      `SouffleAPIError`, confidentialite.md, `docs/install.md`, `docs/architecture.md` decisions 3 and 8, `docs/roadmap.md`; `conditions.md` as
      the prototype is judged
- [x] `POST /v1/feedback` without an account stays (older apps, and someone not signed in yet); only its comments change
- [x] Last: own keys removed (Réglages › Avancé, onboarding, the branches). The keys themselves stay in the Keychain, unused, until phase 5:
      going back to the former app finds them again. « Effacer mes clés de ce Mac » under the screen, for who wants it now
States: the screen: shown once, until accepted; « Pas maintenant »: nothing leaves, and the next dictation shows it again; without a session:
accepted, then the sign-in step with its own loading and errors; accepted: back to the app, the keys are not mentioned again.
Verification: `cd server && cargo test transcription`; `apps/macos/scripts/test.sh`, with a test that keys in the Keychain and no acceptance give no
access, session or not; `apps/macos/scripts/meeting-bench/run.sh` (32 scenarios pass); `grep -rniE "propres clés|clés API|ownKeys"
apps/macos/Sources apps/web/src docs` finds only `APIKeyBundle`, `Credentials`, `KeysRetired` and, once the prototype works, `conditions.md`;
`grep -rn "wss://" apps/macos/Sources` finds one host; changing the model on a local server changes it for an app not rebuilt; by
hand, with keys and a session: network watched, nothing reaches our server before « Continuer »; the speed gate on the token route.
Out of scope: another transcription provider (`sovereign` phase 2 expects a `url` in the answer: it will be a name among hosts the app knows).

### Phase 2: your dictations are written by the server, as fast as before
Services: server, macos, web
Sensitive: yes
Structure: server: `src/writing/`: `claude.rs` (model, effort, retry with thinking), `dictation/{prompt,answer,route}.rs`; `writing →
relay::{standing,text_call} → usage`, nothing points back. `prompt` and `answer` are pure. macos: `C/API/Dictation.swift`
(request and answer), `S/Dictation/Formatting/DictationWriter.swift` in place of `ClaudeFormatter`.
Interfaces:
- `POST /v1/dictations` `{transcript, as: dictation|over_selection|command, app: {name, id}, style, tone?, quality: fast|careful,
  dictionary, snippet_triggers, before, selection, after}` → `{outcome: text|rewrite|declined, text?}`; refusals keep their `{code}`.
  Limits: transcript 20,000 characters (4,000 for a command), before and after 1,000 each (the app sends 500), selection 40,000, body
  128 KB. Over one of them, `invalid_request`: the words are pasted as said, or nothing over a selection (`pastesAsSpoken`).
- `X-Souffle-Platform: mac|windows`, optional, absent = Mac, kept as `sessions.platform` (nullable). One minimum version each:
  `SOUFFLE_MIN_APP_VERSION` for the Mac as today, `SOUFFLE_MIN_APP_VERSION_WINDOWS`. Before Windows, so that closing old Macs never closes it.
- `usage_events.job`, nullable, additive. `kind` stays `messages`: the quota sums it by name (`usage/used.rs`), and the
  statistics count any other kind as a transcription (`admin/stats.rs`).
- `souffle-api write <job>` (JSON in, request out) and `read <job>` (answer in, result out): no secret, no network, no database.
- `packages/cases/*.json`: the cases of the rules that stay local.
- [ ] First, text unchanged: the building of the request (instructions, styles, message) leaves the app's target for
      `C/DictationRequest.swift`, with plain values in place of `FocusedTextContext`. Private in `ClaudeFormatter` today, where neither a test, a
      fixture nor a bench can reach it
- [ ] Then the bench: `apps/macos/scripts/dictation-bench/`, 60 made-up dictations with what must and must not come out (hesitations,
      « non, jeudi », a question not to answer, dictionary, shortcut left as said, middle of a sentence, list, terminal, mail and chat,
      instruction or text over a selection, command), on `DictationRequest`; its score written here, then it asks `souffle-api`
- [ ] Fixtures written by the Swift code: every style × tone × job, with and without selection; answers refused, empty, cut, with the
      marker
- [ ] Server: the route; a body badly formed or an answer unreadable never shows its content in a log (serde's errors quote the
      value: `http::tests::logs` gets a dictated word in a field of the wrong type)
- [ ] App: the new call. The floor, the shortcuts and the password checks do not move: no answer, the words are pasted as said, as
      today, unless `pastesAsSpoken` says no. `ClaudeFormatter`, `DictationRequest`, the marker and the words of styles and tones are deleted
- [ ] Cases of `CutOffWord`, `SpokenCommands`, `Typography`, `Snippets`, `SelectionDictation` (`soundsLikeInstruction`, `pastesAsSpoken`) and
      `FnStateMachine` written as JSON and read by the Swift tests
- [ ] `X-Souffle-Platform`: read, kept, one minimum each; tests: absent, `windows`, unknown (read as a Mac)
- [ ] Migration for `job` and `platform`; confidentialite.md and `PrivacyPane` say the first
- [ ] `docs/architecture.md` decision 4 (it says « streaming », the code does not), `server/AGENTS.md`
Verification: `cd server && cargo test writing` (fixtures equal); `apps/macos/scripts/test.sh`; the dictation bench within 2 of 60 of its score;
the speed gate, numbers written here; with the server stopped after the token, the text is pasted as said, and « améliore ce texte » over a
selection pastes nothing; one word
changed in the instructions on a local server changes the dictation of an app not rebuilt.
Out of scope: improving the instructions; streaming.

### Phase 3: live correction and « corriger la sélection » are asked to the server
Services: server, macos
Sensitive: yes
Structure: server: `src/writing/correction/{prompt,answer,route}.rs`. macos: `LiveCorrector` keeps only the call; the guards do not move.
Interfaces: `POST /v1/corrections` `{as: line|selection, lines: [text], register: written|casual, extras: [punctuation|negation],
instructions?}` → `{outcome: right|corrected|unreadable, lines: [text], changes: [{from, to, category?}]}`. The app joins the lines to
their place by itself, as today. Limits: 8,000 characters in all (the app sends 200 words around
the cursor, or a selection of 2,000 characters), instructions 600.
- [ ] Scores of the four corpora with the old code, 3 runs each, written here
- [ ] Fixtures: the 4 choices of « Ce que Souffle corrige » × line and selection × register, with and without instructions; answers
      with a code fence, a missing list, lines lost or doubled
- [ ] Server: the route, the numbers of the lines included (`SelectionLines.answered`)
- [ ] App: the new call; `CorrectionPrompt`, `SelectionPrompt` and the reading of the raw answer deleted
- [ ] `live-correction/bench` asks `souffle-api`; same corpora, same judge, same guards
Verification: `cd server && cargo test correction`; `apps/macos/scripts/test.sh`; bench, 3 runs: on each corpus, right lines at most 3 points
under the old code's, damaged lines not more than its worst run (reference 2026-12-13: `check` 154 right, 7 missed, 1 damaged of
162); the speed gate; live, Mail and Slack: a mistake underlined, accepted with Tab.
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
- Bodies up to 512 KB, as `/v1/messages`; a question 2,000 characters, instructions 600, earlier exchanges 6 (as the app does). The second try of a report is a call of its own: allowed and counted as such.
- The stored format (`MeetingNotes`, version 4) does not move: old reports open as before.
- [ ] Scores of the three recordings with the old code, 3 runs each, written here
- [ ] Fixtures: four styles, with and without notes, named voices; whole, partial, cut, blank and refused answers; each shortcut
- [ ] Server: the two routes; the app gone, the call goes to its end and is counted, as today
- [ ] App: the new calls; `MeetingNotesPrompt`, `MeetingNotesParser`, `PartialJSON`, the wording of the questions, then everything named
      `Anthropic*` deleted; `FormattingModel` becomes « Rapide » or « Soignée », without a model's name
- [ ] `meeting-claude` and `models/compare.sh` ask `souffle-api`
Verification: `cd server && cargo test meeting`; `apps/macos/scripts/test.sh`; `meeting-claude/run.sh --check sonnet 3` on the three recordings: at
least 123 facts of 129, none wrong (126 on 2026-12-14); the speed gate, on the time before the call leaves
and on what each piece waits in our server; first line shown and whole report, 5 in turn, reported; `grep -rnE "api\.anthropic\.com|claude-(haiku|sonnet|opus)|Anthropic(Client|Request|Response|Stream|Error)" apps/macos/Sources`
finds nothing (the name stays in Confidentialité: Anthropic still reads the texts); a question and its
« Plus court » on a real meeting.
Out of scope: synthesis over several meetings, a second listening of the recording.

### Phase 5: the app's prices come from the server, and our key only does Souffle's work
Services: server, macos, web
Sensitive: yes
Structure: no new module; `relay/allowlist.rs` and `relay/messages.rs` deleted at the end. Ships in two times: the first two tasks at
once, the closing after the wait.
Interfaces: `GET /v1/billing` also gives `offers: [{offer, cents}]` and `lifetime_places`; `free_week` of `GET /v1/me` also gives `words` and
`meeting_minutes`: added fields only. `POST /v1/messages` removed once `SOUFFLE_MIN_APP_VERSION` is past the builds that use it.
- [ ] App: prices and free week read from the server; without them, the screen shows no amount rather than an old one
- [ ] The site keeps its prices written in its pages (static, and the terms are a contract): `Offers.astro`, `Prices.astro`, `Meta.astro`,
      `tarifs.astro`, `conditions.md`. `apps/web/scripts/prices.mjs`, in `bun run test`, fails when an amount or the number of places
      differs from `server/src/billing/offer.rs`
- [ ] `tasks/windows/plan.md` rewritten on what exists: the routes, `packages/cases/`, the crate `apps/windows/core/`, its own minimum version,
      what it no longer has to write (done after phase 2)
- [ ] The keys of phase 1 erased from the Keychain, the last of `S/Keys/` deleted
- [ ] The notice: `UpdateNotice` already asks the site once a day for the last version; `version.json` also gives `closes: {below, on}`, and the app
      says « Cette version s'arrête le 3 mars. Installez la dernière. » It ships well before the closing: builds older than it read only the
      e-mail, and today's line in the sidebar
- [ ] The e-mail, 30 days then 7 days before, to each account whose session is under the minimum, with the download page; confidentialite.md
      says this e-mail exists (its list of e-mails is closed today)
- [ ] The closing: both e-mails gone and no build from before phase 4 seen for 30 days (`sessions.app_version`, `last_seen_at`), then Mathis
      moves the Mac's minimum version. It closes **every** route to those builds, dictation included. Somebody away longer than that
      comes back to « Installez la dernière version », the e-mail in their box
- [ ] `/v1/messages` and its allow-list deleted: until then, any account chooses the model's instructions and up to 512 KB of text, at our expense
- [ ] The scripts that wrote the fixtures deleted; the fixtures stay, as the tests of the server
Verification: `cd server && cargo test` and `apps/macos/scripts/test.sh` pass; a price changed on a local server shows in an app not rebuilt, and
`cd apps/web && bun run test` then fails; an app under `closes` shows the date; `curl -X POST …/v1/messages` answers 404; the app of phase 4 dictates, corrects and writes a report; an older one reads that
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
- Phase 1: the keys are still in the Keychain, so the former app works again by itself. After phase 5, their owner would paste them again.
- Phase 5: once the minimum version has moved, going back means moving it down and deploying the former image.
- The migration adds two nullable columns; the former image ignores them.
- A server's PR whose measure fails stays online, unused, until it is fixed or removed: no app calls it.

## Open questions
1. Only if the prototype of phase 1 costs too much: the promise « À vie » goes, and how long does the pro rata refund last? — recommended: three
   years instead of two (Mathis). The three months' notice stays in both cases.
