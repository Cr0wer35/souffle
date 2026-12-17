#!/bin/bash
# Lets GitHub Actions deploy Souffle on this VPS, and nothing more, and watches it from there: a user `souffle-deploy` whose only key runs
# souffle-deploy-gate, which runs souffle-deploy-apply through sudo. Run as root from a clone or a copy of this folder,
# once, then again after any change to a script of it (CI never changes them):
#   ./install.sh '<the ssh-ed25519 public key of DEPLOY_SSH_KEY>' [site domain, trysouffle.com by default]
# It also makes Souffle's own disk, once: a filesystem of a fixed size (10 GB), where Postgres's data and the dumps
# live, so that Souffle can never fill the disk other projects share. Then, when the VPS has no swap, a swap file of 2 GB;
# and the guard, which looks every hour and writes to the admins (guard.sh).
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
# Souffle's own disk: a file of a fixed size holding a filesystem, mounted in $store, whose folder of dumps is also
# what /var/backups/souffle shows. SOUFFLE_STORE_MIB is for test.sh, which makes a small one.
store=/var/lib/souffle store_image=/var/lib/souffle.img store_mib="${SOUFFLE_STORE_MIB:-10240}"
backups=/var/backups/souffle
# The swap file, beside it. SOUFFLE_SWAP_MIB is for test.sh too.
swap=/var/lib/souffle.swap swap_mib="${SOUFFLE_SWAP_MIB:-2048}"

die() {
  echo "ERROR: $1" >&2
  exit 1
}

[ "$(id -u)" = 0 ] || die "run it as root"
# One key, no option of its own: the options are written here.
[[ "$key" =~ ^ssh-ed25519\ [A-Za-z0-9+/]+=*(\ [A-Za-z0-9@._+-]+)?$ ]] || die "expected one 'ssh-ed25519 AAAA… [comment]' line"
[[ "$domain" =~ ^[a-z0-9]([a-z0-9-]*[a-z0-9])?(\.[a-z0-9]([a-z0-9-]*[a-z0-9])?)+$ ]] || die "not a domain: $domain"
[[ "$store_mib" =~ ^[1-9][0-9]{1,5}$ ]] || die "SOUFFLE_STORE_MIB is not a number of MiB: $store_mib"
[[ "$swap_mib" =~ ^[1-9][0-9]{1,5}$ ]] || die "SOUFFLE_SWAP_MIB is not a number of MiB: $swap_mib"
for tool in sshd sudo visudo docker python3 flock timeout fallocate mkfs.ext4 mountpoint findmnt mkswap swapon sysctl systemctl; do
  command -v "$tool" >/dev/null || die "$tool is missing"
done
docker compose version >/dev/null 2>&1 || die "docker compose is missing"
# apply reads what it is sent with GNU tar, which refuses a compressed tar on stdin: another tar may not.
grep -q '^tar (GNU tar)' <<<"$(tar --version 2>/dev/null)" || die "GNU tar is missing: apply reads the tar it is sent with it"
[ -f /etc/ssh/ssh_host_ed25519_key.pub ] || die "this server has no ed25519 host key"

# sshd is not changed here, only read. Where it looks for this user's keys first: the key below is forced to the gate
# in ~/.ssh/authorized_keys, root's file in root's folder, and a key sshd would take from anywhere else has no gate.
settings="$(sshd -T -C "user=$user,host=github.com,addr=192.0.2.1" 2>/dev/null || sshd -T)"
setting() { sed -n "s/^$1 //p" <<<"$settings"; }
keys_read=no
for file in $(setting authorizedkeysfile); do
  case "$file" in
  .ssh/authorized_keys | %h/.ssh/authorized_keys | "$home/.ssh/authorized_keys") keys_read=yes ;;
  .ssh/authorized_keys2 | %h/.ssh/authorized_keys2 | "$home/.ssh/authorized_keys2") ;; # sshd's second file, removed below
  *) die "sshd also reads keys from $file (AuthorizedKeysFile): a key there would open more than the gate" ;;
  esac
