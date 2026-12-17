#!/bin/bash
# Where Souffle stands on this VPS, in one screen: what is online, the last deploy, the containers, the disks, the dumps,
# the guard, the last errors of the api. Run as root: sudo souffle-status. Installed by install.sh as
# /usr/local/sbin/souffle-status. Read only, and fit to be pasted anywhere: no secret, no address, no one's text. Of what a
# build prints, only the hour and the module of an error are shown. See README.md, « What watches it ».
set -uo pipefail
export LC_ALL=C PATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin
# shellcheck source-path=SCRIPTDIR source=facts.sh
. /usr/local/lib/souffle/facts.sh || exit
[ "$(id -u)" = 0 ] || { echo "ERROR: run it as root" >&2 && exit 1; }

part() { printf '\n%s\n' "$1"; }
row() { printf '  %-16s %s\n' "$1" "$2"; }

online() {
  local target tag at left
  while read -r target tag; do row "$target" "$tag"; done < <(/usr/local/sbin/souffle-deploy-apply version)
  read -r at target tag left 2>/dev/null <"$state/last" || { row "last deploy" "none since souffle-status is installed" && return; }
  [ "$left" = 0 ] && left="went through" || left="refused or taken back (status $(shown "$left"))"
  row "last deploy" "$(shown "$target") $(shown "$tag") $left, $at"
}

containers() {
  local all folder service status health restarts id used
  all="$(services)" || { row "Docker" "does not answer" && return; }
  while read -r folder service; do
    read -r status health restarts id < <(standing "$folder" "$service") || { row "$service" "not read" && continue; }
    used="$(timeout -k 5 20 docker stats --no-stream --format '{{.MemUsage}}' "$id" 2>/dev/null | tr -cd '0-9A-Za-z./ ' | head -c 40)"
    row "$service" "$status, health $health, $restarts restarts, memory ${used:-not read}"
  done <<<"$all"
}

disk() { # disk <name> <folder>
  row "$1" "$(timeout 10 df -hP "$2" | awk 'NR == 2 { print $5 " of " $2 " used, " $4 " free" }')"
}
machine() {
  if mountpoint -q "$store"; then disk "Souffle's disk" "$store"; else row "Souffle's disk" "NOT MOUNTED"; fi
  disk "the VPS's disk" /
  row "memory" "$(available_mib) MiB available"
  row "swap" "$(awk '$1 == "SwapTotal:" { all = $2 } $1 == "SwapFree:" { free = $2 }
    END { print int((all - free) / 1024) " of " int(all / 1024) " MiB used" }' /proc/meminfo)"
}

dump() { # dump <name> <dump or nothing>
  if [ -n "$2" ]; then row "$1" "the newest is $(hours_old "$2") h old"; else row "$1" "NONE"; fi
}
dumps() {
  local remote name
  [ -f "$api_dir/.env" ] || { row "dumps" "Souffle is not started on this VPS yet" && return; }
  dump "here" "$(newest_here)"
  remote="$(api_setting SOUFFLE_BACKUP_REMOTE)"
  if [ -z "$remote" ]; then
    row "off the VPS" "NO COPY: SOUFFLE_BACKUP_REMOTE is not set"
  elif name="$(newest_away "$remote")"; then
    dump "off the VPS" "$name"
  else
    row "off the VPS" "does not answer"
  fi
}

guard() {
  local open notes="$notes_on_disk"
  [ ! -d "$notes_in_memory" ] || notes="$notes_in_memory"
  row "last look" "$(cat "$notes/last-look" 2>/dev/null || echo never)"
  open="$(find "$notes/told" -type f -printf '%f ' 2>/dev/null)"
  row "open problems" "${open:-none}"
}

# The api's own lines: « <hour> ERROR <module>: <words> », with « request{method=… route=… account_id=…}: » before the
# module inside a request. The words stay on the VPS (docker compose logs), and so does
# any line that is not shaped so: a bad build prints what it wants there.
errors() {
  local found
  found="$(ask_compose "$api_dir" logs --no-color --no-log-prefix --since 24h souffle-api | head -c 20000000 | sed -E 's/\x1b?\[[0-9;]*m//g' |
    sed -nE 's/^([0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9]{2}:[0-9]{2}):[0-9.]+Z +ERROR (request\{method=[^ ]+ route=[^ ]+( account_id=[^ ]+)?\}: )?(souffle_api[a-z_:]{0,80}[a-z]): .*/\1 \4/p')"
  [ -n "$found" ] || { row "none" "" && return; }
  awk '{ count[$2]++; last[$2] = $1 } END { for (module in count) print count[module], module, last[module] }' <<<"$found" |
    sort -rn | head -n 10 | while read -r count module last; do row "$count times" "$module, last at ${last}Z"; done
}

echo "Souffle on this VPS, $(date -u +'%Y-%m-%d %H:%M') UTC"
part "Online"; online
part "Containers"; containers
part "Disks and memory"; machine
part "Dumps"; dumps
part "Guard"; guard
part "Errors of the api, last 24 hours (their words: docker compose logs souffle-api, in $api_dir)"; errors
