---
validated: yes
---

# Command palette: one ⌘K search over everything, on one local index

Mathis, 2026-12-12: « une grosse search bar qui s'ouvre comme une petite pop-up dès que je fais commande K »,
« au niveau de la base de données, une sorte de grand index ».

## Ground

- Meetings already live in SQLite (`SouffleStorage`, #20): FTS5 with `unicode61 remove_diacritics 2`, migrations by
  `PRAGMA user_version`, a sync-friendly format (ms timestamps, `updated_at_ms`, deletions recorded without content).
- Dictations live in `history.json` (500 most recent), searched in memory by `HistoryDays`.
- Dictionary words and shortcuts live in preferences.
- #25 gives each tab a search field on ⌘K.

## Decision

One local SQLite file (`souffle.db`) holds dictations and meetings, with one full-text index across them. The palette
queries that index plus small in-memory lists (pages, settings, dictionary, shortcuts). Nothing leaves the Mac.
The same file is what a future server or Windows app would sync: no second format.

## Mathis's answers (2026-12-12)

1. ⌘K opens the palette inside Souffle; the in-page fields move to ⌘F: yes.
2. The palette opens **from anywhere on the Mac**, like Spotlight, not only in Souffle's window.
3. Keep **every** dictation (no 500 limit). Local today, but a server will store everything later: the format must
   make that migration clean.

## Ready for a server later

The local file is shaped so a later sync is a plain upload, not a rewrite:
- Every row is identified by a UUID made on the Mac (never an autoincrement), with `created_at_ms` and
  `updated_at_ms` in UTC milliseconds.
- A deletion leaves a tombstone without content (`deleted_dictations`, like `deleted_meetings`), so the server can
  learn it later.
- Full-text indexes are derived data, rebuilt from the tables, never synced.
- No text is stored twice; settings, dictionary and shortcuts stay in preferences for now (their move to the server
  is its own chantier).
- Uploading is then idempotent: an upsert by UUID, and `updated_at_ms` wins.

## Global shortcut

- Opening from any app uses a registered hot key (`RegisterEventHotKey`), never an event tap: the rule against
  intercepting the keyboard holds.
- Not ⌘K globally: Slack, browsers and Notion use it. Default **⌥ Espace**, changeable in Réglages; if macOS refuses
  the registration (taken by another app), Réglages says so and offers another.
- The palette is a floating panel over the current app; Esc or a click outside closes it and gives focus back.

## Phases

### Phase 1: dictations move into SQLite
- Migration v2: `dictations` table + `dictations_fts`, same conventions as meetings.
- One-time import of `history.json`, then the file is renamed `history.imported.json` (kept, never deleted by us).
- No 500 limit any more: every dictation is kept until the user erases it or the retention set in Confidentialité.
- `HistoryStore` reads and writes SQLite; History tab, Progression and privacy actions unchanged for the user.
- Erasing (Confidentialité) erases with `secure_delete`, as for meetings.
- Tests: import (empty, 500 items, unreadable file kept aside), erase leaves no text in the file.

### Phase 2: the search index
- `SouffleStorage.Search`: one query, results grouped by kind (dictations, meetings, notes and decisions), ranked
  by `bm25`, each with a short highlighted excerpt (`snippet()`) and where to open it.
- Static sources searched in memory: tabs, settings (« clé ElevenLabs », « touche de dictée »…), dictionary words,
  shortcuts.
- Input never read as FTS5 syntax (same rule as meetings). Tests on accents, prefixes, quotes, empty input.

### Phase 3: the palette
- ⌘K in Souffle's window, and the global shortcut (⌥ Espace by default) from any app, open a centred pop-up (Raycast and Linear as references): big field, results by
  group, ↑↓ and ↩, Esc closes, recent searches when empty.
- ↩ opens the result in place: the dictation in History, scrolled and highlighted; the meeting at the passage;
  the setting's row.
- The in-page fields (#25) move to ⌘F.
- `--render-screens` renders the palette empty, with results, and with no result.

## Questions for Mathis

1. ⌘K opens the palette, the fields inside a page take ⌘F? → Reco: yes.
2. The palette opens only in Souffle's window, or from anywhere on the Mac like Spotlight (a registered global
   shortcut, never an event tap)? → Reco: in the window first; the global shortcut as an option later.
3. With SQLite, keep every dictation instead of the 500 latest, under the retention you choose in Confidentialité?
   → Reco: yes.
4. Merge #20 (meetings storage, not wired) now, so this chantier starts from `main`? → Reco: yes.

## Verification

- [ ] Phase 1: `make test`; on Mathis's Mac, History shows the same dictations after the import.
- [ ] Phase 2: `make test` (search tests).
- [ ] Phase 3: render; Mathis, live: ⌘K, type, ↩ lands on the right item.
