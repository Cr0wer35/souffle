#!/usr/bin/env bash
# A copy of souffle.db made by SQLite itself: the file alone can miss the last writes, which are still in its journal.
# Run it once before opening a version that changes the format; the older app refuses a newer file.
# To go back: quit Souffle, put the copy in place of souffle.db, and delete souffle.db-wal and souffle.db-shm.
set -euo pipefail
database="$HOME/Library/Application Support/Souffle/souffle.db"
[[ -f $database ]] || { echo "No database at $database" >&2; exit 1; }
version="$(sqlite3 -readonly "$database" 'PRAGMA user_version')"
copy="${database%.db}-v$version-$(date +%Y%m%d-%H%M%S).db"
umask 077
sqlite3 -readonly "$database" ".backup '$copy'"
# In one file, without a journal beside it.
check="$(sqlite3 "$copy" 'PRAGMA journal_mode = DELETE; PRAGMA integrity_check')"
[[ $check == $'delete\nok' ]] || { echo "The copy is damaged: $copy" >&2; exit 1; }
# It keeps the meetings deleted since: to be thrown away once the new version is trusted.
echo "Copied (format $version): $copy"
