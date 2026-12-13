#!/usr/bin/env bash
# Dump of Souffle's database (`pg_dump -Fc`), kept SOUFFLE_BACKUP_KEEP_DAYS days. Nightly cron on the VPS, see
# README.md. Old dumps are removed only after a good one is written: failing nights never empty the folder.
set -euo pipefail
umask 077 # le dump contient les e-mails des comptes

here="$(cd "$(dirname "$0")" && pwd)"
backup_dir="${SOUFFLE_BACKUP_DIR:-/var/backups/souffle}"
keep_days="${SOUFFLE_BACKUP_KEEP_DAYS:-14}"
compose=(docker compose -f "$here/compose.yaml")

mkdir -p "$backup_dir"
target="$backup_dir/souffle-$(date -u +%Y-%m-%dT%H%M%SZ).dump"
partial="$target.partial"
trap 'rm -f "$partial"' EXIT

"${compose[@]}" exec -T postgres pg_dump -U souffle -d souffle -Fc >"$partial"
# Un dump illisible ne remplace rien.
"${compose[@]}" exec -T postgres pg_restore --list >/dev/null <"$partial"
mv "$partial" "$target"

# -mtime +N: older than N+1 full days, so KEEP_DAYS dumps stay.
find "$backup_dir" -maxdepth 1 -type f -name 'souffle-*.dump' -mtime +"$((keep_days - 1))" -delete
echo "backup written: $target ($(wc -c <"$target" | tr -d ' ') bytes)"
