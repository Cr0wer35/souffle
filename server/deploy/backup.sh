#!/usr/bin/env bash
# Dump of Souffle's database (`pg_dump -Fc`), kept SOUFFLE_BACKUP_KEEP_DAYS days here and, when
# SOUFFLE_BACKUP_REMOTE names an rclone target, off the VPS too. The 14 newest dumps stay whatever their age, on
# each side: a rebuilt, empty server has two weeks of nights before it pushes the last real dump out.
# A failure is e-mailed to the admins (alert.sh), a dump there is no room for among them: the dumps share with
# Postgres's data the one filesystem Souffle may fill (deploy/vps/install.sh), and never take what it must keep free.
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
# What a dump leaves free for Postgres on their filesystem, in MiB: without it the api can write nothing.
reserve_mib="$(setting SOUFFLE_BACKUP_RESERVE_MIB)"
reserve_mib="${reserve_mib:-2048}"
keep_newest=14
keep_least=3 # the newest dumps here that making room never removes
full_from=70 # percent of Souffle's own filesystem from which the admins are told, once a day

# Our dumps among the names on stdin, newest first. The date is the one in the name, the same here and on any storage;
# a file named otherwise is never ours to remove.
ours() { sed -nE '/^souffle-[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9]{6}Z\.dump$/p' | LC_ALL=C sort -r; }
here() { find "$backup_dir" -maxdepth 1 -type f -name 'souffle-*.dump' -exec basename {} \; | ours; }

# The dumps to remove among the names on stdin: past the keep_newest first ones and older than keep_days.
expired() {
  local stamp=%Y-%m-%dT%H%M%SZ cutoff
  cutoff="$(date -u -d "$keep_days days ago" +"$stamp" 2>/dev/null || date -u -v-"$keep_days"d +"$stamp")" # GNU, BSD
  ours | LC_ALL=C awk -v keep="$keep_newest" -v cutoff="souffle-$cutoff.dump" 'NR > keep && $0 < cutoff'
}

filesystem() { df -Pk "$1" | awk 'NR == 2 { print $1 }'; }
free_kib() { df -Pk "$backup_dir" | awk 'NR == 2 { print $4 }'; }
kib_of() { echo $((($(wc -c <"$backup_dir/$1") + 1023) / 1024)); } # kib_of <dump here>

# Where Postgres keeps its data when that is a folder of Souffle's own filesystem, of a fixed size (the VPS:
# data-volume.sh); nothing elsewhere.
data_folder() {
  local volume
  volume="$(docker inspect -f '{{range .Mounts}}{{if eq .Destination "/var/lib/postgresql/data"}}{{.Name}}{{end}}{{end}}' \
    "$(docker compose ps -aq postgres)")"
  docker volume inspect -f '{{with .Options}}{{index . "device"}}{{end}}' "$volume"
}

# From full_from percent the admins are told, once a day (the nightly run, or the day's first deploy): well before a
# dump is refused, and before Postgres itself has no room. What is counted is all of that filesystem: the data, its
# WAL, the dumps.
tell_when_it_fills() {
  local used today told="$backup_dir/.told-it-fills"
  used="$(df -Pk "$backup_dir" | awk 'NR == 2 { sub("%", "", $5); print $5 }')"
  today="$(date -u +%Y-%m-%d)"
  if [ "$used" -lt "$full_from" ] || [ "$(cat "$told" 2>/dev/null || true)" = "$today" ]; then return 0; fi
  echo "WARNING: Souffle's disk is $used % full" >&2
  if ./alert.sh "Souffle : le disque est plein à $used %" \
    "Le disque de Souffle sur le VPS est plein à $used %. Plein, plus rien ne peut y être écrit. Que faire : server/deploy/RUNNING.md, Backups."; then
    echo "$today" >"$told"
  else
    echo "ERROR: and nobody could be told" >&2
  fi
}

# Room for one more dump and for what Postgres must keep: twice the newest dump here, or the database's own size when
# that is more, since it may have grown a lot since that dump. Short of it, the oldest dumps go, never the keep_least
# newest, and only if that is enough: otherwise nothing is removed, no dump is made, and the admins are told.
make_room() {
  local needed free=0 name
  local -a oldest=()
  # A database that does not answer (every connection held) ends as a dump that does not: status 75, below.
  needed="$(docker compose exec -T postgres timeout -k 5 30 \
    psql -U souffle_owner -d souffle -X -tAc "SELECT pg_database_size('souffle') / 1024")" || exit 75
  name="$(here | head -n 1)"
  if [ -n "$name" ] && [ "$(kib_of "$name")" -gt $((needed / 2)) ]; then needed=$((2 * $(kib_of "$name"))); fi
  needed=$((needed + reserve_mib * 1024))
  while read -r name; do
    [ -z "$name" ] || { oldest+=("$name") && free=$((free + $(kib_of "$name"))); }
  done < <(here | awk -v keep="$keep_least" 'NR > keep' | LC_ALL=C sort)
  if [ $(($(free_kib) + free)) -lt "$needed" ]; then
    echo "ERROR: no room for a dump: $(($(free_kib) / 1024)) MiB free in $backup_dir, $((needed / 1024)) needed ($reserve_mib of them left to Postgres)" >&2
    return 1
  fi
  for name in "${oldest[@]}"; do
    [ "$(free_kib)" -lt "$needed" ] || break
    rm -f "$backup_dir/$name"
    echo "no room: removed the oldest dump here, $name"
  done
}

mkdir -p "$backup_dir"
data="$(data_folder || true)"
if [ -n "$data" ]; then
  # The dumps go where the data is, or they would fill the disk other projects share (a filesystem that did not come
  # back after a restart).
  [ "$(filesystem "$data")" = "$(filesystem "$backup_dir")" ] || {
    echo "ERROR: $backup_dir is not on the filesystem of Postgres's data: no dump is written outside it" >&2
    exit 1
  }
  tell_when_it_fills
fi
make_room
target="$backup_dir/souffle-$(date -u +%Y-%m-%dT%H%M%SZ).dump"
partial="$target.partial"

# The dump waits behind whoever holds a table, and the api is a build's: 30 s for a lock, five minutes in all, counted
# in Postgres's container where pg_dump itself is stopped; then it fails rather than keep a deploy waiting, and those
# after it. Status 75: the dump itself did not end; a deploy then stops the api and tries once more (apply.sh).
# As the role that owns the schema: what the api's role leaves on itself (a setting, another password) changes
# nothing to a dump. Without large objects: nothing of ours uses them, any role may make one, and only its owner may read
# it, so that one left by the api's role would fail every dump, and with it every deploy.
docker compose exec -T postgres timeout -k 10 300 \
  pg_dump -U souffle_owner -d souffle -Fc --no-large-objects --lock-wait-timeout=30000 >"$partial" ||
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
here | expired | while read -r name; do rm -f "$backup_dir/$name"; done
more=$((($(free_kib) - reserve_mib * 1024) / $(kib_of "$(basename "$target")")))
echo "$(here | wc -l | tr -d ' ') dumps here, room for $((more > 0 ? more : 0)) more of this size"
if [ -n "$remote" ]; then
  # « / » ancre le nom à la racine de la cible : ses sous-dossiers ne sont jamais touchés.
  rclone lsf --files-only "$remote" | expired |
    while read -r name; do rclone delete --max-depth 1 --include "/$name" "$remote" </dev/null; done
fi
