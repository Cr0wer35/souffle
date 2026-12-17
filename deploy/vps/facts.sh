# What this VPS says of Souffle, read and never changed. Sourced by apply.sh, guard.sh and status.sh; installed by
# install.sh as /usr/local/lib/souffle/facts.sh. A build runs in the containers: what Docker quotes of one goes through
# shown(), and nothing a container says is read here.
# shellcheck shell=bash disable=SC2034 # read by the scripts that source it
readonly config=/etc/souffle-deploy.conf
readonly state=/var/lib/souffle-deploy
readonly api_dir=/opt/souffle/deploy web_dir=/opt/souffle/web
readonly store=/var/lib/souffle # Souffle's own disk (install.sh)
readonly notes_on_disk=/var/lib/souffle-guard notes_in_memory=/run/souffle-guard # of guard.sh; the second while the disk is full

value() { # value <file> <name>: the last NAME= of a file, empty without it or without the file
  { sed -n "s/^$2=//p" "$1" 2>/dev/null || true; } | tail -n 1
}
shown() { # a word of Docker or of a build, printed only if it looks like a tag
  if [ -z "$1" ]; then echo none; elif [[ "$1" =~ ^[A-Za-z0-9._-]{1,40}$ ]]; then echo "$1"; else echo unreadable; fi
}

used_percent() { timeout 10 df -P "$1" | awk 'NR == 2 { sub("%", "", $5); print $5 }'; } # used_percent <folder>
available_mib() { awk '$1 == "MemAvailable:" { print int($2 / 1024) }' /proc/meminfo; }

ask_compose() { # ask_compose <folder of a compose.yaml> <docker compose arguments>: cut after 20 s
  (cd "$1" && shift && timeout -k 5 20 docker compose "$@" </dev/null 2>/dev/null)
}
api_setting() { ask_compose "$api_dir" config --environment | sed -n "s/^$1=//p"; } # as backup.sh reads .env

# Souffle's containers that must run, « <folder> <service> » one per line: those of the api's compose files but the
# migrations, which end, and the site's once it has been put in place.
services() {
  local names
  names="$(ask_compose "$api_dir" config --services)" || return
  sed -n "/^souffle-migrate$/d; s|^[a-z-]*$|$api_dir &|p" <<<"$names" | sort
  [ ! -f "$web_dir/.env" ] || echo "$web_dir souffle-web"
}

# standing <folder> <service>: « <state> <health> <restarts> <id> », « missing none 0 none » when there is no container.
standing() {
  local id status health restarts
  id="$(ask_compose "$1" ps -aq "$2")" || return
  [ -n "$id" ] || { echo "missing none 0 none" && return; }
  read -r status health restarts < <(timeout -k 5 20 docker inspect -f \
    '{{.State.Status}} {{with .State.Health}}{{.Status}}{{else}}none{{end}} {{.RestartCount}}' "$id" 2>/dev/null) || return
  echo "$(shown "$status") $(shown "$health") $(shown "$restarts") $(shown "${id:0:12}")"
}

newest() { grep -E '^souffle-[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9]{6}Z\.dump$' | sort | tail -n 1; } # among the names on stdin
newest_here() { # the newest dump on this VPS: complete, since backup.sh names it so once it has read it whole
  local folder
  folder="$(api_setting SOUFFLE_BACKUP_DIR)"
  find "${folder:-/var/backups/souffle}" -maxdepth 1 -type f -size +0 -printf '%f\n' | newest
}
newest_away() { # newest_away <rclone target>: the newest copy off this VPS; its status, 0 with nothing there
  local names
  names="$(timeout -k 5 120 rclone lsf --files-only "$1" </dev/null 2>/dev/null)" || return
  newest <<<"$names" || true
}
hours_old() { # hours_old <dump>: by the date in its name
  local at="${1:8:17}"
  echo $((($(date +%s) - $(date -u -d "${at:0:10} ${at:11:2}:${at:13:2}:${at:15:2}" +%s)) / 3600))
}