done
[ "$keys_read" = yes ] || die "sshd does not read ~/.ssh/authorized_keys (AuthorizedKeysFile): the key would open nothing"

# Souffle's own disk. A file and not a quota: a quota needs the VPS's own filesystem to have been made or mounted for
# it (ext4's project quota is set on an unmounted filesystem, XFS's at mount), and this VPS is other projects' too; a
# file works on any of them, and its bound is the kernel's: past it a write fails, here and nowhere else. The space is
# taken now (fallocate), not as it fills: Souffle is sure of it, and the other projects see it gone from the start.
#
# First of all that is installed: an apply.sh in place without this disk would put Postgres's data on the shared one.
# The room for it and for the swap file is counted before either is made.

# add_to_fstab <line>: once, for the next start. The file is every project's: the line is added to a copy, on a line of
# its own even when the last one has no end, and the copy takes the file's place once findmnt has read it.
add_to_fstab() {
  local next
  if grep -qxF -e "$1" /etc/fstab; then return; fi
  next="$(mktemp /etc/fstab.souffle.XXXXXX)"
  cp -p /etc/fstab "$next"
  [ -z "$(tail -c 1 "$next")" ] || echo >>"$next"
  printf '%s\n' "$1" >>"$next"
  if ! findmnt --verify --tab-file "$next" >/dev/null 2>&1; then
    if findmnt --verify --tab-file /etc/fstab >/dev/null 2>&1; then
      rm -f "$next"
      die "/etc/fstab was left as it is: findmnt refuses it with this line: $1"
    fi
    echo "WARNING: /etc/fstab already had a fault, left as it was: findmnt --verify says which" >&2
  fi
  mv "$next" /etc/fstab
}
active_swap="$(swapon --show=NAME --noheadings)"
needed_mib=0
[ -e "$store_image" ] || needed_mib="$store_mib"
[ -n "$active_swap" ] || [ -e "$swap" ] || needed_mib=$((needed_mib + swap_mib))
rm -f "$store_image.new" "$swap.new" # cut on the way: begun again
free_mib="$(df -Pm "$(dirname "$store_image")" | awk 'NR == 2 { print $4 }')"
[ "$needed_mib" = 0 ] || [ "$free_mib" -gt $((needed_mib + 1024)) ] ||
  die "Souffle's disk and the swap file take $needed_mib MiB and leave 1024: $free_mib are free"

if ! mountpoint -q "$store"; then
  if [ ! -e "$store_image" ]; then
    # Under another name until it holds a filesystem: what was cut on the way is never mounted.
    fallocate -l "${store_mib}M" "$store_image.new" || { rm -f "$store_image.new"; die "$store_mib MiB could not be set aside in $store_image"; }
    chmod 600 "$store_image.new"
    mkfs.ext4 -q -F -m 0 -E nodiscard -L souffle "$store_image.new" # else it gives the space back at once
    mv "$store_image.new" "$store_image"
  fi
  install -d -o root -g root -m 755 "$store"
  # Before Docker at each start: Postgres's volume is a folder of it. « nofail »: a VPS that starts without it stays
  # reachable, and nothing of Souffle writes then (data-volume.sh and backup.sh both check where they write).
  # « X-fstrim.notrim »: Ubuntu's weekly fstrim would give back to the VPS what is free in this disk.
  add_to_fstab "$store_image $store ext4 loop,nofail,X-fstrim.notrim,x-systemd.before=docker.service 0 2"
  mount "$store"
fi
# Every block of it is Souffle's, at each run: a hole is space another project may take, and a write there then fails
# under Postgres. What the disk holds is not touched.
fallocate -l "$(stat -c %s "$store_image")" "$store_image" || die "the whole of $store_image could not be set aside"
install -d -o root -g root -m 755 "$store/postgres"
install -d -o root -g root -m 700 "$store/backups" "$backups"
if ! mountpoint -q "$backups"; then
  [ -z "$(ls -A "$backups")" ] || die "$backups holds files: move them to $store/backups, then run this again"
  add_to_fstab "$store/backups $backups none bind,nofail,x-systemd.requires-mounts-for=$store 0 0"
  mount "$backups"
