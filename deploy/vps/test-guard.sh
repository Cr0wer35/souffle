#!/usr/bin/env bash
# Proves guard.sh and status.sh in a throwaway Ubuntu: what they say of a disk that fills, a container that falls or
# restarts, a dump too old, and when they say it again, or no more. Docker, rclone, df and the mail are stand-ins there,
# so that each can fail on demand; the timer, the real Docker and the real disk are proved by test.sh. Calls nothing
# outside. Usage: deploy/vps/test-guard.sh (Docker).
set -euo pipefail
cd "$(dirname "$0")"

name=souffle-guard-test
work="$(mktemp -d)"
trap 'docker rm -f "$name" >/dev/null 2>&1 || true; rm -rf "$work"' EXIT

box() { docker exec -i "$name" bash -euo pipefail -c "$1"; }
check() { # check <what> <expected> <actual>
  if [ "$2" != "$3" ]; then
    echo "FAILED: $1: expected '$2', got '$3'" >&2
    sed 's/^/  | /' "$work/out" >&2 2>/dev/null || true
    exit 1
  fi
  echo "ok: $1"
}
holds() { grep -qF -- "$1" "$work/out" && echo yes || echo no; }

docker rm -f "$name" >/dev/null 2>&1 || true
docker run -d --name "$name" --network none --tmpfs /var/lib/souffle-guard:size=256k ubuntu:24.04 sleep 3600 >/dev/null
box 'mkdir -p /usr/local/lib/souffle /opt/souffle/deploy /opt/souffle/web /fake/containers /fake/away /var/backups/souffle /var/lib/souffle/postgres /var/lib/souffle-deploy'
docker cp -q facts.sh "$name:/usr/local/lib/souffle/facts.sh"
docker cp -q guard.sh "$name:/usr/local/sbin/souffle-guard"
docker cp -q status.sh "$name:/usr/local/sbin/souffle-status"
# The stand-ins, driven by the files of /fake.
box 'cat >/usr/local/sbin/docker' <<'EOS'
#!/bin/bash
[ ! -e /fake/docker-is-down ] || exit 1
case "$*" in
"compose config --environment") cat /fake/environment ;;
"compose config --services") printf 'souffle-api\nsouffle-migrate\npostgres\n' ;;
"compose ps -aq "*) [ ! -e "/fake/containers/$4" ] || echo "id-$4" ;;
"compose logs "*) cat /fake/logs ;;
inspect*) cat "/fake/containers/${*: -1:1}" 2>/dev/null || cat "/fake/containers/$(sed 's/^id-//' <<<"${*: -1:1}")" ;;
stats*) echo '85.3MiB / 1GiB' ;;
*) echo "not expected: docker $*" >>/fake/unexpected && exit 64 ;;
esac
EOS
box 'cat >/usr/local/sbin/rclone' <<'EOS'
#!/bin/bash
[ ! -e /fake/rclone-is-down ] || exit 1
[ "$1 $2 $3" = "lsf --files-only away:souffle" ] || exit 64
ls /fake/away
EOS
box 'cat >/usr/local/sbin/df' <<'EOS'
#!/bin/bash
used="$(cat "/fake/used$(tr / - <<<"${*: -1:1}")")"
printf 'Filesystem Size Used Available Use%% Mounted\ndisk 10G 1G 9G %s%% /\n' "$used"
EOS
box 'printf "#!/bin/sh\n[ ! -e /fake/not-mounted ]\n" >/usr/local/sbin/mountpoint
  printf "#!/bin/sh\nprintf \"api 0123456789ab\\\\nadmin none\\\\nsite none\\\\n\"\n" >/usr/local/sbin/souffle-deploy-apply
  chmod 755 /usr/local/sbin/*'
box 'cat >/opt/souffle/deploy/alert.sh && chmod 755 /opt/souffle/deploy/alert.sh' <<'EOS'
#!/bin/bash
[ ! -e /fake/mail-is-down ] || exit 1
case "$1$2" in *[\"\\]* | *$'\n'*) echo "alert.sh takes no quote, backslash nor line break" >&2 && exit 64 ;; esac
echo "$1 | $2" >>/fake/mails
EOS
box 'echo 30 >/fake/used-; echo 40 >/fake/used-var-lib-souffle; : >/fake/environment; : >/fake/logs; echo "running healthy 0" | tee /fake/containers/souffle-api >/fake/containers/postgres'

dump() { box "touch -d '$1' /fake/date && n=souffle-\$(date -u -r /fake/date +%Y-%m-%dT%H%M%SZ).dump && echo x >$2/\$n"; } # dump <when> <folder>
look() { # look: the guard's status, then the subjects of the e-mails it sent, one after the other
  local status=0
  box ': >/fake/mails'
  box souffle-guard >"$work/out" 2>&1 || status=$?
  echo "$status $(box "sed 's/ | .*//; s/^Souffle : //' /fake/mails" | paste -sd ';' -)"
}
container() { box "echo '$2' >/fake/containers/$1"; } # container <service> <state health restarts>
later() { # later <hours>: what the guard noted happened that much earlier
  box "cd /var/lib/souffle-guard/told && for f in *; do awk -v s=$(($1 * 3600)) '{ \$1 -= s; print }' \"\$f\" >/fake/n && cat /fake/n >\"\$f\"; done"
}

