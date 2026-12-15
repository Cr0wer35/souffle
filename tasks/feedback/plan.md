---
validated: yes (Mathis, 2026-12-14, « le design que tu m'as fait me va très bien, je valide »)
branch: feature/souffle-complet
services: server, macos, admin
track: full
---

# feedback: people tell us what is wrong, Mathis sees it, and Souffle opens with the Mac

## Context
Souffle is about to have its first users. Today nothing lets them say « this does not work », and Mathis reads the server's
numbers with a command. Asked by Mathis on 2026-12-14: a small way to give feedback, a simple back office of three or four
screens (feedback, statistics, performance), and Souffle opening when the Mac starts. Paying after the trial, asked the same
day, belongs to `tasks/billing/plan.md`.

Mock-ups: section 16 of « Souffle, le design ».

## Decisions
- Feedback from the app, a back office of four screens at most (Mathis, 2026-12-14).
- Opening with the Mac is a setting, offered where people understand it best (Mathis, 2026-12-14).
- The back office lives at `admin.souffle.mathis-fumel.fr` (Mathis, 2026-12-14); it follows the domain the day it changes.
- The back office is made with Astro, like the public site (Mathis, 2026-12-14).

Accepted with the plan (Mathis, 2026-12-14):
- **Opening with the Mac is asked at the last step of the setup**, already on and in plain sight; pressing « Commencer »
  accepts it. Never in silence: the Mac App Store demands consent, and macOS tells the user anyway. Whoever has
  finished the setup finds it in Réglages › Avancé, off.
- **No dictated text leaves without being shown first.** A general feedback carries what the person wrote, their address and
  the versions of Souffle and macOS, all written on the sheet.
- **A wrong dictation can be reported from the history**: both texts are on the sheet before « Envoyer ». They are erased when
  Mathis marks it settled, after 30 days at most. It is the best material to improve French, hence worth the exception.
- **`apps/admin` is its own Astro app**, built apart from the public site so that nothing of it is ever published there; both
  share the colours, fonts and pieces of `packages/design`. It is built to plain files: no Node server in production.
- **The pages are empty shells; the numbers come from the Rust API**, through `/v1/admin` of the same address, so that the
  browser needs no permission to call another site. Signing in is the code by e-mail that already exists, for the addresses
  of `SOUFFLE_ADMIN_EMAILS`.
- **It reads, and settles feedback; it changes nobody's account.** Extending, offering or blocking stays in
  `server/deploy/support.sh`, which keeps a reason. Reconsidered if Mathis needs it often.
- Answering opens Mathis's own mail app: no mail system to build.
- **Feedback always goes to the server, never by a prepared e-mail** (Mathis, 2026-12-15: « je veux que ça passe par le backend
  et puis ça dans le back office, et puis moi de mon côté, sur ma boîte mail, je recevrai un mail »). The address is the account's, read from the database, never asked (Mathis, 2026-12-15). Without an account (own keys) it is sent without a session
  and without an address, 5 an hour per network; the back office shows it « sans compte ».
  The admins get one e-mail per feedback, never its text, up to 20 a day (Brevo's 300 are shared with sign-in). The sheet ends on
  « Bien reçu, merci. Nous revenons vers vous au plus vite. »
- Feedback is kept 12 months, and goes with the account when it is deleted.

## Hypotheses
- Registering the app itself as a login item needs no helper and no entitlement (Apple's pages mention neither) ; checked in phase 1, on the signed build — validated (Mathis, 2026-12-14)
- After the user turns it off in System Settings, registering again asks for their approval there (not documented); checked in phase 1 — validated (Mathis, 2026-12-14)
- Counting a person's dictations from `usage_events` is right enough, people with their own keys being invisible to us; checked in phase 4 — validated (Mathis, 2026-12-14)

## Phases

### Phase 1: Souffle is there when the Mac starts
Services: macos
Sensitive: no
Structure: `Sources/Souffle/System/LaunchAtLogin.swift`, the only file that talks to `SMAppService.mainApp`
Interfaces: `LaunchAtLogin.status` (`on`, `off`, `needsApproval`), `.set(_: Bool) throws`, `.openSystemSettings()`. The state is
read from macOS each time, never kept in our preferences: the user can change it in System Settings
- [x] The last step of the setup: a toggle next to « Commencer », on; registered on the press, not before
- [x] Réglages › Avancé: the same toggle, found by ⌘K with « démarrage »
- [x] Opened by the Mac, Souffle shows no window, unless the setup is not finished
States: waiting for approval → « macOS attend votre accord » and a button to the right page; refused → the toggle goes back
Verification: signed build in `/Applications`: « Commencer » → « Souffle » is in System Settings › General › Login Items; log out
and in → the menu bar icon is there, no window, the first dictation works; turned off in System Settings → the toggle is off.
Code done on 2026-12-14, screens rendered and looked at; the live part waits for Mathis (log out and in).

### Phase 2: « Votre avis » in the app, and Mathis gets it
Services: server, macos
Sensitive: yes
Structure: `server/src/feedback/` (`record.rs`, `routes.rs`), `server/src/email/` gains its message;
`apps/macos/Sources/Souffle/Feedback/` (model, sheet)
Interfaces: `POST /v1/feedback {kind: bug|idea|love, message, app_version, os_version}` → 201; migration `feedback` (id, account
`ON DELETE CASCADE`, kind, message, versions, settled_at, created_at)
- [x] Signed in only, 2,000 characters, 10 a day per account; the text is in no log
- [x] One e-mail a day at most to the admins, at the first feedback of the day, never its text
- [x] The sheet, from the side bar and the menu bar; dictating into it works. With one's own keys and no account: a mail is prepared
- [x] Purge after 12 months, in the nightly job
- [x] `docs/privacy-notice.md` says what is sent and how long it stays
States: sending → the button waits; offline or refused → the text stays, « Réessayer »; sent → « Merci, c'est noté. »
Verification: `cargo test` (limits, not signed in, deletion, nothing in logs); from the app, one feedback is in the table and one
e-mail arrives; a second one the same day sends no second e-mail.

### Phase 3: the back office, with the feedback and the day's numbers
Services: server, admin
Sensitive: yes
Structure: `apps/admin/` (Astro, static: one page per screen, `components/`, `lib/api.ts`, the only file that calls the API);
`server/src/admin/web_session.rs` (the cookie), `server/src/admin/feedback.rs`. After phase 1 of `tasks/site/plan.md`, which
brings Astro and the shared styles
Interfaces: on the admin host only: `POST /v1/admin/session` (the code) sets a cookie tied to that host, `HttpOnly`, `Secure`,
`SameSite=Strict`, 12 hours, which opens `/v1/admin` and nothing else; `DELETE /v1/admin/session`; `POST /v1/admin/link` (asks
for the code); `GET /v1/admin/feedback`, `POST /v1/admin/feedback/{id}/settle`; `GET /v1/admin/stats` gains `active_accounts`
and `budget_today`. Done on 2026-12-14, tried behind a real
Traefik (`server/deploy/test-coolify.sh`) with a browser: sign-in, wrong code, a message holding `<script>`, settling, leaving
- [x] `admin` in `.claude/socle.json`, its commands in the `Makefile` and in CI
- [x] Sign-in by code; same answer whether the address is an admin or not; every route refuses anyone else
- [x] A write asks for the cookie and for the admin address as origin
- [x] What a person wrote is shown as text, never as HTML; a strict content policy; `noindex`
- [x] « Aujourd'hui »: who dictates, new accounts, time dictated, cost, today's budget, feedback to read
- [x] « Retours »: the list, one message, settle, answer by one's own mail
- [x] `server/deploy/COOLIFY.md`: the address at OVH, its certificate, the files on it and `/v1/admin` towards the API
States: loading → the cards, empty, in place; session over → the sign-in page; API down → « Impossible de lire les chiffres. » and
« Réessayer »; no feedback → « Rien à lire. »
Verification: `cargo test` (no cookie, someone else's cookie, an admin removed from the list, a write from another site, the
cookie refused on `/v1/me`); in a browser against a local server, a message holding `<script>` shows as text, and the numbers equal
`GET /v1/admin/stats` for the same days.

### Phase 4: who uses it, and how fast it is
Services: server, admin
Sensitive: yes
Interfaces: `usage_events` gains `duration_ms`, nullable; `sessions.app_version` follows the app when it is updated; `GET /v1/admin/people`, `GET /v1/admin/performance`
- [x] « Personnes »: address, kind of account, last use, dictations and cost over 30 days, a search; nothing of what they said
- [x] « Performance »: half of the calls and 95 % of them are faster than…, failures by reason, versions in use
- [x] `docs/privacy-notice.md`: the publisher sees when and how much, never what
Verification: `cargo test` on made-up calls whose median and 95th percentile are known by hand; one real dictation shows its time (done on a fake provider; the real one waits for
the server).

### Phase 5: « Cette dictée est fausse »
Services: server, macos
Sensitive: yes
Interfaces: `POST /v1/feedback` gains `kind: dictation` with `heard`, `written`, `expected`; the Mac's history keeps `heard` beside the text (`souffle.db` version 7), erased with it
- [x] From a line of the history, both texts shown before « Envoyer »
- [x] Erased when settled, after 30 days at most; the notice says so
Verification: `cargo test`: settled → the texts are gone from the row; 31 days later → gone too; from the app, the report is
readable in « Retours » (the last step waits for the server).

### Phase 6: you answer a feedback from the back office
Asked by Mathis, 2026-12-15: no Mail app, the answer is typed and sent from « Retours ».
Services: server, admin, web
Sensitive: yes
Interfaces: `POST /v1/admin/feedback/{id}/reply {body}` (back office cookie and origin) → 201 `{id, body, sent_at}`; 404 unknown,
409 `no_address` without an account, 400 empty or over 5 000 characters, 429 when the day's e-mails are used up, 503 when the
mailer refuses; `GET /v1/admin/feedback` gains `replies` (oldest first); table `feedback_replies` (id, feedback_id, body,
sent_by, sent_at), gone with its feedback; optional `SOUFFLE_REPLY_TO`
- [x] The e-mail « Votre avis sur Souffle »: the answer, then what the person wrote quoted (a reported dictation never is), HTML
  escaped, Reply-To from `SOUFFLE_REPLY_TO` when set; counted in `SOUFFLE_MAILS_PER_DAY`
- [x] Kept only once the mailer accepted it; neither text in a log
- [x] « Retours »: the box replaces the `mailto` link (⌘↩ sends, « Envoi… », the text kept on failure), earlier answers under the
  feedback, « Sans compte : pas d’adresse pour répondre. » without an account
- [x] The privacy notice: our answers are kept with the feedback, as long as it is
Verification: `cargo test` (tests written first, red on the missing route: sent and kept, empty refused, unknown 404, without
account 409, not an admin refused, mailer down keeps nothing, no mail left keeps nothing, a dictation never quoted, gone with
the feedback and the account, Reply-To set or not, the body never in the logs); against the local stack, an answer sent from
the back office is printed by the console mailer with its Reply-To and is still under the feedback after a reload, at 1728,
1024 and 390 px.

## Out of scope
- Answering inside Souffle, public votes on ideas, screenshots attached: later, if people ask.
- Changing an account from the back office.
- Counting visits of the site.

## Rollback
Each phase can be taken back alone. The tables stay, unused; turning off opening with the Mac removes the login item.

## Open questions
None.
