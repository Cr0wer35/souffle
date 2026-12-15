#!/bin/bash
# Lets GitHub Actions deploy Souffle on this VPS, and nothing more: a user `souffle-deploy` whose only key runs
# souffle-deploy-gate, which runs souffle-deploy-apply through sudo. Run as root from a clone or a copy of this folder,
# once, then again after any change to gate.sh, apply.sh or image.py (CI never changes them):
#   ./install.sh '<the ssh-ed25519 public key of DEPLOY_SSH_KEY>' [site domain, trysouffle.com by default]
# Run again, it puts everything back as below. Its last line is the value of DEPLOY_KNOWN_HOSTS. See README.md.
set -euo pipefail
export LC_ALL=C
cd "$(dirname "$0")"

usage="usage: install.sh '<ssh-ed25519 public key>' [site domain]"
user=souffle-deploy
home="/home/$user"
key="${1:?$usage}"
domain="${2:-trysouffle.com}"
config=/etc/souffle-deploy.conf

die() {
  echo "ERROR: $1" >&2
  exit 1
}

[ "$(id -u)" = 0 ] || die "run it as root"
# One key, no option of its own: the options are written here.
[[ "$key" =~ ^ssh-ed25519\ [A-Za-z0-9+/]+=*(\ [A-Za-z0-9@._+-]+)?$ ]] || die "expected one 'ssh-ed25519 AAAA… [comment]' line"
[[ "$domain" =~ ^[a-z0-9]([a-z0-9-]*[a-z0-9])?(\.[a-z0-9]([a-z0-9-]*[a-z0-9])?)+$ ]] || die "not a domain: $domain"
for tool in sshd sudo visudo docker python3 flock; do
  command -v "$tool" >/dev/null || die "$tool is missing"
done
docker compose version >/dev/null 2>&1 || die "docker compose is missing"
[ -f /etc/ssh/ssh_host_ed25519_key.pub ] || die "this server has no ed25519 host key"

# The user: no password (« * », not a locked « ! »: sshd refuses a locked account when PAM is off), no group of its own
# beyond its primary one (never docker, which is root), /bin/sh because sshd runs the forced command through it.
if ! id "$user" >/dev/null 2>&1; then
  useradd --system --user-group --no-create-home --home-dir "$home" --shell /bin/sh "$user"
fi
usermod --home "$home" --shell /bin/sh --password '*' --groups '' "$user"
# Its key, which it cannot change: everything is root's.
install -d -o root -g root -m 755 "$home" "$home/.ssh"
tmp="$(mktemp)"
trap 'rm -f "$tmp"' EXIT
printf 'restrict,command="/usr/local/sbin/souffle-deploy-gate" %s\n' "$key" >"$tmp"
install -o root -g root -m 644 "$tmp" "$home/.ssh/authorized_keys"

install -o root -g root -m 755 gate.sh /usr/local/sbin/souffle-deploy-gate
install -o root -g root -m 755 apply.sh /usr/local/sbin/souffle-deploy-apply
# Run by apply only, as `python3 -I`: what reads a build's image.tar before Docker is given anything.
install -o root -g root -m 755 image.py /usr/local/sbin/souffle-deploy-image
install -d -o root -g root -m 755 /var/lib/souffle-deploy
# The site's domain is read here, never taken from the command: the other lines of the file stay.
{
  grep -v '^SOUFFLE_WEB_DOMAIN=' "$config" 2>/dev/null || true
  printf 'SOUFFLE_WEB_DOMAIN=%s\n' "$domain"
} >"$tmp"
install -o root -g root -m 644 "$tmp" "$config"

# One command as root, with any of the four first words; apply checks the rest.
apply=/usr/local/sbin/souffle-deploy-apply
cat >"$tmp" <<EOF
# Written by deploy/vps/install.sh: $user may run $apply as root, nothing else.
Defaults:$user !requiretty
$user ALL=(root) NOPASSWD: $apply version, $apply api *, $apply admin *, $apply site *
EOF
visudo -cqf "$tmp" || die "sudoers drop-in refused by visudo"
install -o root -g root -m 440 "$tmp" /etc/sudoers.d/souffle-deploy
grep -qF "$apply" <<<"$(sudo -l -U "$user")" || die "sudo does not read /etc/sudoers.d: add '@includedir /etc/sudoers.d' with visudo"

# sshd is not changed here, only read: say if it would keep the user out.
settings="$(sshd -T -C "user=$user,host=github.com,addr=192.0.2.1" 2>/dev/null || sshd -T)"
setting() { sed -n "s/^$1 //p" <<<"$settings"; }
[ "$(setting pubkeyauthentication)" != no ] || echo "WARNING: sshd refuses keys (PubkeyAuthentication no)" >&2
for list in allowusers allowgroups; do
  allowed="$(setting "$list")"
  if [ -n "$allowed" ] && ! grep -qw -e "$user" <<<"$allowed"; then
    echo "WARNING: sshd's ${list} does not name $user: add it, or GitHub is refused" >&2
  fi
done
! grep -qw -e "$user" <<<"$(setting denyusers)" || echo "WARNING: sshd's DenyUsers names $user" >&2

echo "installed: $user may run souffle-deploy-gate, and through it souffle-deploy-apply; site domain $domain"
echo "DEPLOY_KNOWN_HOSTS (the whole line below):"
printf 'souffle-vps %s\n' "$(cut -d ' ' -f 1,2 /etc/ssh/ssh_host_ed25519_key.pub)"
