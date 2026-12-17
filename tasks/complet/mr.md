## Souffle, all together: live correction, meeting notes, accounts, payments, public site, back office, one interface

Merging changes nothing online by itself: each deployment waits for Mathis's approval in GitHub. Mathis then uses the app every
day for two to three weeks; `tasks/complet/tests.md` is the list of what only he can check.

### Context
Four workstreams lived on four branches that touched the same files. They are brought together here, reviewed, and made
to look like one app, so that one build is tested once and merged once. The site, the payments, the free part, what people
write to us and the back office were added on top, at Mathis's request: one merge.

### Changes
- **macos, live correction**: what is typed in any app is read again after a pause and corrected with Tab. Three modes
  (Sur demande, Discrète, Suggestion by default), a choice per app, words to leave alone. A chat line keeps its tone: no capital
  nor full stop added. The key that corrects can be changed, punctuation and the missing « ne » are options. It works in web
  pages and web apps (Gmail, Notion, Slack), in the middle of a message too (`tasks/web-fields`). Off by default.
- **macos, meetings**: both sides of a call transcribed live, a French compte rendu at the end. The recording survives a
  network cut, a frozen connection, a pause offline, a crash and a quit: what is missing shows as a gap. Off by default,
  marked « expérimental » until a real call has passed.
- **macos, meetings, during the call**: the recording tab is a small pill on the edge, on the left or the right, large or
  hidden if preferred; a problem always shows. A click opens a small window over the call: « Mes notes », the text as it
  arrives, and questions (« Qu’est-ce que j’ai raté ? »).
- **macos, meetings, after it**: the compte rendu starts from the user's own notes and shows what came from them. The page
  keeps it on the left and the questions on the right; « Envoyer par mail » is gone, « Écrire le mail de suivi » writes the
  mail itself. Questions and answers are kept with their meeting and arrive word by word.
- **macos, meetings, your style**: Standard, Court, Détaillé, or your own instructions, for every meeting or a single one. Every
  version is kept: coming back to a style costs nothing.
- **macos, meetings, the compte rendu**: one or two sentences, then decisions and actions in cards, then the meeting by
  subjects; it writes itself under the eyes. An empty answer from the model is refused and asked again.
- **macos, meetings, notes**: bold, italic, bullets, numbers and tick boxes, kept in Markdown in the same column.
- **macos, meetings, dictation**: dictating during a recording no longer cuts the sound, and what is dictated stays out of
  the transcript.
- **macos, meetings, sound**: the Mac's sound is read at the rate of the device (44.1 kHz speakers gave slowed voices), and
  what the microphone hears of the speakers is no longer repeated under « Moi ».
