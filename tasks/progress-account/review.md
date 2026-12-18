# Review: progress-account

## Review of 2026-12-18

Two reviewers in fresh contexts (Opus): one on `apps/api` with `apps/web`, one on `apps/macos`. Each returned `ship: no`.

### critical
- `apps/web/src/content/legal/confidentialite.md:35` with `apps/api/src/progress/record.rs` — the page says the apps are kept « sous une
  forme qui ne dit pas lesquelles », but the server stores `sha256(salt ‖ app name)` beside the salt: a dump names every app by hashing a
  list of Mac app names. Fix in code, not in the validated words: the server keys each hash with a secret kept outside the database
  (`HistoryKey`, as the address fingerprint), domain-separated.
- `apps/macos/Sources/SouffleCore/Progress/ProgressLedger.swift:182` — the copy check drops every batch of a copied file, including
  progress never sent anywhere: lost for good when the old Mac never syncs. Fix: a copy keeps its batches with their ids (the server counts
  an id once) and only seals the open batch.

### major
- `apps/api/src/progress/record.rs:80` — a reset from a Mac with an old epoch erases nothing, silently. Fix: `DELETE` carries a reset id;
  the same id again erases nothing more, any other id erases.
- `apps/api/src/progress/routes.rs:18` — no limit on batches per account: rows without bound. Fix: at most 200 batches a day per account,
  then 429 `rate_limited`, which the Mac keeps and retries later.
- `apps/macos/Sources/Souffle/Progress/ProgressSync.swift:56` — sync waits for the UI phase `.signedIn`; an offline launch leaves it
  `.unreachable` for the whole session. Fix: sync on the session, and retry the account read on the timer.
- `apps/macos/Sources/SouffleCore/Progress/ProgressView.swift:38` — « Tour du Mac » counts an app already sent by another Mac again.
  Fix: signed in, the badge reads the total's count only.
- `apps/macos/Sources/SouffleCore/Progress/DayKey.swift:10` — days from a non-Gregorian calendar are refused by the server and the batch
  dropped. Fix: days always in the Gregorian calendar, in the Mac's time zone.
- `apps/macos/Sources/Souffle/Progress/ProgressStore.swift:34` — a missing file re-seeds from the history and counts it again at
  sign-in; an older app cannot read the new file and overwrites it. Fix: the ledger lives in a new file, `progress.json` is only read
  once to migrate; a batch seeded from the history is dropped when the account already holds progress.
- Phase 2 `States:` — an erase waiting for the network is not shown. Fix: one line in that state.

### minor
- `apps/api/src/progress/record.rs:2` — the comment on locks overstates; `apps/api/src/http/tests/progress.rs` — no test for the caps
  on styles and badges; `apps/api/src/progress/shape.rs:13` — `DAY_FORMAT` duplicated from `admin/stats.rs`.
- `ProgressLedger.swift:117` — a read between a counted batch and its resend shows it twice for up to an hour (accepted, documented).
- `ProgressLedger.swift:63` — a newcomer batch of B goes to C after a failed read and a change of account.
- `ProgressLedger.swift:163` and `PrivacyPane.swift:68` — a reset signed in before the first read does not erase the account.
- `DictationPipeline.swift:63` — `progress.record` runs before the check mark, heavier now.
- `SouffleAPIError.swift:142` — strings never shown, kept for exhaustive switches (accepted).

### UNVERIFIED
- Nothing was run by the reviewers (the suite runs once at ship); the live check against a local server is still to do.

Max severity: critical
VERDICT: ship: no
Ship allowed: no

## Fixes of 2026-12-18

| Finding | Fix | Commit |
|---|---|---|
| critical: app hashes readable with the salt | kept as `HMAC-SHA256(HistoryKey, "progress-app:" ‖ account ‖ hash)` | `7c95c7c` |
| critical: a copy drops unsent batches | the copy keeps its batches and ids, seals the open ones | `a43a605` |
| major: a reset from an old epoch erases nothing | `DELETE {id}`, `last_reset_id`; the Mac holds the id until answered | `7c95c7c`, `a43a605` |
| major: no bound on batches | 200 new batches a day, then 429; the Mac keeps them | `7c95c7c`, `a43a605` |
| major: sync waits for `.signedIn` | sync on the session; the timer reads the total again until read | `a43a605` |
| major: « Tour du Mac » counts twice | signed in, the total's count only | `0801782` |
| major: non-Gregorian days | `DayKey` always Gregorian in the calendar's time zone | `0801782` |
| major: re-seed, older app overwriting | `progress-ledger.json`; `progress.json` read once; history batch dropped if the account holds dictations | `a43a605` |
| major: erase waiting not shown | one line in Confidentialité and Progression | `a43a605` |
| minor: lock comment, caps tests | comment says what takes the lock; tests for 50 styles, 100 badges | `7c95c7c` |
| minor: `DAY_FORMAT` duplicated | left: no neutral module for such helpers in `src/` | none |
| minor: newcomer batch of B goes to C | never to another session's account: dropped (a few dictations at most) | `a43a605`, next |
| (Claude) the pending-erase line, signed out | says it applies at the next sign-in | next |
| minor: reset signed in before the first read | erases the account the next total names | `a43a605` |
| minor: `progress.record` before the check mark | counted after the check mark, next main-thread turn | `da0e299` |

