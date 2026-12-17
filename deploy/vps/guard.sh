#!/bin/bash
# Looks at Souffle on this VPS once an hour, and writes to the admins when something is wrong: the two disks, the memory,
# the containers, the last dump and its copy. One e-mail a day per problem, then one when it is over. Run as root by
# souffle-guard.timer; installed by install.sh as /usr/local/sbin/souffle-guard. Reads, and changes nothing but its notes
# in /var/lib/souffle-guard. The e-mails go through apps/api/deploy/alert.sh. See README.md, « What watches it ».
set -uo pipefail
export LC_ALL=C PATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin
umask 077
# shellcheck source-path=SCRIPTDIR source=facts.sh
. /usr/local/lib/souffle/facts.sh || exit

readonly again_after=84600 # 23 h 30: told at the same hour each day
readonly store_max=70 margin=5 dump_hours=26 loop_restarts=3
root_max="$(value "$config" SOUFFLE_GUARD_ROOT_PERCENT)" memory_min="$(value "$config" SOUFFLE_GUARD_MEMORY_MIB)"
[[ "$root_max" =~ ^[1-9][0-9]?$ ]] || root_max=85
[[ "$memory_min" =~ ^[1-9][0-9]{1,5}$ ]] || memory_min=300
now="$(date +%s)" trouble=0
seen=() unread=()

# Its notes are on the VPS's own disk (Souffle's may be what is full). When that one is, nothing can be noted there, and
# every problem would be told at every look: they go on in memory, from where they stood, and come back once there is room.
choose_notes() {
  notes="$notes_on_disk"
  mkdir -p "$notes/told"
  # More than the notes ever weigh: less could fit in the last block of a full disk, and they not.
  if ! head -c 65536 /dev/zero 2>/dev/null >"$notes/new"; then
    rm -f "$notes/new"
    [ -d "$notes_in_memory" ] || cp -R "$notes" "$notes_in_memory"
    notes="$notes_in_memory"
  elif [ -d "$notes_in_memory" ]; then
    find "$notes/told" -type f -delete
    if cp -R "$notes_in_memory/." "$notes/"; then rm -rf "$notes_in_memory"; else notes="$notes_in_memory"; fi
  fi
}

# --- What is told ---------------------------------------------------------------------------------------------------

say() { # say <subject> <text>: one e-mail; said as failed when it did not leave, and tried again at the next look
  (cd "$api_dir" && timeout -k 5 60 ./alert.sh "Souffle : $1" "$2" </dev/null) && return
  trouble=1
  return 1
}
note() { printf '%s %s %s\n' "$2" "$3" "$4" >"$notes/new" && mv "$notes/new" "$told/$1"; } # note <name> <last e-mail> <looks found over> <label>
forget() { rm -f "${told:?}/${1:?}"; }

problem() { # problem <name> <label> <what to do>: both ours, with no quote, backslash nor line break (alert.sh)
  local last=0
  seen+=("$1")
  echo "problem: $1"
  [ ! -f "$told/$1" ] || read -r last _ <"$told/$1"
  if [ $((now - last)) -ge "$again_after" ]; then
    say "$2" "$3" || return 0 # nothing is noted: the next look says it
    last="$now"
  fi
  note "$1" "$last" 0 "$2"
}
cannot_read() { # cannot_read <name or name.*>: not looked at this time, so neither wrong nor over
  unread+=("$1")
  echo "not read: $1"
}
# Between its limit and a few points under it, a problem already told is neither said again nor over: a value that
# hovers around the limit is one problem.
barely_under() { unread+=("$1"); }

