---
validated: yes (Mathis, 2026-12-18)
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
- Numbers and dates only leave the Mac: words, dictations, the words and dictations of each day, by kind of app, the badges with their
  date. Never a text, never the name of an app (Mathis, 2026-12-18, with the plan).
- The progress of several Macs adds up: one total per account (Mathis, 2026-12-18).
- Signing in with another address on the same Mac: this Mac's progress goes to the new account only if it was never sent to an account;
  otherwise the new account shows its own (Mathis, 2026-12-18).
- The personal dictionary is not in this plan: it holds the person's words and gets its own (Mathis, 2026-12-18).
- **Mechanics, revised after the architect's review of 2026-12-18 (Claude, told to Mathis).** The first draft kept one row per Mac and
  summed the rows: a Mac copied by the migration assistant counted twice, a reset was undone by the other Mac within the hour, and two
  accounts on one Mac mixed their rows. Instead:
  - **The server keeps one total per account.** A Mac sends only what happened since its last send, as a batch with a random id drawn
    when the batch opens: a batch sent twice counts once. Each send closes the batch.
  - **A Mac copied to another** (migration assistant, Time Machine) carries the open batch with it. Beside the file, the Mac keeps a
    hash of its hardware number (IOPlatformUUID, never sent). At launch, another number means a copy: the batch carried over is dropped,
    since the Mac it came from sends it. What can be lost: at most the dictations of the last hour on a Mac that never comes back.
  - **« Remettre à zéro »** raises the account's reset number and empties its total. A batch made before it is refused with that
    number, and the Mac that sent it empties its own. Without network, the Mac empties at once and erases on the server at the next
    connection, before sending anything.
  - **Badges, level and goal are reached on the total** (this Mac's open batch added to the last total received). The total is kept on
    the Mac, so a launch without network does not drop the streak.
  - **Apps**: the server keeps a hash per app (salt drawn per account, given by the server, the same on every Mac), never a name, to
    count different apps across Macs (badge « Tour du Mac »).
  - **No send at quit**: `applicationWillTerminate` does no network today. Sent after sign-in, at launch, then at most once an hour
    when something changed.
  - **New badges or kinds of app** the server does not know yet are kept and added up, not refused: a new app version never has its
    sync refused because the server was deployed later.

## Hypotheses
None open. The migration assistant copying `Application Support` is not relied on: the hardware check costs nothing if it does not.

## Phases

### Phase 1: the server keeps the progress of an account
Services: server, web
Sensitive: yes
Structure: `src/progress/` (`mod.rs`: state; `record.rs`: the tables, adding a batch, the total, the reset; `shape.rs`: what a batch may
hold, checked before any write; `routes.rs`). `usage`, `billing` and `auth` do not know it; it depends on `auth` (who is signed in).
Interfaces:
- `GET /v1/me/progress` → `Total` `{account, epoch, salt, words, dictations, days: {"2026-12-17": [words, dictations]}, older_days:
  [["2025-01-03", 12]], styles: {"mail": [words, dictations]}, apps, badges: {"first-breath": "<date>"}}`; `days` holds the last 371
  days, `older_days` the earlier active days as runs `[first day, length]`, `apps` a count.
- `POST /v1/me/progress/batches` `{id, epoch, words, dictations, days, styles, apps: [hash], badges}` → 200 `Total`; 409
  `{code: "progress_reset", message, epoch}` (the API's one error shape) when the epoch is not the account's; a batch already received
  → 200 with the total, nothing added. An app, badge or kind of app past the account's limit is left out; the rest of the batch counts,
  so a Mac never sends the same batch forever. A body that breaks a rule is a 400 `invalid_request`: a bug, never retried.
- `DELETE /v1/me/progress` `{epoch}` → 200 `{epoch}` (the new one): empties the total, raises the epoch.
- 401 without a session, as the other `/v1/me` routes. Body at most 64 KB.
- [x] Tables (one migration): `progress_accounts (account_id PK, epoch, salt, words, dictations)`, `progress_days`, `progress_styles`,
      `progress_apps`, `progress_badges`, `progress_batches (account_id, id, received_at)`; all `ON DELETE CASCADE` on the account;
      bounded: a day is a date, counts are non-negative, at most 1 000 apps, 100 badges, 50 styles per account, keys `^[a-z0-9-]{1,40}$`
- [x] `shape.rs`: a batch refused when a count is negative or too large, a day is later than UTC today + 2 or before 2020, more than
      400 days, an app hash is not 64 hex characters, a key does not match; tests first
- [x] `record.rs`: add a batch in one transaction (account locked, batch id unique), the total, the reset; batch ids forgotten after
      90 days by the existing nightly purge
- [x] Tests first: an account never reads, adds to nor erases another's; a batch sent twice counts once; two Macs add up; a batch of an
      older epoch is refused with the new one; badges keep their first date; gone with the account (`progress_*` added to
      `nothing_that_names_the_person_is_kept`)
- [x] `confidentialite.md`: what the server keeps of the progress, « si vous êtes connecté », how to erase it; line 72 no longer lists the
      progress as staying on the Mac only. The exact words go to Mathis before the PR is merged.
Verification: `cargo test` passes, these cases included; `cargo clippy --all-targets -- -D warnings`; `bun --bun run test` in `apps/web`.

### Phase 2: the app sends it, and finds it back
Services: macos
Sensitive: yes
Structure: `SouffleCore/Progress/ProgressTotal.swift` (the total as received, `Codable`); `SouffleCore/Progress/ProgressBatch.swift`
(what happened since the last send, with its id); `SouffleCore/Progress/ProgressView` merges total and batch for the screens, the
streak, the level and the badges (pure); `Souffle/Progress/ProgressSync.swift` (when to send, the reset, the account change, the copy
check); `ProgressStore` stays the only writer of `progress.json`, which gains the total, the batch, the account it belongs to, the epoch
and the hardware hash.
Interfaces: phase 1's; `Account` unchanged (the account id comes with the total).
- [x] Reading an existing `progress.json`: everything in it becomes the first batch, for the first account signed in (tests first)
- [x] The merge: streak over the days of the total and of the batch, level on all the words, a badge reached on the total is earned
      once and celebrated once, `Tour du Mac` on the count of apps of the total plus the new ones (tests first)
- [x] `ProgressSync`: after sign-in, at launch, at most hourly; nothing while signed out; another account signed in → the batch of the
      first is kept aside for it, the screens show the new account's total
- [ ] The copy check (hardware hash), the reset everywhere and without network, the 409 (tests first for the decisions, with the clock,
      the hardware number and the answers given)
- [ ] « Confidentialité » in the app and the page Progression: where it is kept, in one line
States: never sent, up to date, waiting for the network, erased.
Verification: `./scripts/test.sh` passes; with a test build on a scratch account against the local server: dictate, quit, put
`progress.json` aside, reopen and sign in → words, streak and badges are back; « Remettre à zéro » on one copy → the other copy is empty
after its next send.
Out of scope: the history, the meetings, the settings and the dictionary.

## Out of scope
A ranking between people; anything shown to others; reading these numbers in the back office.

## Rollback
The app without the sync keeps its file and works as before. The tables can stay, unread.

## Open questions
None.