# --- When it looks, and when it writes ----------------------------------------------------------------------------

check "nothing is looked at before Souffle is started" "0 " "$(look)"
check "  and it says so" yes "$(holds 'not started on this VPS yet')"
box 'touch /opt/souffle/deploy/.env'
check "a first install, healthy, without a dump yet: no e-mail" "0 " "$(look)"
box "touch -d '30 hours ago' /var/lib/souffle/postgres"
check "more than a day without any dump is said" "0 aucune sauvegarde sur le VPS" "$(look)"
dump '5 hours ago' /var/backups/souffle
check "the dump made: one look without the problem says nothing yet" "0 " "$(look)"
check "the second says it is over" "0 c’est fini, aucune sauvegarde sur le VPS" "$(look)"
check "then nothing more" "0 " "$(look)"

box 'echo 70 >/fake/used-var-lib-souffle'
check "Souffle's disk at 70 %" "0 le disque de Souffle est plein à plus de 70 %" "$(look)"
check "  how much, and where to read what to do" 1 "$(box 'grep -c "plein à 70 %. .*RUNNING.md, Backups" /fake/mails')"
check "  not told again an hour later" "0 " "$(look)"
later 24
check "  told again the next day" "0 le disque de Souffle est plein à plus de 70 %" "$(look)"
box 'echo 40 >/fake/used-var-lib-souffle' && look >/dev/null
box 'echo 70 >/fake/used-var-lib-souffle'
check "  gone for one look and back: the same problem, no e-mail" "0 " "$(look)"
box 'echo 66 >/fake/used-var-lib-souffle' && look >/dev/null
check "  just under the limit, look after look: not over yet" "0 " "$(look)"
box 'echo 40 >/fake/used-var-lib-souffle; touch /fake/mail-is-down' && look >/dev/null
check "over, but the mail service does not answer: said as failed" "1 " "$(look)"
box 'rm /fake/mail-is-down'
check "  and told at the next look" "0 c’est fini, le disque de Souffle est plein à plus de 70 %" "$(look)"

box 'echo 85 >/fake/used-; touch /fake/mail-is-down'
check "the VPS's disk at 85 %, the mail service away" "1 " "$(look)"
box 'rm /fake/mail-is-down'
check "  told at the next look" "0 le disque du VPS est plein à plus de 85 %" "$(look)"
box 'echo SOUFFLE_GUARD_ROOT_PERCENT=90 >/etc/souffle-deploy.conf' && look >/dev/null
check "  its limit is a setting" "0 c’est fini, le disque du VPS est plein à plus de 85 %" "$(look)"
box 'touch /fake/not-mounted'
check "Souffle's disk not mounted" "0 le disque de Souffle n’est pas monté" "$(look)"
box 'rm /fake/not-mounted' && look >/dev/null && look >/dev/null
box 'echo 30 >/fake/used-; echo SOUFFLE_GUARD_MEMORY_MIB=999999 >/etc/souffle-deploy.conf'
check "less memory than the limit" "0 le VPS manque de mémoire" "$(look)"
box 'rm /etc/souffle-deploy.conf' && look >/dev/null && look >/dev/null

