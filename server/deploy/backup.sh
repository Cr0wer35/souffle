#!/usr/bin/env bash
# Dump of Souffle's database (`pg_dump -Fc`), kept SOUFFLE_BACKUP_KEEP_DAYS days here and, when
# SOUFFLE_BACKUP_REMOTE names an rclone target, off the VPS too. Settings come from the environment or .env.
# Nightly cron on the VPS, see README.md.
set -euo pipefail
umask 077 # le dump contient les e-mails des comptes
cd "$(dirname "$0")" # compose y lit .env, donc COMPOSE_FILE

settings="$(docker compose config --environment)"
setting() { sed -n "s/^$1=//p" <<<"$settings"; }
backup_dir="$(setting SOUFFLE_BACKUP_DIR)"
backup_dir="${backup_dir:-/var/backups/souffle}"
keep_days="$(setting SOUFFLE_BACKUP_KEEP_DAYS)"
keep_days="${keep_days:-14}"
remote="$(setting SOUFFLE_BACKUP_REMOTE)"

mkdir -p "$backup_dir"
target="$backup_dir/souffle-$(date -u +%Y-%m-%dT%H%M%SZ).dump"
partial="$target.partial"
finish() {
  local status=$?
  rm -f "$partial"
  [ "$status" = 0 ] || echo "ERROR: backup failed (exit $status)" >&2
}
trap finish EXIT

docker compose exec -T postgres pg_dump -U souffle -d souffle -Fc >"$partial"
# Un dump illisible ne remplace rien.
docker compose exec -T postgres pg_restore --list >/dev/null <"$partial"
mv "$partial" "$target"
echo "backup written: $target ($(wc -c <"$target" | tr -d ' ') bytes)"

# Only after a good dump: failing nights never empty the folder. -mtime +N means at least N+1 full days.
find "$backup_dir" -maxdepth 1 -type f -name 'souffle-*.dump' -mtime +"$((keep_days - 1))" -delete

if [ -z "$remote" ]; then
  echo "WARNING: NO COPY OFF THE VPS: SOUFFLE_BACKUP_REMOTE is not set, losing the VPS loses every account" >&2
  exit 0
fi
rclone copy "$target" "$remote"
rclone delete --min-age "${keep_days}d" --include 'souffle-*.dump' "$remote"
echo "copied off the VPS: $remote"
