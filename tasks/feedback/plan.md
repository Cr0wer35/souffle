---
validated: no
branch: feature/souffle-complet
services: server, macos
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

Proposed, accepted with the plan:
- **Opening with the Mac is asked at the last step of the setup**, already on and in plain sight; pressing « Commencer »
  accepts it. Never in silence: the Mac App Store demands consent, and macOS tells the user anyway. Whoever has
  finished the setup finds it in Réglages › Avancé, off.
- **No dictated text leaves without being shown first.** A general feedback carries what the person wrote, their address and
  the versions of Souffle and macOS, all written on the sheet.
- **A wrong dictation can be reported from the history**: both texts are on the sheet before « Envoyer ». They are erased when
  Mathis marks it settled, after 30 days at most. It is the best material to improve French, hence worth the exception.
- **The back office is drawn by the server itself**, plain HTML without a script: the same program as the API, which answers
  these pages on the admin address only, and nothing of `/v1` there. Signing in is the code by e-mail that already exists, for the addresses of `SOUFFLE_ADMIN_EMAILS`.
- **It reads, and settles feedback; it changes nobody's account.** Extending, offering or blocking stays in
  `server/deploy/support.sh`, which keeps a reason. Reconsidered if Mathis needs it often.
- Answering opens Mathis's own mail app: no mail system to build.
- Feedback is kept 12 months, and goes with the account when it is deleted.

## Hypotheses
- Registering the app itself as a login item needs no helper and no entitlement (Apple's pages mention neither) — to validate (phase 1, on the signed build)
- After the user turns it off in System Settings, registering again asks for their approval there (not documented) — to validate (phase 1)
- Counting a person's dictations from `usage_events` is right enough, people with their own keys being invisible to us — to validate (phase 4)

## Phases

### Phase 1: Souffle is there when the Mac starts
Services: macos
Sensitive: no
Structure: `Sources/Souffle/System/LaunchAtLogin.swift`, the only file that talks to `SMAppService.mainApp`
Interfaces: `LaunchAtLogin.status` (`on`, `off`, `needsApproval`), `.set(_: Bool) throws`, `.openSystemSettings()`. The state is
read from macOS each time, never kept in our preferences: the user can change it in System Settings
- [ ] The last step of the setup: a toggle next to « Commencer », on; registered on the press, not before
- [ ] Réglages › Avancé: the same toggle, found by ⌘K with « démarrage »
- [ ] Opened by the Mac, Souffle shows no window, unless the setup is not finished
States: waiting for approval → « macOS attend votre accord » and a button to the right page; refused → the toggle goes back
Verification: signed build in `/Applications`: « Commencer » → « Souffle » is in System Settings › General › Login Items; log out
and in → the menu bar icon is there, no window, the first dictation works; turned off in System Settings → the toggle is off.

### Phase 2: « Votre avis » in the app, and Mathis gets it
Services: server, macos
Sensitive: yes
Structure: `server/src/feedback/` (`record.rs`, `routes.rs`), `server/src/email/` gains its message;
`apps/macos/Sources/Souffle/Feedback/` (model, sheet)
Interfaces: `POST /v1/feedback {kind: bug|idea|love, message, app_version, os_version}` → 201; migration `feedback` (id, account
`ON DELETE CASCADE`, kind, message, versions, settled_at, created_at)
- [ ] Signed in only, 2,000 characters, 10 a day per account; the text is in no log
- [ ] One e-mail a day at most to the admins: how many, never the text
- [ ] The sheet, from the side bar and the menu bar; dictating into it works. With one's own keys and no account: a mail is prepared
- [ ] Purge after 12 months, in the nightly job
- [ ] `docs/privacy-notice.md` says what is sent and how long it stays
States: sending → the button waits; offline or refused → the text stays, « Réessayer »; sent → « Merci, c'est noté. »
Verification: `cargo test` (limits, not signed in, deletion, nothing in logs); from the app, one feedback is in the table and one
e-mail arrives; a second one the same day sends no second e-mail.

### Phase 3: the back office, with the feedback and the day's numbers
Services: server
Sensitive: yes
Structure: `server/src/admin/pages/` (one file per screen, `layout.rs`, `chart.rs` in SVG), `server/src/admin/web_session.rs`
Interfaces: on the host `SOUFFLE_ADMIN_HOST`: `GET /`, `/feedback`, `POST /feedback/{id}/settle`, `/sign-in`. The cookie is tied to
that host, `HttpOnly`, `Secure`, `SameSite=Strict`, 12 hours, and opens nothing under `/v1`
- [ ] The pages answer on the admin host only, `/v1` on the API host only; host empty in the configuration → no back office
- [ ] `server/deploy/COOLIFY.md`: the address at OVH and its certificate
- [ ] Sign-in by code; same answer whether the address is an admin or not; every page refuses anyone else
- [ ] Everything written by a person is escaped; a strict content policy, no script
- [ ] « Aujourd'hui »: who dictates, new accounts, time dictated, cost, today's budget, feedback to read
- [ ] « Retours »: the list, one message, settle, answer by one's own mail
States: no feedback → « Rien à lire. »; no activity → zeros, never an empty chart
Verification: `cargo test` (no cookie, someone else's cookie, an admin removed from the list, a POST from another site, an admin page asked on the API
host, a message
holding `<script>`); the numbers equal `GET /v1/admin/stats` for the same days.

### Phase 4: who uses it, and how fast it is
Services: server
Sensitive: yes
Interfaces: `usage_events` gains `duration_ms` and `app_version`, nullable; `GET /people`, `/performance` on the admin host
- [ ] « Personnes »: address, kind of account, last use, dictations and cost over 30 days, a search; nothing of what they said
- [ ] « Performance »: half of the calls and 95 % of them are faster than…, failures by reason, versions in use
- [ ] `docs/privacy-notice.md`: the publisher sees when and how much, never what
Verification: `cargo test` on made-up calls whose median and 95th percentile are known by hand; one real dictation shows its time.

### Phase 5: « Cette dictée est fausse »
Services: server, macos
Sensitive: yes
Interfaces: `POST /v1/feedback` gains `kind: dictation` with `heard`, `written`, `expected`
- [ ] From a line of the history, both texts shown before « Envoyer »
- [ ] Erased when settled, after 30 days at most; the notice says so
Verification: `cargo test`: settled → the texts are gone from the row; 31 days later → gone too; from the app, the report is
readable in « Retours ».

## Out of scope
- Answering inside Souffle, public votes on ideas, screenshots attached: later, if people ask.
- Changing an account from the back office.
- Counting visits of the site.

## Rollback
Each phase can be taken back alone. The tables stay, unused; turning off opening with the Mac removes the login item.

## Open questions
None: the proposals above are accepted or refused with the plan.
