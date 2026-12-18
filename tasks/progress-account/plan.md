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
  - **A Mac copied to another** (migration assistant, Time Machine) carries its batches with it. Beside the file, the Mac keeps a
    hash of its hardware number (IOPlatformUUID, never sent). At launch, another number means a copy: the copy keeps every batch with
    its id (the server counts an id once, whichever Mac sends it first) and seals its open batches, so its own dictations go in new
    ones; nothing unsent is dropped (fix of 2026-12-18, after the review). What can be lost: dictations the original Mac adds to the
    batch that was open at the copy, when the copy sends that batch first (its id is already counted).
  - **« Remettre à zéro »** raises the account's reset number and empties its total. A batch made before it is refused with that
    number, and the Mac that sent it empties its own. The reset carries an id drawn by the Mac and kept until the server answers: the
    same id again erases nothing more, any other id erases, even from a Mac that had not heard of a reset made since (fix of
    2026-12-18). Without network, the Mac empties at once and erases on the server at the next connection, before sending anything;
    signed in before the account is known, « Remettre à zéro » is disabled until the first total names it (Claude, 2026-12-18,
    after three failed fixes, see « Tried and failed »). A session closed before its total keeps its dictations as a batch of their
    own, never merged into another (fourth fix pass).
  - **At most 200 new batches a day per account**; past that, 429 `rate_limited`, and the Mac keeps everything for its next send. A
    batch already received is never refused (fix of 2026-12-18).
  - **Badges, level and goal are reached on the total** (this Mac's open batch added to the last total received). The total is kept on
    the Mac, so a launch without network does not drop the streak.
  - **Apps**: the Mac sends `sha256(salt ‖ name)` (salt drawn per account, given by the server, the same on every Mac), never a name.
    The server keeps `HMAC-SHA256(history key, "progress-app:" ‖ account ‖ that hash)`: the key stays out of the database, so a dump
    holding the salt cannot name the apps by hashing a list of names (fix of 2026-12-18). It counts different apps across Macs; signed
    in, « Tour du Mac » reads that count only, so a badge may come after the next sync.
  - **Days are always Gregorian**, in the Mac's time zone, whatever calendar the Region settings choose (fix of 2026-12-18).
  - **The ledger has a file of its own**, `progress-ledger.json`. `progress.json` is read once to migrate and never written again, so an
    older app still reads it intact; « Remettre à zéro » deletes it. With neither file, the progress is seeded from the history as its
    own batch, dropped if the first account read already holds dictations (fix of 2026-12-18).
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
- `DELETE /v1/me/progress` `{id}` (drawn by the Mac at the reset, the same on each retry) → 200 `{epoch}` (the account's after it):
  empties the total and raises the epoch, unless `id` is the account's last reset.
- More than 200 new batches in 24 hours → 429 `rate_limited`; a batch already received still gets 200.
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
      progress as staying on the Mac only. Words validated by Mathis on 2026-12-18.
Verification: `cargo test` passes, these cases included; `cargo clippy --all-targets -- -D warnings`; `bun --bun run test` in `apps/web`.

### Phase 2: the app sends it, and finds it back
Services: macos
Sensitive: yes
Structure: `SouffleCore/Progress/ProgressTotal.swift` (the total as received, `Codable`); `SouffleCore/Progress/ProgressBatch.swift`
(what happened since the last send, with its id); `SouffleCore/Progress/ProgressView` merges total and batch for the screens, the
streak, the level and the badges (pure); `Souffle/Progress/ProgressSync.swift` (when to send, the reset, the account change, the copy
check); `ProgressStore` is the only writer of `progress-ledger.json` (the total, the batches, the account they belong to, the epoch,
the hardware hash), and reads `progress.json` once to migrate.
Interfaces: phase 1's; `Account` unchanged (the account id comes with the total).
- [x] Reading an existing `progress.json`: everything in it becomes the first batch, for the first account signed in (tests first)
- [x] The merge: streak over the days of the total and of the batch, level on all the words, a badge reached on the total is earned
      once and celebrated once, `Tour du Mac` on the count of apps of the total plus the new ones (tests first)
- [x] `ProgressSync`: after sign-in, at launch, at most hourly; nothing while signed out; another account signed in → the batch of the
      first is kept aside for it, the screens show the new account's total
- [x] The copy check (hardware hash), the reset everywhere and without network, the 409 (tests first for the decisions, with the clock,
      the hardware number and the answers given)
- [x] « Confidentialité » in the app and the page Progression: where it is kept, in one line
States: never sent, up to date, waiting for the network, erase pending. What is rendered: signed out and never sent, « Votre progression
reste sur ce Mac » ; signed in or already sent, « Votre progression est gardée avec votre compte » ; erase pending, « Remise à zéro en
attente : elle s’appliquera à votre compte dès que Souffle pourra joindre le serveur. » (Confidentialité and the foot of Progression).
Verification: `./scripts/test.sh` passes; with a test build on a scratch account against the local server: dictate, quit, put
`progress-ledger.json` (and `progress.json`) aside, reopen and sign in → words, streak and badges are back; « Remettre à zéro » on one copy → the other copy is empty
after its next send.
Out of scope: the history, the meetings, the settings and the dictionary.

## Tried and failed
- Account deletion, attempt 1 (second review, 2026-12-18): nothing done on deletion; the ledger stayed owned by the deleted account.
- Account deletion, attempt 2 (`ce96455`): `accountDeleted()` wiped the ledger after `forgetSession()` had already merged the
  newcomers, so it could not tell whether the deleted account was the owner; deleting an account whose total was never read wiped
  another account's batches, its pending erase and `progress.json` (third review, critical). Retry only with the deletion called
  before the session is forgotten and a wipe limited to an owner known to be that account.
- Reset before the account is known (`eraseOnArrival`), attempts 1 to 3 (second to fourth review): dropped at the next sign-in,
  then at sign-out, then overwritten by a second reset; each fix opened another path where an owed erase never reached the server.
  Redo: no reset while signed in and the account not yet named; « Remettre à zéro » waits for the first total (button disabled, no
  new words). An existing pending erase is never cleared by a new reset; it is replaced by the new id, which erases as well.
- Lesson: these were sequence bugs the unit tests could not see; the third attempt comes with a table of event sequences and
  invariants.

## Known limits
- An account deleted from another Mac: this Mac only sees its session refused (401), keeps its batches aside for that account and
  never erases them (third review, finding 2; a distinct server code would be a new interface, left for later).
- An account deleted on this Mac before its first total was read (the read failed, then « Supprimer mon compte »): the Mac cannot
  tell it was its own account, so its progress stays owned by it, as in the case above (third fix pass; same later fix: the
  server names the deleted account). Default taken by Claude on 2026-12-18, to confirm by Mathis. An erase it owed shows « en attente » until another
  account signs in.

- The server remembers only the last reset id of an account: a reset whose answer was lost, retried after another reset (another
  Mac, or a copy of this one), erases a second time what was sent in between (fifth review, finding 1; first seen by the second
  server review). Rare: two resets on two Macs around a lost answer. Later fix: keep every applied id with its epoch.

## Out of scope
A ranking between people; anything shown to others; reading these numbers in the back office.

## Rollback
The app without the sync keeps its file and works as before. The tables can stay, unread.

## Open questions
None.
