#!/usr/bin/env bash
# Dump of Souffle's database (`pg_dump -Fc`), kept SOUFFLE_BACKUP_KEEP_DAYS days here and, when
# SOUFFLE_BACKUP_REMOTE names an rclone target, off the VPS too. The 14 newest dumps stay whatever their age, on
# each side: a rebuilt, empty server has two weeks of nights before it pushes the last real dump out.
# A failure is e-mailed to the admins (alert.sh).
# Settings come from the environment or .env. Nightly cron on the VPS, see README.md and RUNNING.md.
set -euo pipefail
umask 077 # le dump contient les e-mails des comptes
cd "$(dirname "$0")" # compose y lit .env, donc COMPOSE_FILE

partial=""
finish() {
  local status=$?
  [ -z "$partial" ] || rm -f "$partial"
  [ "$status" = 0 ] && return
  echo "ERROR: backup failed (exit $status)" >&2
  ./alert.sh "Souffle : la sauvegarde a échoué" \
    "La sauvegarde a échoué sur le VPS. Pourquoi : journalctl -t souffle-backup --since yesterday" ||
    echo "ERROR: and nobody could be told" >&2
}
trap finish EXIT

settings="$(docker compose config --environment)"
setting() { sed -n "s/^$1=//p" <<<"$settings"; }
backup_dir="$(setting SOUFFLE_BACKUP_DIR)"
backup_dir="${backup_dir:-/var/backups/souffle}"
keep_days="$(setting SOUFFLE_BACKUP_KEEP_DAYS)"
keep_days="${keep_days:-14}"
remote="$(setting SOUFFLE_BACKUP_REMOTE)"
keep_newest=14

# The dumps to remove among the names on stdin: past the keep_newest first ones and older than keep_days. The date is
# the one in the name, the same here and on any storage; a file named otherwise is never ours to remove.
expired() {
  local stamp=%Y-%m-%dT%H%M%SZ cutoff
  cutoff="$(date -u -d "$keep_days days ago" +"$stamp" 2>/dev/null || date -u -v-"$keep_days"d +"$stamp")" # GNU, BSD
  sed -nE '/^souffle-[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9]{6}Z\.dump$/p' | LC_ALL=C sort -r |
    LC_ALL=C awk -v keep="$keep_newest" -v cutoff="souffle-$cutoff.dump" 'NR > keep && $0 < cutoff'
}

mkdir -p "$backup_dir"
target="$backup_dir/souffle-$(date -u +%Y-%m-%dT%H%M%SZ).dump"
partial="$target.partial"

# The dump waits behind whoever holds a table, and the api is a build's: 30 s for a lock, five minutes in all, counted
# in Postgres's container where pg_dump itself is stopped; then it fails rather than keep a deploy waiting, and those
# after it. Status 75: the dump itself did not end; a deploy then stops the api and tries once more (apply.sh).
docker compose exec -T postgres timeout -k 10 300 pg_dump -U souffle -d souffle -Fc --lock-wait-timeout=30000 >"$partial" ||
  exit 75
# Un dump illisible ne remplace rien : relu en entier, sans base (un dump tronqué échoue ici).
docker compose exec -T postgres pg_restore -f /dev/null <"$partial"
mv "$partial" "$target"
echo "backup written: $target ($(wc -c <"$target" | tr -d ' ') bytes)"

if [ -n "$remote" ]; then
  rclone copy "$target" "$remote"
  echo "copied off the VPS: $remote"
else
  echo "WARNING: NO COPY OFF THE VPS: SOUFFLE_BACKUP_REMOTE is not set, losing the VPS loses every account" >&2
fi

# Only now that the new dump is safe: a failed backup or a failed copy removes nothing.
find "$backup_dir" -maxdepth 1 -type f -name 'souffle-*.dump' -exec basename {} \; | expired |
  while read -r name; do rm -f "$backup_dir/$name"; done
if [ -n "$remote" ]; then
  # « / » ancre le nom à la racine de la cible : ses sous-dossiers ne sont jamais touchés.
  rclone lsf --files-only "$remote" | expired |
    while read -r name; do rclone delete --max-depth 1 --include "/$name" "$remote" </dev/null; done
fi
