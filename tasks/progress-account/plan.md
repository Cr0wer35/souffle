---
validated: no
track: full
branch: feature/progress-account
services: server, macos, web
---

# progress-account: your words, streak and badges follow your account

## Context
Progress lives in one file on the Mac (`~/Library/Application Support/Souffle/progress.json`, `ProgressStore`): a new Mac, or an erased
one, starts from zero. Mathis asked on 2026-12-17 whether it is kept on the server too; it is not. The history of dictations, the meetings
and the notes stay on the Mac: they are text, and this plan never touches them.

## Decisions
None yet: everything below is proposed by Claude and waits for Mathis.

## Proposed design
- **What is sent: numbers and dates only.** Words, dictations, active days, words and dictations of each day (one year), by kind of app, the
  badges with their date, and *how many* different apps. Never a text, never the name of an app.
- **One row per account and per Mac**, the whole of what that Mac counted, replaced at each send. What is shown is the sum of the rows, so two
  Macs add up, sending twice counts once, and no merge can lose a word.
- **Each install draws a random number** (`install`), kept beside `progress.json`. An erased Mac draws a new one: its old row stays with the
  account, and its progress comes back at the next sign-in.
- **Never in the way of a dictation.** Sent after sign-in, at launch, then at most once an hour when something changed, and at quit within the
  time the app already takes. No network, no message: it leaves later.
- **« Remettre à zéro » erases it everywhere**, on the server first; without network, it says so and erases nothing.
- **Deleting the account erases it**, with the rest (`ON DELETE CASCADE`).

## Hypotheses
- A year of days for one Mac fits in 32 KB of JSON; measured in phase 1 — to validate
- A Mac set up from another by Apple's migration assistant carries the same `install`: both would write the same row. Proposed: the row keeps
  the one with the most dictations, the other Mac draws a new number at the refusal — to validate

## Phases

### Phase 1: the server keeps the progress of an account
Services: server, web
Sensitive: yes
Structure: `src/progress/` (`record.rs`: the table and the sum; `routes.rs`); `usage` and `billing` do not know it.
Interfaces: `PUT /v1/me/progress/{install}` `{words, dictations, days: {"2026-12-17": [words, dictations]}, older_days, styles, badges, apps}`
→ `{others: …}`, the sum of the other Macs of the account, in the same shape; `DELETE /v1/me/progress` → 204.
- [ ] Table `progress (account_id, install, counts jsonb, updated_at)`, `ON DELETE CASCADE`, a size limit, at most 10 installs an account
- [ ] The two routes, signed in; a wrong shape, a negative number, a day in the future or an unknown badge is refused
- [ ] Tests first: an account never reads nor erases another's; sent twice counts once; two Macs add up; gone with the account
- [ ] `confidentialite.md`: « Ce que garde notre serveur », « Ce qui reste sur votre Mac », « Quand vous supprimez votre compte »
Verification: `cargo test` passes, these cases included; `bun --bun run test` in `apps/web`.

### Phase 2: the app sends it, and finds it back
Services: macos
Sensitive: no
Structure: `SouffleCore/Progress/ProgressSum` (pure: this Mac plus the others); `Souffle/Progress/ProgressSync` (when to send);
`ProgressStore` shows the sum and stays the only writer of the file.
Interfaces: none beyond phase 1's.
- [ ] The sum: streak over the days of all the Macs, level on all the words, each badge at its first date, nothing celebrated twice
- [ ] `ProgressSync`: after sign-in, at launch, hourly, at quit; nothing while signed out, nothing for another account after a change
- [ ] « Confidentialité »: the line on progress, and « Remettre à zéro » everywhere
- [ ] `PrivacyPane` and the page Progression say where it is kept, in one line
States: never sent, up to date, waiting for the network, erased.
Verification: `./scripts/test.sh` passes; live: `progress.json` put aside, Souffle reopened and signed in → words, streak and badges are back.
Out of scope: the history, the meetings, the settings and the dictionary.

## Out of scope
A ranking between people; anything shown to others; reading these numbers in the back office.

## Rollback
The app without the sync keeps its file and works as before. The table can stay, unread.

## Open questions
- The streak and the badges of several Macs added up, rather than one Mac at a time? Recommended: added up.
- Someone who signs in with another address on the same Mac: does this Mac's progress follow? Recommended: yes, only if it has never been sent to
  an account; otherwise the new account starts with its own.
- The personal dictionary has the same problem (a new Mac starts empty) but holds words of the person. Recommended: not here, its own plan.
