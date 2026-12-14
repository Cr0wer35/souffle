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

## Decisions (Claude, 2026-12-12, agreed with the lead)

1. Structure, phases 1-2:
   - `SouffleStorage/FullTextQuery.swift` holds the FTS5 query factored out of the meetings search. One rule for
     every search: every word, as a prefix, in any order (an AND of quoted prefixes; lead, 2026-12-12).
   - `SouffleStorage/SQLiteDictationStore.swift` is an actor, plus the one-time import of `history.json`.
   - `SouffleStorage/Search.swift` holds `SouffleSearch`:
     - one query, results grouped by kind;
     - `bm25` ranks within each group only, since two FTS tables give scores that cannot be compared;
     - excerpts are parsed into text plus highlighted parts.
   - In-memory matching for the static sources lives in `SouffleCore`. The lists themselves (tabs, settings,
     destinations) belong to Phase 3.
   - `HistoryStore` stays a `@MainActor` facade with the same interface:
     - it loads everything synchronously at init, because `ProgressStore(seed:)` reads it at once;
     - SQLite writes run off the main thread, chained in order.
2. One file, `souffle.db`, in `Application Support/Souffle`, for dictations and meetings.
   - Each actor has its own connection, with `PRAGMA busy_timeout = 5000` in `Schema.prepare`.
   - Dictations take migration v2. The Notetaker takes v3 on top.
3. `history.imported.json` and `history.unreadable.json` are deleted only by an explicit erase from the user:
   clearing the history, or erasing its texts, both confirmed in Confidentialité. Turning a switch off erases nothing
   (#18): « Arrêter, garder les textes déjà enregistrés » keeps them, so the store never erases texts at launch.
   "Never deleted by us" means never automatically (Claude, 2026-12-12, when merging main).
4. An unreadable `history.json` is renamed `history.unreadable.json`. Nothing is imported from it and the import
   is never retried.
5. No retention for dictations: Mathis keeps everything, and erasing by hand is enough.
6. v2 also rebuilds the two derived meeting indexes from the tables, and `SQLiteMeetingStore` fills them:
   - `segments_fts` with `start_ms`, to open a meeting at the passage;
   - `notes_fts` with `kind` (title, notes title, summary, decision, action), to group notes and decisions.
7. A dictation without text gets no index row.
8. The import is an `INSERT OR IGNORE` by UUID, in one transaction, followed by the rename.
9. Input made only of punctuation returns nothing, never an FTS5 error.
10. If renaming `history.json` fails after its dictations were imported, the error is logged and the store opens
    anyway. The file is read again at the next launch, without duplicates. The same goes for an unreadable `history.json` that cannot
    be renamed: it is logged, the store opens, nothing is imported, and the next launch only tries again to set
    it aside.
11. `SouffleDatabase`, in the app, is the only place that gives the path of `souffle.db`.
    - `HistoryStore` opens the file first at launch, which migrates it.
    - The palette search and the Notetaker go through `SouffleDatabase` as well.
    - `Schema` reads the version again under the write lock, so concurrent openings of an older file migrate it once.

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
- Superseded by Mathis (2026-12-12): ⌘K globally, see Phase 3. Was: not ⌘K globally (Slack, browsers and Notion use it), default ⌥ Espace; if macOS refuses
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
Mathis, 2026-12-12: piste A of the board « Recherche partout » (a card in the centre, Raycast and Linear as references)
and ⌘K as the global shortcut, from any app (Mathis, 2026-12-12: « ⌘+K pour la recherche rapide »). ⌥ Espace is not
used: it types the French non-breaking space. Known cost: while Souffle runs, ⌘K no longer reaches Slack, browsers,
Notion or Linear; the presets let the user pick another.
**Superseded (Mathis, 2026-12-14)**: « je voulais que ce truc-là s'ouvre seulement si je suis dans l'application ». ⌘K is an item of
Souffle's own menu, « Rechercher dans Souffle »: nothing is registered with macOS any more, the presets and their setting are gone, and
⌘K goes back to Slack, browsers and Notion.
- [x] `System/GlobalHotKey`: the shortcut is registered with macOS (`RegisterEventHotKey`), never an event tap. Three
  presets in Réglages (⌘K by default, ⇧⌘ Espace, ⌃⌥ Espace); when macOS refuses one (another app holds it),
  Réglages says so and the others stay available.
- [x] `Palette/`: a non-activating panel centred on the screen with the mouse; the app you came from stays in front,
  Échap or a click outside closes it. Only ↩ on a result activates Souffle.
- [x] Empty: recent searches, then « Aller à » built from the window's tabs. Results: dictations (excerpt with the
  found words in lime, app and date), then pages. Nothing found: the mascot and one concrete tip.
- [x] ↑↓ choose, ↩ opens (a dictation: History, filter cleared, scrolled to it and highlighted), ⌘↩ copies a
  dictation's text. No hint is shown for a key that does nothing.
- [ ] Meetings join the results when the Réunions tab exists (Notetaker Phase 5), with ↩ to the passage.
- [x] Searches run off the main thread, debounced; an older answer never replaces a newer one.
- [x] Recent searches can hold dictated words: « Effacer l'historique » clears them and Confidentialité lists them.
- [x] The in-page fields move to ⌘F.
- [x] `--render-screens` renders the palette empty, with results, and with nothing found.
- [ ] Live, at the end with Mathis: the shortcut from Notes, Safari and a full-screen app; Échap returns to the app.

## Questions for Mathis

1. ⌘K opens the palette, the fields inside a page take ⌘F? → Reco: yes.
2. The palette opens only in Souffle's window, or from anywhere on the Mac like Spotlight (a registered global
   shortcut, never an event tap)? → Reco: in the window first; the global shortcut as an option later.
3. With SQLite, keep every dictation instead of the 500 latest, under the retention you choose in Confidentialité?
   → Reco: yes.
4. Merge #20 (meetings storage, not wired) now, so this chantier starts from `main`? → Reco: yes.

## Verification

- [ ] Phase 1: `make test`; on Mathis's Mac, History shows the same dictations after the import.
- [x] Phase 2: `make test` (search tests).
- [ ] Phase 3: render; Mathis, live: ⌘K, type, ↩ lands on the right item.
## Review (2026-12-12), fixed before the PR

- An erase confirmed while `souffle.db` could not be opened touched nothing yet logged success: it now removes the old
  copies and fails (`HistoryErase.Failure.databaseUnavailable`, tested), and Confidentialité says the saved history
  could not be opened.
- Writes became asynchronous: quitting now waits for them, 3 s at most (`applicationShouldTerminate`).
- An erased dictation came back from an old `history.json` whose removal failed: the import skips `deleted_dictations`
  (tested, failed before the fix).
- The search index opened once and silently stayed `nil`: it retries at the next search and logs; a failed search logs
  without detail (an FTS5 error can quote the query).
- One opener for the three stores (`SQLiteConnection.prepared`).
- Recent searches are kept only while the history keeps texts, cleared with the texts, and labelled with the chosen
  shortcut.
- Deferred, not done: settings rows (« clé ElevenLabs », « touche de dictée ») in the palette's in-memory search; only
  tabs and Plume parts are searched for now.