## Review of 2026-12-18, second pass

Server and web: `ship: yes` (minors: comments fixed in `434dada`; one reset id remembered, a 90-day id memory: accepted, both in the
plan's terms; `DAY_FORMAT` duplicated: left). macOS: `ship: no`; every finding of the first pass confirmed closed.

### critical
- `apps/macos/Sources/SouffleCore/Progress/ProgressBatch.swift:30` — old `progress.json` days were written in the Region's calendar; a
  non-Gregorian one (Buddhist, Japanese…) gives years the server refuses, and the 400 drops the whole first batch.

### major
- `apps/macos/Sources/Souffle/Account/AccountModel.swift:255` — deleting the account leaves the ledger owned by it: the screens keep
  saying it is kept with the account, and a pending erase waits for ever.

### minor
- `ProgressLedger.swift:93` — dictations made signed out after a failed first read are dropped at the next sign-in.
- `ProgressPane.swift:76`, `:79` — interface words beyond the validated ones: to Mathis.
- `ProgressStore.swift:77` — comment on downgrade overstates.
- A Mac copied before this version sends its old file twice (two random ids).
- 90-day id memory against an old Time Machine restore (accepted).
- `ProgressLedger.swift:192` — the answer of one reset clears another's pending id.

Max severity: critical
VERDICT: ship: no
Ship allowed: no

## Fixes of the second pass

| Finding | Fix | Commit |
|---|---|---|
| critical: old days in another calendar | each old day rebuilt at noon in the Mac's calendar (current era for the Japanese one), taken in Gregorian; a day that does not convert is dropped alone | `990da79` |
| critical (same): one bad entry drops the batch | the body leaves out days and badges outside 2020-01-01 … UTC today + 2 and keys the server refuses; the count is logged; the drop on a 400 stays | `df996d5` |
| major: account deleted, ledger still owned by it | `accountDeleted()`: back to never sent, no batch, total nor erase; `progress.json` removed as at a reset; wired by `onAccountDeleted` | `ce96455` |
| minor: newcomers of a signed-out session dropped | merged into this Mac's open batch when the session is forgotten (`onSessionClosed`), and when a session is replaced | `c6abfcb` |
| minor: Mac copied before this version sends the old file twice | first batch id from the file's sha256 (v5-like UUID); later parts from that id and their place | `a2fc9de` |
| minor: one reset's answer clears another's id | `erased(id:epoch:)`: another id changes nothing | `164e571` |
| minor: downgrade comment overstates | says an older version still re-seeds from the history | `0c3cbcc` |
| minor: interface words beyond the validated ones | to Mathis, unchanged | none |
| minor: 90-day id memory | accepted | none |
| (Claude) after a deletion, progress kept aside for an earlier account is stranded when it signs in again, lost at the next switch | to decide | none |

### After the second fix pass (Claude, 2026-12-18)
- The open blocker of the pass (an account's batches kept aside, then another account deleted: they stayed aside) is fixed: signing in
  to that account takes them back, and what was dictated since goes with it in batches of its own (test `asideAfterADeletion`).
- The five interface sentences were validated by Mathis on 2026-12-18 (« oui »), with « des nombres et des dates, jamais un texte ».

## Review of 2026-12-18, third pass (macOS, `a05aedd..HEAD`)

Every second-pass finding is closed. New ones:

### critical
- `ProgressLedger.swift:256` — `accountDeleted()` runs after `forgetSession()` merged the newcomers: deleting an account whose
  total was never read wipes another account's batches, its pending erase and `progress.json`.

### major
- `AccountModel.swift:110`, `:213` — an account deleted from another Mac is only a refused session here (accepted: plan, « Known limits »).
- `ProgressLedger.swift:100` — a reset made before the first total, then a sign-out: the line promises it for the next sign-in,
  which drops it.

### minor
- `ProgressLedger.swift:109` — a copied Mac merges the sealed copied newcomers into its open batch: counted twice.
- `ProgressBatch.swift:130`, `:95`; `ProgressLedger.swift:45`, `:98` — comments that overstate (wrong clock, left-out entries,
  legacy ids, newcomers).

Max severity: critical
VERDICT: ship: no
Ship allowed: no

## Fixes of the third pass

| Finding | Fix | Commit |
|---|---|---|
| critical: deleting an account whose total was never read wiped another account's batches, its erase and `progress.json` | `AccountModel.deleteAccount` tells the progress before `forgetSession()`; `ProgressLedger.accountDeleted() -> Bool` wipes `held` and `owner` only when the session's account is known (`sessionAccountKnown`, shared with `eraseEverywhere`), otherwise drops only the newcomers and the erase on arrival; `ProgressStore` removes `progress.json` and the celebrations only on `true` | `1548bfc` |
| major: a reset before the first total, then a sign-out, promised for the next sign-in | `sessionClosed()` forgets the erase on arrival; `erasePending` and the line follow from state, no string changed | `21c4d29` |
| major: an account deleted from another Mac | accepted: plan, « Known limits » | none |
| minor: a copied Mac merged its sealed newcomers into its open batch | at `sessionClosed()`, sealed newcomers keep their id in `held.sealed`; only the last is merged | `2ce3289` |
| minor: comments that overstate (bounds and clock, left-out entries, legacy ids, replaced sessions) | rewritten | `cf0192a` |
| (plan, « Tried and failed ») a table of event sequences | `ProgressSequenceTests`: 16,148 sequences (up to 5 events, 4 starting states) against a fake server; on the code before this pass it found the critical and the major above | `004846b` |
| (table) an account deleted on this Mac before its total named it, when it was this Mac's own account | not fixed: the Mac cannot tell (`Account` carries no id); its progress stays with the deleted account and an erase it owed stays « en attente » until another account signs in. To decide | none |

## Review of 2026-12-18, fourth pass (macOS, `1e701cd..HEAD`)

The deletion critical is closed. New:
- [critical] `ProgressLedger.swift:251`, `:120` — an erase owed to a known account dropped: a second reset before the total clears
  the first, then sign-out clears the second; or one reset while the read failed, then sign-out.
- [major] `ProgressLedger.swift:296` — a copy keeps the original's empty open batch id: one Mac's dictations lost or counted twice.
- [major] the sequence table never checks that an owed erase is made, and has no copy event.
- [minor] plan, Known limits: the « en attente » line of a deleted account.

Max severity: critical
VERDICT: ship: no
Ship allowed: no

## Fixes of the fourth pass

| Finding | Fix | Commit |
|---|---|---|
| critical: an erase owed to a known account dropped (a second reset before the total, or a reset while the read failed, then sign-out) | `eraseOnArrival` and every path that used it removed. No reset while a session waits for its total: `ProgressLedger.canErase(sessionOpen:)`, « Remettre à zéro » disabled while it is false, `eraseEverywhere` does nothing if asked anyway (a confirmation left open). An erase is only owed to this Mac's account: kept with it when it goes aside, sent before any batch when it is back, cleared by the server's answer to its id alone; a new reset replaces the id. No French string changed | `6cefe96` |
| major: a copy keeps the original's empty open batch id | `checkMachine` replaces every open batch, the account's and those kept aside, by one whose id is drawn on the copy, even when empty; sealed batches keep their ids; docstring rewritten | `07c9966` |
| major: the sequence table never checks that an owed erase is made, and has no copy event | Rule (d): every erase the plan owes to an account that still exists emptied its total after the reset was made (the fake server counts the erases applied per account), and each total ends with exactly the dictations the plan sends there. Rule (e): the reset is offered exactly when the plan allows it. Copy event: the original Mac dictates once more, then sends before or after its copy, reading its session's total or closing first. `ProgressPlanModel` follows the plan as now written. 27,352 sequences in about 3 s; against the code before this pass, 8,753 of 31,512 break a rule ((a) 1,665, (b) 2,912, (d) 1,809, (e) 6,356) | `6cefe96` |
| (table) a Mac copied while its session waited for its total, the session then closed before reading it: the session's words counted twice in one total, or lost in a batch the copy had already sent | `sessionClosed()` no longer merges the session's last batch into this Mac's open batch: it joins the sealed ones under its id, at the account's epoch, without the apps already counted. `ProgressBatch.merge` removed | `8f175ee` |
| minor: Known limits, the « en attente » line of a deleted account | already in the plan | none |

## Review of 2026-12-18, fifth pass (macOS, `894c161..HEAD`)

The fourth-pass findings are closed: an owed erase is cleared only by the server's answer to its id; a copy's open batches get
fresh ids; the table checks owed erases and copies (27,352 sequences, 0 failing; 8,753 failing on the code before).

- [major] `apps/api/src/progress/record.rs:113` — one reset id remembered per account: a lost answer retried after another reset
  erases again. Accepted as a known limit (plan, « Known limits »), later fix written there.
- [minor] `ProgressSequenceTests.swift:416` — the copy's allowed loss is wider than the code's; no bug hidden today.
- [minor] `ProgressStore.swift:91` — a reset confirmed while a session opened does nothing, with a log line only.

Max severity: major
VERDICT: ship: yes
Ship allowed: yes