# --- The containers -------------------------------------------------------------------------------------------------

container souffle-api 'running unhealthy 0'
check "an api that does not answer" "0 souffle-api ne répond plus à son contrôle" "$(look)"
container postgres 'exited none 0'
check "then Postgres too: the new problem only" "0 postgres ne tourne pas" "$(look)"
box 'exec 9>/run/souffle-deploy.lock; flock 9; souffle-guard' >"$work/out" 2>&1
check "while a deploy runs, the containers are left alone, neither wrong nor over" yes "$(holds 'not read: container.*')"
container souffle-api 'running healthy 0' && container postgres 'running healthy 0' && look >/dev/null
check "both back: each said once" "0 c’est fini, postgres ne tourne pas;c’est fini, souffle-api ne répond plus à son contrôle" "$(look)"
container souffle-api 'running healthy 2'
check "two restarts in an hour are not a loop" "0 " "$(look)"
container souffle-api 'running healthy 5'
check "three are" "0 souffle-api redémarre sans cesse" "$(look)"
check "  none since: not over at once" "0 " "$(look)"
check "  over at the next" "0 c’est fini, souffle-api redémarre sans cesse" "$(look)"
box 'rm /fake/containers/postgres'
check "a container that is gone" "0 postgres ne tourne pas" "$(look)"
container postgres 'running healthy 0' && look >/dev/null && look >/dev/null
box 'touch /opt/souffle/web/.env'
check "the site is watched once it is in place" "0 souffle-web ne tourne pas" "$(look)"
container souffle-web 'running healthy 0' && look >/dev/null && look >/dev/null
container souffle-web 'run"ning\nx healthy 0'
check "a word of Docker that is no word is not repeated" "0 1" "$(look | cut -c1-2)$(box 'grep -c "État unreadable" /fake/mails')"
container souffle-web 'running healthy 0' && look >/dev/null && look >/dev/null
box 'touch /fake/docker-is-down'
check "Docker does not answer: one e-mail, not one per container" "0 Docker ne répond pas sur le VPS" "$(look)"
box 'rm /fake/docker-is-down' && look >/dev/null && look >/dev/null

# --- The dumps ------------------------------------------------------------------------------------------------------

box 'echo SOUFFLE_BACKUP_REMOTE=away:souffle >/fake/environment'
check "no copy off the VPS" "0 aucune copie récente des sauvegardes hors du VPS" "$(look)"
dump '30 hours ago' /fake/away
later 24
check "a copy of 30 hours is none" "0 aucune copie récente des sauvegardes hors du VPS" "$(look)"
dump '5 hours ago' /fake/away && look >/dev/null
check "a copy of 5 hours ends it" "0 c’est fini, aucune copie récente des sauvegardes hors du VPS" "$(look)"
box 'touch /fake/rclone-is-down'
check "the storage does not answer" "0 la copie des sauvegardes hors du VPS ne répond pas" "$(look)"
box 'mkdir /fake/kept && mv /var/backups/souffle/* /fake/kept/'
check "no dump here any more: the copy is not looked at, so nothing says it is over" "0 aucune sauvegarde sur le VPS;0 " "$(look);$(look)"
box 'mv /fake/kept/* /var/backups/souffle/; rm /fake/rclone-is-down' && look >/dev/null
check "  both back: each is over, once" "0 c’est fini, la copie des sauvegardes hors du VPS ne répond pas;c’est fini, aucune sauvegarde sur le VPS" "$(look)"
box 'rm /var/backups/souffle/*' && look >/dev/null
dump '27 hours ago' /var/backups/souffle
box 'touch /var/backups/souffle/souffle-2999-01-01T000000Z.dump; echo x >/var/backups/souffle/souffle-2999-01-01T000000Z.dump.partial' && later 24
check "a dump of 27 hours; an empty file and one half written are no dump" "0 la dernière sauvegarde a plus de 26 heures" "$(look)"
check "nothing else was asked of Docker" "" "$(box 'cat /fake/unexpected 2>/dev/null || true')"