- **macos, meetings, a crash**: the conversion of the Mac's sound kept a rest of the last piece in memory lent by macOS; taken back when a
  device changes, it stopped the app (seen on Mathis's Mac, 2026-12-17). It converts a copy of its own now, held by a check that
  crashed before (`apps/macos/scripts/sound-memory/`).
- **macos, rewriting by voice**: several paragraphs selected in a web page are read as they are. The last welcome page shows the
  gesture (ctrl + the dictation key).
- **macos, a selected text**: select it, dictate « améliore ce texte » with the usual key: it is rewritten in place. Anything that
  is not an order replaces the selection, as before. Never tried live yet.
- **macos, after the trial**: a window says what is left and offers the subscription or the lifetime access; the free part goes on (8
  minutes of dictation and 30 of meeting a week). A dictation under way is never cut.
- **macos, « Votre avis »**: a word to us, or « cette dictée est fausse », whose texts are shown before they leave.
- **macos, dictation**: an opening « non », « si » or « finalement » stays, an order dictated to somebody (« traduis ce document… ») is written, not
  followed, and the model's reasoning is never pasted over a selection. On 40 sentences kept aside, five times each: 191 right of 200 before,
  199 after, as fast (`apps/macos/scripts/dictation-bench/`).
- **macos, opening with the Mac**: a setting, offered on the last welcome page.
- **macos, search**: ⌘K opens it inside Souffle only; other apps keep their own.
- **macos, models**: meeting reports, answers and « Soignée » use Sonnet 5.5 instead of Opus 5.5, as right on our three recordings for half the price.
- **macos, sound**: the Mac's sound is cut while dictating and comes back before the text is pasted, as it was. On by default.
- **macos, account**: sign in with a link by e-mail, 15 days of trial, or your own keys under Réglages › Avancé. Confidentialité says
  what leaves the Mac and who handles it.
- **macos, leaving**: « Résilier votre contrat » and, for 14 days, « Renoncer au contrat ici », on one sheet, two clicks; two months at
  half price offered once; a refund under way says by when it is owed.
- **macos, a newer version**: asked of the site once a day, one line in the sidebar and one in the menu (the site gives a number, never an address).
- **macos, ElevenLabs busy**: said as such; a dictation asks again by itself, a meeting goes on.
- **macos, interface**: the same cards, lists, labels, buttons and spacing on every page (`tasks/complet/ui-review.md`); each
  correction mode plays what it does instead of describing it; Réglages in tabs, a menu of seven lines at most, lime main buttons and white quiet ones, French
  typography held by a test. 50 icons drawn for Souffle, no macOS symbol left; dropdowns of its own; the first-run page is one
  e-mail field.
- **server** (new, Rust and PostgreSQL): accounts, single-use tokens for the transcription, relay to Anthropic, daily limits,
  statistics, and the files to run it on a VPS with nightly backups (`server/deploy/README.md`). Never deployed yet. `server/bench/`:
  about 100 dictations a second held on a Mac.
- **deployment** (new): a run of GitHub Actions, approved by Mathis alone, puts the api, the back office and the site on the VPS. What a
  build hands over is never trusted: image rewritten, database roles apart, migrations played from git, 10 GB of disk of its own.
- **server, payments**: 8,99 € a month, 84,99 € a year, 199 € for life (100 places), on Stripe's pages, **test mode only**: a live key is
  refused, and opening real payments is a change of the code. Stopping, resuming, withdrawing within 14 days with the money followed
  until it arrives, acknowledgements by e-mail, a link to leave without the app, the yearly renewal announced.
- **server, what people write**: kept 12 months, 30 days at most for a dictation; a daily budget for the free part.
- **admin** (new, Astro): four pages over `/v1/admin`: today, what people wrote, people, speed and cost. Opened by a code sent to our addresses.
- **web** (new, Astro): the public site: home, three products, prices, « Pourquoi Souffle ? », a blog, the download page, the
  legal pages, `/resilier`, a film that starts without sound. Short scripts of its own, no cookie, no counter. Open to search engines.
- **design**: one canvas drawn from the real app, site and back office (`make canvas`).

### Tests
- Run: `apps/macos/scripts/test.sh` → 0, 901 tests; `swift build --build-system native -c release` → 0;
  `cargo test` → 0, 421 tests against PostgreSQL; `server/deploy/test.sh` → 216 checks; `server/deploy/test-coolify.sh`
  behind a real Traefik → 42.
- Run: the deployment against a real Docker, with builds that try to block it, to read or to keep something (`deploy/vps/test.sh`, 396 checks, on both
  ways Docker stores images; `test-image.sh`, 232; `test-guard.sh`, 54; `test-watch.sh`, 21).
- Run: the real server with the real ElevenLabs and Anthropic keys, on a Mac (2026-12-16): sign-in by code, then six dictations of one
  sentence, all right, 0.7 to 1.1 s after release; no dictated word and no key in its log. It found that ElevenLabs refuses a request
  that does not say its length (411), which the fake provider let pass: both fixed.
- Run: `bun run test` in `apps/web` and `apps/admin`; `apps/web/scripts/compare.sh`, 13 pages at 8 widths → nothing leaves the screen, no block
  changes height; `apps/web/deploy/test.sh` behind a real Traefik → all pass.
- Run: how the real Stripe, in test mode, shows refunds, failed refunds and lost disputes (2026-12-17).
- Not run: a whole purchase on the real Stripe, only on a fake one; the site on a real iPhone.
- Run: `make meeting-bench`, a fake meeting against a fake transcription server, 32 scenarios of cuts → all pass. 86 stops and
  silent captures at moments close to each other (`run.sh moments`) → all pass; 25 were red before the last corrections.
- Run: one hour with random cuts (62 of them) on 6d2bb4d, strict verdict, Mac awake throughout → pass: 53 s lost per side
  out of 59 minutes, all of it recorded as gaps, nothing doubled. The sound sent again covers 20 s, so a network cut costs
  something only past about 17 s; changing headphones costs the 2 s without sound. The bench refuses a run during which the Mac slept (two earlier ones were void).
- Run: the outages that last (`run.sh long`, 13 scenarios, up to 10 minutes) on 6d2bb4d → all pass. After it, only how long the Mac
  is kept awake changed (71fde85).
- Run: `apps/macos/scripts/meeting-claude/run.sh`, a made-up meeting with traps, read by a person: the compte rendu keeps
  every note, corrects a wrong figure from what was said and ignores an order given by a participant. Three recordings,
  facts written by hand before any model was asked, 3 runs each (`docs/research/meeting-models.md`): Sonnet 126 of 129, Opus 127, Haiku
  121 with 3 invented tasks. « Court » can leave out a small promise when many notes were taken.
- Run: 10 minutes of a real Meet (2026-12-14): 44 100 Hz, no gap.
- Run: the live correction bench (synthetic lines, Haiku): right lines 35/54 before, 154/162 after; damaged lines 15/54 before,
  1/162 after.
- Reviews in a fresh context: `tasks/complet/review.md`, `tasks/notetaker/review.md`, `tasks/meeting-window/review.md`,
  `tasks/web-fields/review.md`; the server's are kept out of this repository until it is online.
- Not reviewed: the fixes made after the last review of the meeting window, and the style pass (tests, bench and the 108
  rendered screens only), the styles of the compte rendu, the new dropdowns,
  the notes editor and the compte rendu by subjects (tests, bench, renders, and a simulated typing for the editor).
- Not run: the new dropdowns with a real mouse and VoiceOver, an answer streamed by the real Anthropic API, a call to its end on this build, the new window over a real call, the server on a real VPS, a dictation from the app itself through the server, most of the live round.

### Rollout
Nothing special on the Mac: live correction and meetings stay off until they are turned on, and the account only shows
when a server address is set. The migrations of `souffle.db` only add tables and columns (format 7); an older app refuses the newer file, so copy it
first with `apps/macos/scripts/backup-database.sh`. The server and the site follow their own guides
(`server/deploy/COOLIFY.md`, `apps/web/deploy/README.md`).

### Rollback
Turn the feature off in Réglages, or revert the merge. Going back to an older app needs the copy of
`souffle.db`: it does not open format 7.

### Next
Before the first real payment: a purchase, a stop and a withdrawal in Stripe's test mode, the mediator's name in the terms, a dashboard refund that fails after
it was counted (branch `fix/refund-failed-later`, written, under review), and the live key allowed in the code. Before many people: ElevenLabs holds 15 to 45 live transcriptions at once depending on the plan, a meeting takes
two. Apple's developer account, to open the app without a warning. A French transcription engine and Windows are plans, not code.