# Over once two looks in a row no longer find it: one that comes and goes is one problem, not an e-mail an hour.
tell_what_is_over() {
  local file name last over label one
  for file in "$told"/*; do
    [ -f "$file" ] || continue
    name="$(basename "$file")"
    for one in "${seen[@]}"; do [ "$name" != "$one" ] || continue 2; done
    # shellcheck disable=SC2053 # « container.* » is a pattern
    for one in "${unread[@]}"; do [[ "$name" != $one ]] || continue 2; done
    read -r last over label <"$file"
    if [ "$over" = 0 ]; then
      note "$name" "$last" 1 "$label"
    elif say "c’est fini, $label" "Deux contrôles de suite ne le trouvent plus : $label. Rien à faire."; then
      forget "$name"
    fi
  done
}

# --- What is looked at ----------------------------------------------------------------------------------------------

look_at_disks() {
  local used
  if ! mountpoint -q "$store"; then
    problem store "le disque de Souffle n’est pas monté" \
      "Postgres ne peut pas démarrer sans lui. Que faire : mount $store && mount /var/backups/souffle, puis docker compose up -d dans $api_dir."
  elif ! used="$(used_percent "$store")" || [ -z "$used" ]; then
    cannot_read store && trouble=1
  elif [ "$used" -ge "$store_max" ]; then
    problem store "le disque de Souffle est plein à plus de $store_max %" \
      "Il est plein à $used %. Plein, plus rien ne peut y être écrit. Que faire : apps/api/deploy/RUNNING.md, Backups."
  elif [ "$used" -gt $((store_max - margin)) ]; then
    barely_under store
  fi
  if ! used="$(used_percent /)" || [ -z "$used" ]; then
    cannot_read root && trouble=1
  elif [ "$used" -ge "$root_max" ]; then
    problem root "le disque du VPS est plein à plus de $root_max %" \
      "Il est plein à $used %, tous projets confondus ; Souffle n’y écrit que ses images, ses pages et ses journaux. Que regarder : docker system df."
  elif [ "$used" -gt $((root_max - margin)) ]; then
    barely_under root
  fi
}

look_at_memory() {
  local free
  free="$(available_mib)"
  if [ "${free:-0}" -lt "$memory_min" ]; then
    problem memory "le VPS manque de mémoire" \
      "Il reste $free Mio disponibles, moins de $memory_min. Qui la prend : docker stats --no-stream."
  elif [ "$free" -lt $((memory_min * 5 / 4)) ]; then
    barely_under memory
  fi
}

look_at_containers() {
  local folder service stands all
  # A deploy stops and starts them: left for the next look. The lock is held while they are read, and no longer: an
  # e-mail never keeps a deploy waiting.
  exec 8>/run/souffle-deploy.lock
  if ! flock -n -s 8; then
    cannot_read 'container.*' && cannot_read docker
    return
  fi
  all="$(services)" && all="$(while read -r folder service; do
    stands="$(standing "$folder" "$service")" || exit
    echo "$folder $service $stands"
  done <<<"$all")" || all=""
  exec 8>&-
  if [ -z "$all" ]; then
    cannot_read 'container.*'
    problem docker "Docker ne répond pas sur le VPS" "Les conteneurs de Souffle n’ont pas pu être lus. Que regarder : systemctl status docker."
    return
  fi
  # shellcheck disable=SC2086 # four words, which standing() filtered
  while read -r folder service stands; do look_at_container "$folder" "$service" $stands; done <<<"$all"
}

look_at_container() { # look_at_container <folder> <service> <state> <health> <restarts> <id>
  local known="" before="$5" label="" id="$6"
  [ ! -f "$counts/$2" ] || { read -r known before <"$counts/$2" && [ "$known" = "$id" ] || before=0; }
  echo "$id $5" >"$notes/new" && mv "$notes/new" "$counts/$2"
  if [ "$3" != running ]; then
    label="$2 ne tourne pas"
  elif [ "$4" != healthy ] && [ "$4" != starting ] && [ "$4" != none ]; then
    label="$2 ne répond plus à son contrôle"
  elif [[ "$5" =~ ^[0-9]+$ ]] && [ $(($5 - before)) -ge "$loop_restarts" ]; then
    label="$2 redémarre sans cesse"
  fi
  [ -z "$label" ] || problem "container.$2" "$label" \
    "État $3, contrôle $4, $5 redémarrages. Que regarder : docker compose logs --tail 50 $2, dans $1 sur le VPS."
}

look_at_dumps() {
  local name remote since
  name="$(newest_here)"
  if [ -z "$name" ]; then
    since=$(((now - $(stat -c %Y "$store/postgres" 2>/dev/null || echo 0)) / 3600)) # a first install has a day to make one
    [ "$since" -le "$dump_hours" ] || problem dump "aucune sauvegarde sur le VPS" \
      "Pourquoi : journalctl -t souffle-backup --since yesterday. La refaire : ./backup.sh dans $api_dir."
    cannot_read copy
    return
  fi
  [ "$(hours_old "$name")" -le "$dump_hours" ] || problem dump "la dernière sauvegarde a plus de $dump_hours heures" \
    "Elle a $(hours_old "$name") heures. Pourquoi : journalctl -t souffle-backup --since yesterday. La refaire : ./backup.sh dans $api_dir."
  remote="$(api_setting SOUFFLE_BACKUP_REMOTE)" || { cannot_read copy && return; }
  [ -n "$remote" ] || return 0
  if ! name="$(newest_away "$remote")"; then
    problem copy "la copie des sauvegardes hors du VPS ne répond pas" \
      "Perdre le VPS perdrait les comptes depuis la dernière copie. Que regarder : rclone lsf, avec SOUFFLE_BACKUP_REMOTE du fichier .env."
  elif [ -z "$name" ] || [ "$(hours_old "$name")" -gt "$dump_hours" ]; then
    problem copy "aucune copie récente des sauvegardes hors du VPS" \
      "La dernière a plus de $dump_hours heures, ou il n’y en a pas. Pourquoi : journalctl -t souffle-backup --since yesterday."
  fi
}

# Nothing to watch, and nobody to tell, before the api's first start (.env is Mathis's, apps/api/deploy/COOLIFY.md).
[ -f "$api_dir/.env" ] || { echo "Souffle is not started on this VPS yet" && exit 0; }
exec 7>/run/souffle-guard.lock
flock -n 7 || exit 0 # a look by hand while the timer's runs
choose_notes
readonly notes told="$notes/told" counts="$notes/restarts"
mkdir -p "$told" "$counts"
look_at_disks
look_at_memory
look_at_containers
look_at_dumps
tell_what_is_over
date -u +%Y-%m-%dT%H:%MZ >"$notes/last-look"
echo "looked: ${#seen[@]} problems"
exit "$trouble"