fi

# Swap, so that a peak of memory slows this VPS instead of having the kernel kill a container, whoever's. Only when it has
# none: what another project set is not changed. Souffle's own containers never use it: their cap on memory and on
# memory with swap is the same (memswap_limit, in the compose files). « swappiness » is the whole VPS's: at 10 the kernel
# swaps when it must, not by habit.
case "$active_swap" in
"" | "$swap")
  if [ ! -e "$swap" ]; then
    fallocate -l "${swap_mib}M" "$swap.new" || { rm -f "$swap.new"; die "$swap_mib MiB could not be set aside in $swap"; }
    chmod 600 "$swap.new"
    mkswap "$swap.new" >/dev/null
    mv "$swap.new" "$swap"
  fi
  printf '# Written by deploy/vps/install.sh, with the swap file %s.\nvm.swappiness = 10\n' "$swap" >/etc/sysctl.d/60-souffle-swap.conf
  sysctl -q -p /etc/sysctl.d/60-souffle-swap.conf
  [ -n "$active_swap" ] || swapon "$swap" || die "the swap file $swap is refused by swapon"
  add_to_fstab "$swap none swap sw,nofail 0 0"
  said_of_swap="$swap"
  ;;
*) said_of_swap="this VPS already had some, left as it is" ;;
esac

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
rm -f "$home/.ssh/authorized_keys2"

# What this VPS says of Souffle, read by the three scripts after it.
install -d -o root -g root -m 755 /usr/local/lib/souffle
install -o root -g root -m 644 facts.sh /usr/local/lib/souffle/facts.sh
install -o root -g root -m 755 gate.sh /usr/local/sbin/souffle-deploy-gate
install -o root -g root -m 755 apply.sh /usr/local/sbin/souffle-deploy-apply
# Run by apply only, as `python3 -I`: what reads a build's image.tar before Docker is given anything.
install -o root -g root -m 755 image.py /usr/local/sbin/souffle-deploy-image
install -d -o root -g root -m 755 /var/lib/souffle-deploy
# The guard, every hour; and where Souffle stands, for whoever asks.
install -o root -g root -m 755 guard.sh /usr/local/sbin/souffle-guard
install -o root -g root -m 755 status.sh /usr/local/sbin/souffle-status
install -o root -g root -m 644 souffle-guard.service souffle-guard.timer /etc/systemd/system/
systemctl daemon-reload
systemctl -q enable --now souffle-guard.timer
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

# Say if sshd would keep the user out.
[ "$(setting pubkeyauthentication)" != no ] || echo "WARNING: sshd refuses keys (PubkeyAuthentication no)" >&2
for list in allowusers allowgroups; do
  allowed="$(setting "$list")"
  if [ -n "$allowed" ] && ! grep -qw -e "$user" <<<"$allowed"; then
    echo "WARNING: sshd's ${list} does not name $user: add it, or GitHub is refused" >&2
  fi
done
! grep -qw -e "$user" <<<"$(setting denyusers)" || echo "WARNING: sshd's DenyUsers names $user" >&2

echo "installed: $user may run souffle-deploy-gate, and through it souffle-deploy-apply; site domain $domain"
echo "Souffle's disk: $(df -Pm "$store" | awk 'NR == 2 { print $2 }') MiB in $store, for Postgres's data and the dumps ($backups)"
echo "Swap: $said_of_swap"
echo "The guard looks next at: $(systemctl show -p NextElapseUSecRealtime --value souffle-guard.timer) (souffle-status says where Souffle stands)"
echo "DEPLOY_KNOWN_HOSTS (the whole line below):"
printf 'souffle-vps %s\n' "$(cut -d ' ' -f 1,2 /etc/ssh/ssh_host_ed25519_key.pub)"