# --- The VPS's own disk full: nothing can be noted there ------------------------------------------------------------

box 'echo 100 >/fake/used-; dd if=/dev/zero of=/var/lib/souffle-guard/filling bs=1k 2>/dev/null || true'
check "the VPS's disk is full: told once" "0 le disque du VPS est plein à plus de 85 %" "$(look)"
check "  not at every look, nor what was told before" "0 " "$(look)"
check "  status reads the look just made" yes \
  "$(box 'souffle-status' >"$work/out" 2>&1; holds "$(box 'cat /run/souffle-guard/last-look')")"
box 'rm /var/lib/souffle-guard/filling /run/souffle-guard/filling; echo 30 >/fake/used-'
check "room again: what was noted meanwhile is known" "0 " "$(look)"
check "  and it is over, once" "0 c’est fini, le disque du VPS est plein à plus de 85 %;0 " "$(look);$(look)"
check "  noted on the disk again" "no" "$(box '[ -e /run/souffle-guard ] && echo yes || echo no')"

# --- status.sh ------------------------------------------------------------------------------------------------------

box "printf '2026-12-16T20:11Z api 0123456789ab 0\n' >/var/lib/souffle-deploy/last"
box 'cat >/fake/logs' <<'EOS'
2026-12-16T20:00:01.123456Z ERROR souffle_api::billing::refund: cus_secret camille@example.fr
[2m2026-12-16T21:00:01.123456Z[0m [31mERROR[0m [2msouffle_api::billing::refund[0m[2m:[0m a dictated text
2026-12-16T22:00:01.123456Z ERROR request{method=GET route=/v1/me account_id=0b0e8f1a-0000-4000-8000-000000000001}: souffle_api::http::error: a word of somebody
[2m2026-12-16T22:10:01.123456Z[0m [31mERROR[0m [1mrequest[0m[1m{[0m[3mmethod[0m[2m=[0mPOST [3mroute[0m[2m=[0m/v1/admin/feedback/{id}[1m}[0m[2m:[0m [2msouffle_api::http::error[0m[2m:[0m a word of somebody
2026-12-16T22:20:01.123456Z ERROR request{method=GET route=/a-route-of-anybody-}: not_ours::module: souffle_api::fake: no error of ours
2026-12-16T21:30:01.123456Z  INFO souffle_api: ERROR souffle_api::fake: no error
::error::owned ERROR souffle_api::billing: not a line of ours
EOS
box souffle-status >"$work/out" 2>&1
sed 's/^/  | /' "$work/out"
check "status says what is online, and the last deploy" "yes yes" \
  "$(holds 'api              0123456789ab') $(holds 'api 0123456789ab went through, 2026-12-16T20:11Z')"
check "  the containers, their memory" yes "$(holds 'running, health healthy, 0 restarts, memory 85.3MiB / 1GiB')"
check "  the age of the last dump and of its copy" "yes yes" "$(holds 'the newest is 27 h old') $(holds 'the newest is 5 h old')"
check "  what the guard found" yes "$(holds 'dump ')"
check "  the errors by module and hour" yes "$(holds '2 times          souffle_api::billing::refund, last at 2026-12-16T21:00Z')"
check "  those said inside a request too" yes "$(holds '2 times          souffle_api::http::error, last at 2026-12-16T22:10Z')"
check "  never their words, nor a line of another shape" "no no no no no no" \
  "$(holds cus_secret) $(holds example.fr) $(holds dictated) $(holds owned) $(holds somebody) $(holds anybody)"
box 'touch /fake/docker-is-down'
check "status with Docker away still answers" "0 yes" "$(box souffle-status >"$work/out" 2>&1 && echo 0) $(holds 'does not answer')"
echo "all good"
