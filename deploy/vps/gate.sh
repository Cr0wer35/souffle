#!/bin/bash
# The only thing the `souffle-deploy` user can run over SSH: its authorized_keys line forces this script
# (`restrict,command=…`), whatever the client asks. Installed root-owned as /usr/local/sbin/souffle-deploy-gate by
# install.sh. It reads the command asked in SSH_ORIGINAL_COMMAND, lets through four exact forms and hands them, with
# stdin, to the one command sudo allows: souffle-deploy-apply, which checks them again. See README.md.
#   version             what runs now
#   api <tag>           the image and the files of apps/api/deploy, a tar on stdin
#   admin <tag>         the pages of the back office, a tar on stdin
#   site <tag> <domain> the pages of the site, its compose.yaml and its Caddyfile, a tar on stdin; the domain must be
#                       the configured one
set -euo pipefail
export LC_ALL=C # [a-z] means a to z, whatever locale the client sent
PATH=/usr/sbin:/usr/bin:/sbin:/bin

readonly apply=/usr/local/sbin/souffle-deploy-apply
readonly config=/etc/souffle-deploy.conf
readonly tag_re='^[0-9a-f]{7,12}(-[0-9]{12})?$'

refuse() {
  echo "refused: $1" >&2
  exit 64
}

command="${SSH_ORIGINAL_COMMAND:-}"
[ -n "$command" ] || refuse "no command (this key opens no shell)"
[ "${#command}" -le 80 ] || refuse "command too long"
[[ "$command" =~ ^[a-z0-9.\ -]+$ ]] || refuse "unexpected characters"
read -r -a words <<<"$command"
# One space between words, nothing before or after: the words are exactly what was sent.
[ "${words[*]}" = "$command" ] || refuse "unexpected spacing"

case "${words[0]}:${#words[@]}" in
version:1)
  exec sudo -n "$apply" version </dev/null
  ;;
api:2 | admin:2)
  [[ "${words[1]}" =~ $tag_re ]] || refuse "bad tag"
  exec sudo -n "$apply" "${words[0]}" "${words[1]}"
  ;;
site:3)
  [[ "${words[1]}" =~ $tag_re ]] || refuse "bad tag"
  domain="$(sed -n 's/^SOUFFLE_WEB_DOMAIN=//p' "$config")"
  [ -n "$domain" ] && [ "${words[2]}" = "$domain" ] || refuse "not the site's domain"
  exec sudo -n "$apply" site "${words[1]}" "${words[2]}"
  ;;
*)
  refuse "unknown command"
  ;;
esac
