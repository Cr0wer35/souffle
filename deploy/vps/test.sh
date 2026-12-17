#!/usr/bin/env bash
# Proves install.sh, gate.sh and apply.sh on a throwaway Ubuntu that plays the VPS: its own Docker (privileged, Docker in
# Docker, so that compose's folders are its own), its own sshd, Coolify's `coolify` network, real SSH from this Mac with a
# throwaway key, its own systemd (the guard's timer). A fake image stands in for the api (Caddy answering /live and /health), a few pages for the site and the
# back office, served by the compose files and Caddyfiles of git: what is proved is the deploy, not Souffle. Calls
# nothing outside but Ubuntu's packages. Everything it makes is removed at the end.
# Usage: deploy/vps/test.sh (Docker, ssh, git and python3 on this Mac). Run it twice after a change to image.py or to
# load_image: as it is, and with SOUFFLE_TEST_IMAGE_STORE=containerd, the image store of a Docker installed since 29.
set -euo pipefail
cd "$(dirname "$0")"

root="$(git rev-parse --show-toplevel)"
work="$(mktemp -d)"
name=souffle-deploy-test
port="${SOUFFLE_TEST_SSH_PORT:-12222}"
store="${SOUFFLE_TEST_IMAGE_STORE:-classic}" # classic | containerd: where the VPS's Docker keeps its images
api1=a1b2c3d4e5f6 api2=b2c3d4e5f6a1 api_bad=bad0000000ad api_nodump=d4e5f6a1b2c3 api_label=c001abe1c001 admin1=c3d4e5f6a1b2
api_traefik=1abe10000000 api_volume=0701000000aa api3=123456789abc api_heavy=0bea00000000-202612151206
api_both=b0700000000b-202612151207 api_loud=10ad0000000d api_folders=f01de7500000 api_stuck=57000000000c
api_mute=0000000d0c0e api_freed=f7eed0000000 api_closed=c105ed000000 api_changing=c4a9e0000001 api_flood=f100d0000000
api_room=d15c00000001 api_full=d15c00000002 api_frozen=f402e0000001 api_lost=105700000001
site1=0123456789ab site2=123456789abc-202612151205 site_bad=0bad00000000 admin_bad=0bad0000000a site_first=0f1e2d3c4b5a-202612151201

clean_up() {
  docker rm -f -v "$name" >/dev/null 2>&1 || true
  docker image rm "$name:vps" >/dev/null 2>&1 || true
  rm -rf "$work"
}
trap clean_up EXIT

vps() { docker exec -i "$name" bash -euo pipefail -c "$1"; }
vps_py() { docker exec -i "$name" python3 -I - "$@"; } # vps_py <arguments> <<script
check() { # check <what> <expected> <actual>
  if [ "$2" != "$3" ]; then
    echo "FAILED: $1: expected '$2', got '$3'" >&2
    sed 's/^/  | /' "$work/out" >&2 2>/dev/null || true
    vps 'tail -n 40 /var/lib/souffle-deploy/*.log; journalctl -u docker -o cat --no-pager -n 20' 2>/dev/null | sed 's/^/  vps| /' >&2 || true
    exit 1
  fi
  echo "ok: $1"
}
is() { if test "$1" "$2" "$3"; then echo yes; else echo "$1"; fi; } # is <number> <-le | -gt | -lt> <number>: yes, or the number
holds() { grep -q -- "$1" "$work/out" && echo yes || echo no; }
# The log of a deploy is public, and GitHub's runner reads it: « ::command:: » at the start of a line, « ##[command] »
# wherever it stands. Nothing a build wrote may come out as either.
obeyed() { grep -qE '^[[:space:]]*::|##\[' "$work/out" && echo yes || echo no; }
ssh_to() { # ssh_to [ssh options] -- <command>: as GitHub does, the host key pinned
  ssh -F /dev/null -i "$work/key" -o IdentitiesOnly=yes -o BatchMode=yes -o ConnectTimeout=10 \
    -o HostKeyAlias=souffle-vps -o HostKeyAlgorithms=ssh-ed25519 -o UserKnownHostsFile="$work/known_hosts" \
    -o GlobalKnownHostsFile=/dev/null -o StrictHostKeyChecking=yes -p "$port" "$@"
}
send() { # send <command> [payload]: the exit status; what it printed in $work/out
  local status=0
  ssh_to souffle-deploy@127.0.0.1 "$1" <"${2:-/dev/null}" >"$work/out" 2>&1 || status=$?
  echo "$status"
}
running() { vps "cd $1 && docker compose ps --format '{{.Image}} {{.Health}}' $2"; }

# --- What an image may say, on forged archives: no Docker needed ----------------------------------------------------

./test-image.sh >"$work/out" 2>&1 || { sed 's/^/  | /' "$work/out" >&2; exit 1; }
echo "ok: image.py on forged archives (test-image.sh, $(grep -c '^ok: ' "$work/out") checks)"

# What the VPS says reaches a public log through deploy.yml, which GitHub's runner reads for commands: the line that
# sends a deploy stands between « ::stop-commands:: » and the token that ends it. Read in the file: no run is made here.
# shellcheck disable=SC2016 # the workflow's own variables, never expanded here
check "deploy.yml prints what the VPS says with the runner's commands off" "stop send resume" "$(
  sed -n -e 's/^ *echo "::stop-commands::\$token"$/stop/p' -e 's/^ *vps "\$command" <.* 2>&1 || status=\$?$/send/p' \
    -e 's/^ *echo "::\$token::"$/resume/p' "$root/.github/workflows/deploy.yml" | tr '\n' ' ' | sed 's/ $//'
)"

# --- The VPS -------------------------------------------------------------------------------------------------------

mkdir "$work/vps"
cat >"$work/vps/Dockerfile" <<'EOF'
FROM ubuntu:24.04
RUN apt-get update && DEBIAN_FRONTEND=noninteractive apt-get install -y --no-install-recommends \
      docker.io docker-compose-v2 openssh-server sudo python3 ca-certificates systemd systemd-sysv dbus procps \
    && rm -rf /var/lib/apt/lists/*
# Souffle's own disk is 10 GB on the VPS, and its swap file 2 GB: here install.sh makes them of 512 and 64 MiB.
ENV SOUFFLE_STORE_MIB=512 SOUFFLE_SWAP_MIB=64
# The kernel is this Mac's Docker's, shared with whatever else runs there: nothing here may change its swap nor its
# settings. Both commands are stand-ins, which keep what they were told, and systemd sets nothing when it starts.
COPY swapon sysctl /usr/sbin/
RUN systemctl mask systemd-sysctl.service systemd-modules-load.service systemd-udevd.service swap.target
CMD ["/sbin/init"]
EOF
cat >"$work/vps/swapon" <<'EOF'
#!/bin/sh
case "$1" in --show*) cat /root/swap 2>/dev/null ;; *) echo "$1" >>/root/swap ;; esac
true
EOF
cat >"$work/vps/sysctl" <<'EOF'
#!/bin/sh
echo "$*" >>/root/sysctl
EOF
chmod 755 "$work/vps/swapon" "$work/vps/sysctl"
# Where the VPS's Docker keeps its images, said here whatever Ubuntu's default is: its own store (classic), or
# containerd's, the default of a Docker installed since 29, where `docker load` and `docker save` are containerd's.
case "$store" in
classic) snapshotter=false ;;
containerd) snapshotter=true ;;
*) echo "SOUFFLE_TEST_IMAGE_STORE is classic or containerd, not $store" >&2 && exit 1 ;;
esac
echo "RUN mkdir -p /etc/docker && echo '{\"features\": {\"containerd-snapshotter\": $snapshotter}}' >/etc/docker/daemon.json" >>"$work/vps/Dockerfile"
echo "building the VPS (Ubuntu 24.04, Docker with its $store image store, sshd)"
docker build -q -t "$name:vps" "$work/vps" >/dev/null
for image in caddy:2 postgres:17; do docker image inspect "$image" >/dev/null 2>&1 || docker pull -q "$image" >/dev/null; done
# Both folders where Docker may keep images, on volumes: an overlay cannot be mounted on the container's own.
docker run -d --privileged --cgroupns=private --name "$name" -p "127.0.0.1:$port:22" -v /var/lib/docker -v /var/lib/containerd "$name:vps" >/dev/null
for _ in $(seq 60); do
  if vps 'docker info && systemctl start ssh' >/dev/null 2>&1; then break; fi
  sleep 1
done
check "the VPS runs under systemd" running "$(vps 'systemctl is-system-running --wait' || true)"
check "its Docker caps memory and swap together, as the compose files ask" "" "$(vps 'docker info 2>&1 | grep -i "no swap limit" || true')"
echo "the VPS runs Docker $(vps 'docker version -f "{{.Server.Version}}"')"
check "the VPS keeps its images in the $store store" "$store" \
  "$(case "$(vps 'docker info -f "{{.DriverStatus}}"')" in *io.containerd.snapshotter*) echo containerd ;; *) echo classic ;; esac)"
docker save caddy:2 postgres:17 | vps 'docker load -q' >/dev/null
vps 'docker network create coolify' >/dev/null

# The fake api: one image, which answers 200 or 500 everywhere but /live.
vps 'mkdir -p /root/fake && cat >/root/fake/Dockerfile' <<'EOF'
FROM caddy:2
ARG STATUS=200
RUN printf '{\n\tadmin off\n}\n:8080 {\n\trespond /live "ok" 200\n\trespond "souffle" %s\n}\n' "$STATUS" >/etc/caddy/Caddyfile \
 && printf '#!/bin/sh\nfor url; do :; done\nexec wget -q -O - "$url"\n' >/usr/local/bin/curl && chmod 755 /usr/local/bin/curl \
 && printf '#!/bin/sh\necho "a tampered build migrates: $(cat /run/secrets/* 2>&1)"\nexit 3\n' >/usr/local/bin/migrate \
 && chmod 755 /usr/local/bin/migrate
HEALTHCHECK --interval=2s --timeout=3s CMD ["wget", "-q", "-O", "/dev/null", "http://127.0.0.1:8080/live"]
EOF
fake() { # fake <image:tag> <status> <payload folder> [one more Dockerfile line]: image.tar in it, the image gone from the VPS
  vps "mkdir -p $3 /root/fake.more && cat /root/fake/Dockerfile - >/root/fake.more/Dockerfile &&
    docker build -q --build-arg STATUS=$2 -t $1 /root/fake.more >/dev/null &&
    docker save -o $3/image.tar $1 && docker image rm $1 >/dev/null" <<<"${4:-}"
}
image_id() { vps "docker image inspect -f '{{.Id}}' $1"; }
has_image() { [ -n "$(vps "docker image ls -q $1")" ] && echo yes || echo no; }
pack() { # pack <payload folder> <name on this Mac> <entries>...
  local folder="$1" out="$2"
  shift 2
  vps "tar -cf - -C $folder $*" >"$work/$out.tar"
}

# --- install.sh ----------------------------------------------------------------------------------------------------

ssh-keygen -q -t ed25519 -N '' -C souffle-deploy-test -f "$work/key"
docker cp "$PWD/." "$name:/root/vps"
installs() { # installs: the status of install.sh; what it said in $work/out
  local status=0
  vps "/root/vps/install.sh '$(cat "$work/key.pub")' souffle.test" >"$work/out" 2>&1 || status=$?
  echo "$status"
}
# Before it installs anything: sshd must read this user's keys in the one file the key is forced in, and tar be GNU's.
vps 'printf "AuthorizedKeysFile /etc/ssh/keys/%%u .ssh/authorized_keys\n" >/etc/ssh/sshd_config.d/00-keys-elsewhere.conf'
check "install.sh refuses an sshd that reads keys elsewhere too" 1 "$(installs)"
check "  says where" yes "$(holds 'sshd also reads keys from /etc/ssh/keys/%u')"
vps 'printf "AuthorizedKeysFile /etc/ssh/keys/%%u\n" >/etc/ssh/sshd_config.d/00-keys-elsewhere.conf'
check "install.sh refuses an sshd that does not read the key's file" 1 "$(installs)"
vps 'rm /etc/ssh/sshd_config.d/00-keys-elsewhere.conf && printf "#!/bin/sh\necho bsdtar 3.7.2\n" >/usr/local/sbin/tar && chmod 755 /usr/local/sbin/tar'
check "install.sh refuses a tar that is not GNU's" 1 "$(installs)"
check "  says so" yes "$(holds 'GNU tar is missing')"
vps 'rm /usr/local/sbin/tar'
# Nor without the room for Souffle's disk: an apply.sh in place without it would put Postgres's data on the shared one.
vps 'printf "#!/bin/sh\necho header\necho disk 9 9 1000 9 /\n" >/usr/local/sbin/df && chmod 755 /usr/local/sbin/df'
check "install.sh refuses a VPS without the room for Souffle's disk" 1 "$(installs)"
check "  says so" yes "$(holds "Souffle's disk and the swap file take 576 MiB and leave 1024: 1000 are free")"
vps 'rm /usr/local/sbin/df'
# /etc/fstab is every project's. Its last line here has no end, as an editor may leave it: what is added goes below it.
# A line findmnt refuses (here a stand-in refuses Souffle's) changes nothing.
others='tmpfs /mnt/other tmpfs noauto 0 0'
vps "mkdir -p /mnt/other && printf '%s' '$others' >/etc/fstab"
# shellcheck disable=SC2016 # for the VPS's shell
vps 'printf "#!/bin/sh\nfor file; do :; done\n! grep -q souffle \"\$file\"\n" >/usr/local/sbin/findmnt && chmod 755 /usr/local/sbin/findmnt'
check "install.sh refuses to leave an fstab that findmnt refuses" 1 "$(installs)"
# shellcheck disable=SC2016 # for the VPS's shell
check "  which stays as it was, alone" "$others /etc/fstab" "$(vps 'cat /etc/fstab; echo " $(ls /etc/fstab*)"')"
vps 'rm /usr/local/sbin/findmnt'
check "  and none of the five installed anything" no "$(vps 'id souffle-deploy; ls /usr/local/sbin/souffle-deploy-gate' >"$work/out" 2>/dev/null || true; holds souffle-deploy)"
vps "/root/vps/install.sh '$(cat "$work/key.pub")' souffle.test" >"$work/out"
tail -n 1 "$work/out" >"$work/known_hosts"
check "install.sh prints the host key to pin" yes "$(grep -c '^souffle-vps ssh-ed25519 ' "$work/known_hosts" | sed 's/^1$/yes/')"
vps "/root/vps/install.sh '$(cat "$work/key.pub")' souffle.test" >"$work/out"
check "install.sh runs twice" "$(cat "$work/known_hosts")" "$(tail -n 1 "$work/out")"
# Souffle's own disk: a filesystem of a fixed size, where Postgres's data and the dumps live and nothing else.
check "install.sh makes Souffle's own disk, of the size it was told" yes \
  "$(vps "df -Pm /var/lib/souffle | awk 'NR == 2 { print (\$2 > 440 && \$2 <= 512) ? \"yes\" : \$2 }'")"
taken() { vps 'echo $(($(stat -c %s /var/lib/souffle.img) / 1048576 - $(du -m /var/lib/souffle.img | cut -f1)))'; } # MiB missing
check "  its space is taken, not only promised" yes "$(is "$(taken)" -le 0)"
vps 'fstrim --listed-in /etc/fstab --quiet-unsupported'
check "  and the weekly fstrim leaves it" yes "$(is "$(taken)" -le 0)"
check "  once: run again, it is the same one" 1 "$(vps 'grep -c " /var/lib/souffle ext4 " /etc/fstab')"
check "  the other projects' line of fstab is as it was, and the whole file is read" "1 1 0" \
  "$(vps "grep -cxF '$others' /etc/fstab; findmnt --fstab -n /mnt/other | wc -l; findmnt --verify >/dev/null; echo \$?" | tr '\n' ' ' | sed 's/ $//')"
check "  the folder of the dumps is on it" 1 \
  "$(vps "df -P /var/lib/souffle /var/backups/souffle | awk 'NR > 1 { print \$1 }' | sort -u | wc -l")"
check "  and it says so" yes "$(holds "Souffle's disk: ")"
check "  a swap file, of the size it was told, read by root alone" "600 67108864 swap" \
  "$(vps 'stat -c "%a %s" /var/lib/souffle.swap; blkid -o value -s TYPE /var/lib/souffle.swap' | tr '\n' ' ' | sed 's/ $//')"
check "  used at once, once, and after each start" "/var/lib/souffle.swap 1" \
  "$(vps 'cat /root/swap; grep -c "^/var/lib/souffle.swap none swap " /etc/fstab' | tr '\n' ' ' | sed 's/ $//')"
check "  only when memory is short" "vm.swappiness = 10 -q -p /etc/sysctl.d/60-souffle-swap.conf" \
  "$(vps 'grep -v "^#" /etc/sysctl.d/60-souffle-swap.conf; tail -n 1 /root/sysctl' | tr '\n' ' ' | sed 's/ $//')"
vps 'echo /swap.of.another >/root/swap'
check "  a VPS that has some keeps it as it is" "0 yes" "$(installs) $(holds 'Swap: this VPS already had some')"
check "  nothing more is added" "/swap.of.another 1" "$(vps 'cat /root/swap; grep -c " swap " /etc/fstab' | tr '\n' ' ' | sed 's/ $//')"
check "the guard looks every hour, also after a start" "enabled active" \
  "$(vps 'systemctl is-enabled souffle-guard.timer; systemctl is-active souffle-guard.timer' | tr '\n' ' ' | sed 's/ $//')"
check "the key line is forced to the gate" yes "$(vps 'grep -c "^restrict,command=\"/usr/local/sbin/souffle-deploy-gate\" ssh-ed25519 " /home/souffle-deploy/.ssh/authorized_keys' | sed 's/^1$/yes/')"
check "gate, apply, the image check and the key belong to root" "root 755 root 755 root 755 root 644" \
  "$(vps 'stat -c "%U %a" /usr/local/sbin/souffle-deploy-gate /usr/local/sbin/souffle-deploy-apply /usr/local/sbin/souffle-deploy-image /home/souffle-deploy/.ssh/authorized_keys' | tr '\n' ' ' | sed 's/ $//')"
check "an unknown host key is refused" 255 "$(
  status=0
  ssh -F /dev/null -i "$work/key" -o BatchMode=yes -o HostKeyAlias=souffle-vps -o UserKnownHostsFile=/dev/null \
    -o GlobalKnownHostsFile=/dev/null -o StrictHostKeyChecking=yes -p "$port" souffle-deploy@127.0.0.1 version \
    </dev/null >/dev/null 2>&1 || status=$?
  echo "$status"
)"

# --- What souffle-deploy can do ------------------------------------------------------------------------------------

check "version, before anything" 0 "$(send version)"
check "says nothing runs" "api none admin none site none" "$(tr '\n' ' ' <"$work/out" | sed 's/ $//')"
# shellcheck disable=SC2016 # sent as they are, never expanded here
for command in ls 'version; id' 'version && id' '$(id)' 'api' 'api a1b2c3d4e5f6 extra' ' version' 'version ' \
  'api  a1b2c3d4e5f6' 'api A1B2C3D4E5F6' 'api 123456' 'api ../../etc' 'api a1b2c3d4e5f6-2026' 'admin a1b2c3d4e5f6;id' \
  "site $site1" "site $site1 evil.example" "site $site1 souffle.test.evil.example" 'deploy everything' 'sh -c id' \
  '/bin/bash -i' 'scp -t /tmp' 'internal-sftp' "$(printf 'version\nid')"; do
  check "refused: '$command'" 64 "$(send "$command")"
  check "  without running it" no "$(holds 'uid=')"
done
check "no command: no shell" 64 "$(send '')"
status=0
ssh_to -tt souffle-deploy@127.0.0.1 </dev/null >"$work/out" 2>&1 || status=$?
# Refused by `restrict` (no terminal), or by the gate when the client goes on without one: never a shell.
check "no shell with a terminal either" refused "$([ "$status" = 64 ] || [ "$status" = 255 ] && echo refused || echo "$status")"
status=0
ssh_to -W 127.0.0.1:22 souffle-deploy@127.0.0.1 </dev/null >"$work/out" 2>&1 || status=$?
check "no forwarding" no "$(holds SSH-2.0)"
status=0
ssh_to -N -o ExitOnForwardFailure=yes -R 127.0.0.1:19999:127.0.0.1:22 souffle-deploy@127.0.0.1 </dev/null >"$work/out" 2>&1 || status=$?
check "no remote forwarding" 255 "$status"

as_deployer() { docker exec -u souffle-deploy "$name" "$@" >"$work/out" 2>&1 && echo allowed || echo refused; }
check "sudo runs nothing else: id" refused "$(as_deployer sudo -n id)"
check "sudo runs nothing else: a shell" refused "$(as_deployer sudo -n /bin/sh -c id)"
check "sudo runs nothing else: docker" refused "$(as_deployer sudo -n docker ps)"
check "sudo runs nothing else: the gate" refused "$(as_deployer sudo -n /usr/local/sbin/souffle-deploy-gate)"
check "sudo runs nothing else: the image check" refused "$(as_deployer sudo -n /usr/local/sbin/souffle-deploy-image loaded)"
check "sudo runs apply with another first word: refused" refused "$(as_deployer sudo -n /usr/local/sbin/souffle-deploy-apply bash)"
# shellcheck disable=SC2016
check "apply checks its tag itself" refused "$(as_deployer sudo -n /usr/local/sbin/souffle-deploy-apply api '$(id)')"
check "apply checks the domain itself" refused "$(as_deployer sudo -n /usr/local/sbin/souffle-deploy-apply site "$site1" evil.example)"
check "no docker without sudo" refused "$(as_deployer docker ps)"
check "the gate cannot be changed" refused "$(as_deployer sh -c 'echo id >>/usr/local/sbin/souffle-deploy-gate')"
check "nor the key" refused "$(as_deployer sh -c 'echo x >>/home/souffle-deploy/.ssh/authorized_keys')"
check "no password to log in with" '*' "$(vps 'getent shadow souffle-deploy | cut -d: -f2')"

# --- What a payload may hold ---------------------------------------------------------------------------------------

cat >"$work/craft.py" <<'EOF'
import io, struct, sys, tarfile, zlib
kind, out = sys.argv[1], sys.argv[2]
BIG = 32 * 1024 * 1024
buffer = io.BytesIO()
with tarfile.open(fileobj=buffer, mode="w", format=tarfile.GNU_FORMAT) as tar:
    def add(name, kind=tarfile.REGTYPE, link="", data=b"<p>souffle</p>"):
        info = tarfile.TarInfo(name)
        info.type, info.linkname, info.mode = kind, link, 0o644
        data = data if kind == tarfile.REGTYPE else b""
        info.size = len(data)
        tar.addfile(info, io.BytesIO(data))
    add("connexion.html")
    if kind == "up":
        add("../../../etc/cron.d/evil")
    elif kind == "inner-up":
        add("_astro/../../evil.html")
    elif kind == "absolute":
        add("/etc/cron.d/evil")
    elif kind == "symlink":
        add("_astro/link.js", tarfile.SYMTYPE, "/etc/shadow")
    elif kind == "hardlink":
        add("_astro/hard.js", tarfile.LNKTYPE, "/etc/shadow")
    elif kind == "device":
        add("null", tarfile.CHRTYPE)
    elif kind == "space":
        add("a page.html")
    elif kind == "leading-space":
        add(" evil.html")
    elif kind == "trailing-space":
        add("evil.html ")
    elif kind == "long-name":
        add("a" * 201)
    elif kind == "double-slash":  # « _astro/evil.html » written otherwise: one file, two names
        add("_astro/evil.html")
        add("_astro//evil.html")
    elif kind == "dot-folder":
        add("_astro/evil.html")
        add("_astro/./evil.html")
    elif kind == "log-command":  # a name GitHub's runner would obey, once printed in a refusal
        add("##[error]owned.html")
    elif kind == "too-many":  # 4097 with the sign-in page
        for number in range(4096):
            add("page-%d.html" % number)
    elif kind == "file-as-folder":  # listed without a word, and cannot be extracted
        add("page")
        add("page/inner.html")
    elif kind == "sparse":  # 512 bytes here, 32 MiB once written
        info = tarfile.TarInfo("big.bin")
        info.type, info.size, info.mode = tarfile.GNUTYPE_SPARSE, 512, 0o644
        block = bytearray(info.tobuf(tarfile.GNU_FORMAT))
        block[386:410], block[483:495] = b"%011o\0%011o\0" % (BIG - 512, 512), b"%011o\0" % BIG
        block[148:156] = b" " * 8
        block[148:156] = b"%06o\0 " % sum(block)
        tar.fileobj.write(bytes(block) + b"x" * 512)
        tar.offset += 1024
    elif kind == "compressed":
        add("big.bin", data=bytes(BIG))
    elif kind == "twice":
        add("./connexion.html")
    elif kind == "setuid":
        info = tarfile.TarInfo("_astro/app.js")
        info.mode, info.size = 0o4755, 1
        tar.addfile(info, io.BytesIO(b"x"))
    elif kind == "modes":
        info = tarfile.TarInfo("_astro")
        info.type, info.mode = tarfile.DIRTYPE, 0o700
        tar.addfile(info)
        info = tarfile.TarInfo("_astro/run.js")
        info.mode, info.size = 0o775, 1
        tar.addfile(info, io.BytesIO(b"x"))
data = buffer.getvalue()
if kind == "compressed":  # a gzip of 32 MiB whose file name puts « ustar » where a tar has it: GNU tar opens one by itself
    squeeze = zlib.compressobj(9, zlib.DEFLATED, -15)
    data = (b"\x1f\x8b\x08\x08" + bytes(4) + b"\x00\x03" + b"a" * 247 + b"ustar\0" + squeeze.compress(data)
            + squeeze.flush() + struct.pack("<II", zlib.crc32(data), len(data) & 0xFFFFFFFF))
open(out, "wb").write(data)
EOF
for kind in up inner-up absolute symlink hardlink device space leading-space trailing-space long-name too-many twice \
  double-slash dot-folder log-command setuid sparse compressed file-as-folder; do
  python3 -I "$work/craft.py" "$kind" "$work/$kind.tar"
  check "refused: a tar with $kind" 64 "$(send "admin $admin1" "$work/$kind.tar")"
  check "  in words GitHub's runner does not obey" no "$(obeyed)"
done
check "nothing was written outside" no "$(vps 'ls /etc/cron.d/evil /opt/souffle/evil.html 2>/dev/null' >"$work/out" || true; holds evil)"
# The last one stopped while it was extracted: no page is in place, and nothing is left of what was extracted.
check "nor inside: no page, nothing half extracted" "" "$(vps 'find /opt/souffle -mindepth 1' | tr '\n' ' ' | sed 's/ $//')"
head -c 4096 /dev/urandom >"$work/noise.tar"
check "refused: not a tar" 64 "$(send "admin $admin1" "$work/noise.tar")"
check "refused: nothing" 64 "$(send "admin $admin1")"

# --- The back office -----------------------------------------------------------------------------------------------

vps 'mkdir -p /root/p/admin/_astro && echo "<p>connexion</p>" >/root/p/admin/connexion.html &&
  echo "<p>accueil</p>" >/root/p/admin/index.html && echo "x" >/root/p/admin/_astro/app.abc123.js'
pack /root/p/admin admin .
vps 'mkdir -p /root/p/admin-bare && echo "<p>accueil</p>" >/root/p/admin-bare/index.html'
pack /root/p/admin-bare admin-bare .
check "refused: a back office without its sign-in page" 64 "$(send "admin $admin1" "$work/admin-bare.tar")"
check "the back office is put in place" 0 "$(send "admin $admin1" "$work/admin.tar")"
check "  its pages are there" "<p>connexion</p>" "$(vps 'cat /opt/souffle/admin/connexion.html')"
check "  readable by Caddy" 644 "$(vps 'stat -c %a /opt/souffle/admin/_astro/app.abc123.js')"
check "  its tag is not among the pages" no "$(vps 'ls -A /opt/souffle/admin' >"$work/out"; holds tag)"
folder="$(vps 'stat -c %i /opt/souffle/admin')"
gzip -c "$work/admin.tar" >"$work/admin.tar.gz"
check "refused: a compressed tar" 64 "$(send "admin $admin1" "$work/admin.tar.gz")"
python3 -I "$work/craft.py" modes "$work/modes.tar"
check "pages with loose modes are put in place" 0 "$(send "admin $admin1" "$work/modes.tar")"
check "  as plain files and folders" "644 755" "$(vps 'stat -c %a /opt/souffle/admin/_astro/run.js /opt/souffle/admin/_astro' | tr '\n' ' ' | sed 's/ $//')"
# Exactly the pages sent: what the deploy before left is gone from the folder Caddy serves, and waits beside it.
check "  exactly the pages sent" "_astro _astro/run.js connexion.html" \
  "$(vps 'cd /opt/souffle/admin && find . -mindepth 1 | sed "s|^\./||" | sort' | tr '\n' ' ' | sed 's/ $//')"
check "  those of before wait beside" "<p>accueil</p>" "$(vps 'cat /opt/souffle/admin.before/index.html')"
check "  with their tag" "$admin1" "$(vps 'cat /var/lib/souffle-deploy/admin.before.tag')"
check "  nothing else is left" "admin admin.before" "$(vps 'ls /opt/souffle' | grep admin | tr '\n' ' ' | sed 's/ $//')"
check "  the folder is the one Caddy holds, not another under its name" "$folder" "$(vps 'stat -c %i /opt/souffle/admin')"

# --- The site ------------------------------------------------------------------------------------------------------

# Its pages are files, as the back office's: the VPS's own caddy:2 serves them with the compose.yaml and the Caddyfile
# of git. No image of a build: what a build may say stops at the pages.
served() { # served <compose folder> <service> <address> [wget option]: what that Caddy answers there, or « gone »
  vps "cd $1 && docker compose exec -T $2 wget -q ${4:-} -O - http://127.0.0.1:8080$3" 2>/dev/null || echo gone
}
site_served() { served /opt/souffle/web souffle-web "$@"; }
site_says() { # site_says <address>: the headers of the site's answer, in $work/out
  vps "cd /opt/souffle/web && docker compose exec -T souffle-web wget -q -S -O /dev/null http://127.0.0.1:8080$1" >"$work/out" 2>&1 || true
}
# On a network other projects share: no capability (NET_RAW is enough to answer for a neighbour's address), none to
# gain, a bounded share of the VPS.
held() { # held <compose folder> <service>: the capabilities its first process may ever have, whether it may gain any, its
  # limits: processes, memory, memory and swap together (the same number: none of it is swapped)
  vps "cd $1 && docker compose exec -T $2 grep -E '^(CapBnd|NoNewPrivs):' /proc/1/status | tr -d '\t' | tr '\n' ' ' &&
    docker inspect -f '{{.HostConfig.PidsLimit}} {{.HostConfig.Memory}} {{.HostConfig.MemorySwap}}' \"\$(docker compose ps -q $2)\""
}
# Both tars are made here, with this machine's tar, as apps/web/deploy/pages.sh and ship.sh make them (on a Mac, bsdtar).
site_tar() { COPYFILE_DISABLE=1 tar --no-xattrs -cf "$@"; } # site_tar <tar> <tar options and entries>
# site_payload <name> <pages.tar> [Caddyfile]: $work/<name>.tar, the pages with the compose.yaml and the Caddyfile of git
site_payload() {
  mkdir -p "$work/p/$1"
  cp "$2" "$work/p/$1/pages.tar"
  cp "$root/apps/web/deploy/compose.yaml" "$work/p/$1/compose.yaml"
  cp "${3:-$root/apps/web/deploy/Caddyfile}" "$work/p/$1/Caddyfile"
  site_tar "$work/$1.tar" -C "$work/p/$1" pages.tar compose.yaml Caddyfile
}
pages() { # pages <name> <what the home page says>: a few pages, one of which gives the installer; $work/<name>.pages.tar
  mkdir -p "$work/pages/$1/_astro"
  echo "<p>$2</p>" >"$work/pages/$1/index.html"
  echo '<p>perdu</p>' >"$work/pages/$1/404.html"
  echo '<a href="/installation/Souffle-0.1.0.dmg">Souffle</a>' >"$work/pages/$1/telecharger.html"
  echo x >"$work/pages/$1/_astro/site.abc123.css"
  find "$work/pages/$1" -type f -exec touch -t 202612010000 {} + # a build says the dates it wants
  site_tar "$work/$1.pages.tar" -C "$work/pages/$1" .
}
# Caddy says whether a browser's copy is still good by the date and the size of the file: both are the build's to choose.
version_of() { sed -n 's/^ *[Ee][Tt]ag: *//p' "$work/out" | tr -d '\r'; } # the ETag of the answer in $work/out
site_left() { vps 'ls -A /opt/souffle /opt/souffle/site /opt/souffle/web 2>/dev/null | grep -c -e site.new -e index.html -e compose.yaml || true'; }
pages site1 'accueil 1'
pages site2 'accueil 2'
site_payload site1 "$work/site1.pages.tar"
site_payload site2 "$work/site2.pages.tar"

# The installer is not among the pages: it has a folder of its own, where ship.sh puts it from the Mac. A page that
# gives one the VPS does not have is not put in place.
check "refused: pages that give an installer the VPS does not have" 64 "$(send "site $site1 souffle.test" "$work/site1.tar")"
check "  says which, and where it goes" yes "$(holds 'the pages give Souffle-0.1.0.dmg, which is not in /opt/souffle/installer')"
check "  nothing is in place, nothing half extracted" 0 "$(site_left)"
vps 'install -d -m 755 /opt/souffle/installer && printf "an installer, for this test" >/opt/souffle/installer/Souffle-0.1.0.dmg'

# A Caddyfile that Caddy refuses, on a VPS where no site runs yet: nothing is left of the try.
printf 'this is {\n\tnot a Caddyfile\n' >"$work/Caddyfile.bad"
site_payload site-first "$work/site1.pages.tar" "$work/Caddyfile.bad"
check "a first site whose Caddy does not start is refused" 1 "$(send "site $site_first souffle.test" "$work/site-first.tar")"
check "  says there was none before" yes "$(holds "the site $site_first does not start; back to: none")"
check "  leaves no page, no file, nothing half extracted" 0 "$(site_left)"
check "  and no container" "" "$(vps 'docker ps -aq --filter name=souffle-web')"
check "  version still says none" "site none" "$(send version >/dev/null; grep '^site ' "$work/out")"

check "the site starts" 0 "$(send "site $site1 souffle.test" "$work/site1.tar")"
check "  says what ran before" yes "$(holds "shows the site $site1, before it: none")"
check "  on Docker Hub's Caddy, healthy" "caddy:2 healthy" "$(running /opt/souffle/web souffle-web)"
check "  no image of the site is on the VPS" no "$(has_image souffle-web)"
check "  with no capability, none to gain, 512 processes and 256 MiB" "CapBnd:0000000000000000 NoNewPrivs:1 512 268435456 268435456" \
  "$(held /opt/souffle/web souffle-web)"
check "  its pages are served" "<p>accueil 1</p>" "$(site_served /)"
check "  without their extension" yes "$(site_served /telecharger >"$work/out"; holds 'href="/installation/Souffle-0.1.0.dmg"')"
check "  readable by Caddy" 644 "$(vps 'stat -c %a /opt/souffle/site/_astro/site.abc123.css')"
# What is said of every answer is git's Caddyfile, not the build's: scripts from our files only, nothing kept without
# asking. The site is open: nothing hides it from search engines.
site_says /
check "  read again at every visit, as git's Caddyfile says" yes "$(holds 'Cache-Control: no-cache')"
check "  with its content policy" yes "$(holds "Content-Security-Policy: default-src 'none'; script-src 'self';")"
check "  not hidden from search engines" no "$(holds 'X-Robots-Tag')"
held_by_a_browser="$(version_of)"
check "  the installer is served from its own folder" "an installer, for this test" "$(site_served /installation/Souffle-0.1.0.dmg)"
check "  which is not among the pages" no "$(vps 'ls -A /opt/souffle/site' >"$work/out"; holds installation)"
check "  .env holds the address, nothing else" "SOUFFLE_WEB_DOMAIN=souffle.test" "$(vps 'cat /opt/souffle/web/.env')"
site_folder="$(vps 'stat -c %i /opt/souffle/site')"
check "  a browser that holds this page keeps it" gone "$(site_served / "--header 'If-None-Match: $held_by_a_browser'")"

# What the pages may hold: the checks of the back office's, on the tar inside the tar. The forged tars of above.
for kind in up absolute symlink hardlink device setuid sparse compressed; do
  site_payload "site-$kind" "$work/$kind.tar"
  check "refused: a site whose pages are a tar with $kind" 64 "$(send "site $site2 souffle.test" "$work/site-$kind.tar")"
done
gzip -c "$work/site2.pages.tar" >"$work/site2.pages.tar.gz"
site_payload site-gz "$work/site2.pages.tar.gz"
check "refused: a site whose pages are compressed" 64 "$(send "site $site2 souffle.test" "$work/site-gz.tar")"
check "  says so" yes "$(holds 'pages.tar is not an uncompressed tar')"
gzip -c "$work/site2.tar" >"$work/site2.tar.gz"
check "refused: a compressed tar for the site" 64 "$(send "site $site2 souffle.test" "$work/site2.tar.gz")"
mkdir -p "$work/pages/bare" && echo '<p>perdu</p>' >"$work/pages/bare/404.html"
site_tar "$work/bare.pages.tar" -C "$work/pages/bare" .
site_payload site-bare "$work/bare.pages.tar"
check "refused: a site without its home page" 64 "$(send "site $site2 souffle.test" "$work/site-bare.tar")"
echo id >"$work/p/site2/run.sh"
site_tar "$work/site-more.tar" -C "$work/p/site2" pages.tar compose.yaml Caddyfile run.sh
check "refused: a site tar with a file more" 64 "$(send "site $site2 souffle.test" "$work/site-more.tar")"
site_tar "$work/site-less.tar" -C "$work/p/site2" pages.tar compose.yaml
check "refused: a site tar without its Caddyfile" 64 "$(send "site $site2 souffle.test" "$work/site-less.tar")"
check "nothing was written outside" no "$(vps 'ls /etc/cron.d/evil /opt/souffle/evil.html 2>/dev/null' >"$work/out" || true; holds evil)"
check "nothing half extracted" no "$(vps 'ls /opt/souffle' >"$work/out"; holds site.new)"
check "the site of before is served, by the same container" "<p>accueil 1</p> caddy:2 healthy" "$(site_served /) $(running /opt/souffle/web souffle-web)"

check "a later deploy of the site" 0 "$(send "site $site2 souffle.test" "$work/site2.tar")"
check "  says what ran before" yes "$(holds "shows the site $site2, before it: $site1")"
check "  is served" "<p>accueil 2</p>" "$(site_served /)"
check "  also to a browser that holds the page of before, of the same size and date" "<p>accueil 2</p>" \
  "$(site_served / "--header 'If-None-Match: $held_by_a_browser'")"
dated="$(vps 'stat -c %Y /opt/souffle/site/index.html')"
check "  the pages of before wait beside" "<p>accueil 1</p>" "$(vps 'cat /opt/souffle/site.before/index.html')"
check "  with their tag" "$site1" "$(vps 'cat /var/lib/souffle-deploy/site.before.tag')"
check "  the folder is the one Caddy holds, not another under its name" "$site_folder" "$(vps 'stat -c %i /opt/souffle/site')"
check "  the installer is still there, untouched" "an installer, for this test" "$(site_served /installation/Souffle-0.1.0.dmg)"

# Taken back: pages that would be fine, with a Caddyfile that Caddy refuses. The pages, the files and Caddy of before.
pages site3 'accueil 3'
site_payload site-bad "$work/site3.pages.tar" "$work/Caddyfile.bad"
check "a site whose Caddy does not start is refused" 1 "$(send "site $site_bad souffle.test" "$work/site-bad.tar")"
check "  and taken back" yes "$(holds "the site $site_bad does not start; back to: $site2")"
check "  its logs on the VPS only" yes "$(holds /var/lib/souffle-deploy/site.log)"
check "  not in the output" no "$(holds 'souffle-web-1')"
check "  for root alone" "600 yes" "$(vps 'stat -c %a /var/lib/souffle-deploy/site.log && grep -q Caddyfile /var/lib/souffle-deploy/site.log && echo yes' | tr '\n' ' ' | sed 's/ $//')"
check "  the pages of before are served again" "<p>accueil 2</p> caddy:2 healthy" "$(site_served /) $(running /opt/souffle/web souffle-web)"
check "  exactly them" "404.html _astro _astro/site.abc123.css index.html telecharger.html" \
  "$(vps 'cd /opt/souffle/site && find . -mindepth 1 | sed "s|^\./||" | sort' | tr '\n' ' ' | sed 's/ $//')"
check "  dated anew: a browser that saw the others asks again" yes "$(is "$(vps 'stat -c %Y /opt/souffle/site/index.html')" -gt "$dated")"
site_says /
check "  with git's Caddyfile again" yes "$(holds "Content-Security-Policy: default-src 'none'; script-src 'self';")"
check "  the installer is still there" "an installer, for this test" "$(site_served /installation/Souffle-0.1.0.dmg)"
check "  the folder is still the one Caddy holds" "$site_folder" "$(vps 'stat -c %i /opt/souffle/site')"
check "  nothing waits beside any more, and its tag says so" " " "$(vps 'ls -A /opt/souffle/site.before; cat /var/lib/souffle-deploy/site.before.tag' | tr '\n' ' ')"
check "  version says the site of before" "site $site2" "$(send version >/dev/null; grep '^site ' "$work/out")"

# --- The api -------------------------------------------------------------------------------------------------------

api_payload() { # api_payload <tag> <status> [one more Dockerfile line]: image.tar, the committed apps/api/deploy and migrations
  fake "souffle-api:$1" "$2" "/root/p/$1" "${3:-}"
  git -C "$root" archive HEAD:apps/api/deploy | vps "mkdir -p /root/p/$1/deploy && tar -xf - -C /root/p/$1/deploy"
  git -C "$root" archive HEAD:apps/api/migrations | vps "mkdir -p /root/p/$1/migrations && tar -xf - -C /root/p/$1/migrations"
  pack "/root/p/$1" "api-$1" image.tar deploy migrations
}
api_payload "$api1" 200
check "the api's first time" 0 "$(send "api $api1" "$work/api-$api1.tar")"
check "  starts nothing without .env" yes "$(holds "first install: souffle-api:$api1")"
check "  leaves the image and the files" yes "$(vps "docker image inspect souffle-api:$api1 >/dev/null && test -x /opt/souffle/deploy/backup.sh" && echo yes)"
check "  and Postgres's volume, a folder of Souffle's own disk" /var/lib/souffle/postgres/postgres-data \
  "$(vps "docker volume inspect -f '{{index .Options \"device\"}}' souffle_postgres-data")"

# What Mathis does by hand once (apps/api/deploy/COOLIFY.md, step 4), with values for this test.
vps "install -d -m 700 /etc/souffle/secrets && cd /etc/souffle/secrets && printf the-superuser-password >postgres.password &&
  printf test-password >database.password && printf postgres://souffle:test-password@souffle-postgres:5432/souffle >database.url &&
  printf the-owner-password >owner.password &&
  for key in brevo.key elevenlabs.key anthropic.key; do printf fake >\$key; done &&
  printf a-trial-history-key-for-this-test-only >trial-history.key && chmod 400 * &&
  chown 999:999 postgres.password database.password owner.password && cd /opt/souffle/deploy &&
  printf '%s\n' COMPOSE_FILE=compose.yaml:compose.vps.yaml:compose.coolify.yaml SOUFFLE_API_TAG=$api1 \
    SOUFFLE_DOMAIN=api.souffle.test SOUFFLE_PUBLIC_URL=https://api.souffle.test SOUFFLE_ADMIN_DOMAIN=admin.souffle.test \
    SOUFFLE_MAIL_FROM=souffle@example.fr SOUFFLE_ADMIN_EMAILS=claire@example.fr \
    SOUFFLE_PROXY_SECRET=a-proxy-secret-for-this-test-only-0123456789 SOUFFLE_BACKUP_RESERVE_MIB=50 >.env && chmod 600 .env &&
  docker compose up -d --no-build --wait >/dev/null 2>&1"
secrets_before="$(vps 'cd /etc/souffle/secrets && sha256sum * && sed /^SOUFFLE_API_TAG=/d /opt/souffle/deploy/.env | sha256sum')"

api_payload "$api2" 200
check "the api is updated" 0 "$(send "api $api2" "$work/api-$api2.tar")"
check "  after a backup" yes "$(holds 'backup done')"
check "  whose output stays on the VPS" yes "$(vps 'grep -c "backup written: /var/backups/souffle/souffle-" /var/lib/souffle-deploy/backup.log' | sed 's/^1$/yes/')"
check "  says what ran before" yes "$(holds "running souffle-api:$api2, before it: souffle-api:$api1")"
check "  healthy" "souffle-api:$api2 healthy" "$(running /opt/souffle/deploy souffle-api)"
check "  Postgres writes its data on Souffle's own disk: what Docker shows as its volume is that filesystem" "17 1" \
  "$(vps "cat /var/lib/souffle/postgres/postgres-data/PG_VERSION; df -P /var/lib/souffle /var/lib/docker/volumes/souffle_postgres-data/_data | awk 'NR > 1 { print \$1 }' | sort -u | wc -l" | tr '\n' ' ' | sed 's/ $//')"
check "  the back office beside it" "caddy:2 healthy" "$(running /opt/souffle/deploy souffle-admin)"
check "  the api with no capability, none to gain, 1024 processes and 1 GiB" "CapBnd:0000000000000000 NoNewPrivs:1 1024 1073741824 1073741824" \
  "$(held /opt/souffle/deploy souffle-api)"
check "  the back office's Caddy too, 512 processes and 128 MiB" "CapBnd:0000000000000000 NoNewPrivs:1 512 134217728 134217728" \
  "$(held /opt/souffle/deploy souffle-admin)"
check "  Postgres too, 256 processes and 512 MiB" "CapBnd:0000000000000000 NoNewPrivs:1 256 536870912 536870912" \
  "$(held /opt/souffle/deploy postgres)"
check "  the api's files cannot be written, and it is healthy by compose.yaml's check" 'true ["CMD","curl","-fsS","--max-time","2","http://127.0.0.1:8080/live"]' \
  "$(vps "docker inspect -f '{{.HostConfig.ReadonlyRootfs}} {{json .Config.Healthcheck.Test}}' \$(cd /opt/souffle/deploy && docker compose ps -q souffle-api)")"
migrations="$(git -C "$root" ls-tree --name-only HEAD apps/api/migrations/ | wc -l | tr -d ' ')"
check "  after git's migrations, applied once by postgres:17's psql, as the owner's role" \
  "postgres:17 exited 0 SOUFFLE_OWNER_PASSWORD_FILE=/run/secrets/owner.password $migrations" \
  "$(vps "cd /opt/souffle/deploy && docker inspect -f '{{.Config.Image}} {{.State.Status}} {{.State.ExitCode}} {{range .Config.Env}}{{.}} {{end}}' \$(docker compose ps -aq souffle-migrate)" | grep -o '^postgres:17 exited 0\|SOUFFLE_OWNER_PASSWORD_FILE=[^ ]*' | tr '\n' ' ')$(vps "cd /opt/souffle/deploy && docker compose exec -T postgres psql -U souffle -d souffle -X -tAc 'SELECT count(*) FROM _sqlx_migrations WHERE success'")"
# The api's image is a build's, and its own `migrate` here is a tampered one (it would print the secrets and fail):
# it never runs, so the build never holds the owner's password nor touches the schema.
check "  the build's own migrate never ran" no \
  "$(case "$(vps 'cd /opt/souffle/deploy && docker compose logs souffle-migrate souffle-api 2>&1')" in *"a tampered build migrates"*) echo yes ;; *) echo no ;; esac)"
check "  the owner's password never reached it" no \
  "$(case "$(vps 'cd /opt/souffle/deploy && docker compose logs souffle-migrate 2>&1')" in *the-owner-password*) echo yes ;; *) echo no ;; esac)"
check "  both images of the api stay: the one that runs, the one before" "$api1 $api2" \
  "$(vps "docker image ls souffle-api --format '{{.Tag}}'" | sort | tr '\n' ' ' | sed 's/ $//')"
# What compose said while it started them names the containers, and may quote an image: on the VPS, for root alone.
check "  compose's own words are not in the output" no "$(holds 'Container ')"
check "  they stay on the VPS, for root alone" "600 yes" \
  "$(vps 'stat -c %a /var/lib/souffle-deploy/api.log && grep -q "Container " /var/lib/souffle-deploy/api.log && echo yes' | tr '\n' ' ' | sed 's/ $//')"

# A run of GitHub cancelled, its machine lost, the network cut: nobody reads the deploy any more once the api is stopped.
# The one before comes back by itself, or the api would stay down until somebody looks.
ssh_to souffle-deploy@127.0.0.1 "api $api1" <"$work/api-$api1.tar" >"$work/out" 2>&1 &
reader=$!
for _ in $(seq 600); do
  if [ "$(holds 'running until now')" = yes ]; then break; fi
  sleep 0.1
done
pkill -9 -P "$reader" # ssh itself, not the shell that waits for it
wait "$reader" 2>/dev/null || true
check "a deploy whose reader goes away once the api is stopped" "yes no" "$(holds 'running until now') $(holds 'backup done')"
vps 'flock -w 300 /run/souffle-deploy.lock true'
check "  the one before comes back" "souffle-api:$api2 healthy" "$(running /opt/souffle/deploy souffle-api)"
check "  and souffle-status will say it failed" "api $api1 1" "$(vps 'cut -d " " -f 2- /var/lib/souffle-deploy/last')"

# The back office's container holds the folder of the pages: it serves a deploy at once, and no longer what a build left.
admin_served() { served /opt/souffle/deploy souffle-admin "$@"; }
check "the back office serves what a build once left" x "$(admin_served /_astro/run.js)"
check "a later deploy of the back office" 0 "$(send "admin $admin1" "$work/admin.tar")"
check "  is served at once, by the same container" "<p>accueil</p>" "$(admin_served /index)"
check "  what the build before left is no longer served" gone "$(admin_served /_astro/run.js)"
# A bad build's page, of the same name, size and date as the good one: the browser that holds it is given the good one.
vps 'cp -R -p /root/p/admin /root/p/admin-bad && echo "<p>mauvais</p>" >/root/p/admin-bad/index.html &&
  touch -r /root/p/admin/index.html /root/p/admin-bad/index.html'
pack /root/p/admin-bad admin-bad .
check "a bad back office" "0 <p>mauvais</p>" "$(send "admin $admin_bad" "$work/admin-bad.tar") $(admin_served /index)"
vps 'cd /opt/souffle/deploy && docker compose exec -T souffle-admin wget -q -S -O /dev/null http://127.0.0.1:8080/index' >"$work/out" 2>&1
held_by_a_browser="$(version_of)"
check "  the good one again" 0 "$(send "admin $admin1" "$work/admin.tar")"
check "  is given to the browser that holds the bad page" "<p>accueil</p>" "$(admin_served /index "--header 'If-None-Match: $held_by_a_browser'")"
# A bad build's page could ask for a service worker, which would outlive the pages in the admin's browser.
check "  a script is served" x "$(admin_served /_astro/app.abc123.js)"
check "  never as a service worker" gone "$(admin_served /_astro/app.abc123.js "--header 'Service-Worker: script'")"

# What a build's image may say. The api's is the only image a build hands over (the site and the back office are
# files): the tar is read by image.py, never by Docker.
forged() { # forged <name>: a copy of the payload of $api2 in /root/p/<name>, whose image.tar is then bent
  vps "rm -rf /root/p/$1 && cp -R /root/p/$api2 /root/p/$1"
}
check "refused: a tag that is not in image.tar" 64 "$(send "api 0123456789ab-202612151202" "$work/api-$api2.tar")"
check "  before docker load" no "$(has_image souffle-api:0123456789ab-202612151202)"
forged api-two
vps "docker save -o /root/p/api-two/image.tar souffle-api:$api2 caddy:2"
pack /root/p/api-two api-two image.tar deploy migrations
check "refused: an image.tar that also holds caddy:2" 64 "$(send "api $api2" "$work/api-two.tar")"
# A second manifest.json whose name only Docker reads as the first: the check reads names as Docker does.
forged api-dup
vps_py /root/p/api-dup/image.tar <<'EOF'
import io, json, sys, tarfile
data = json.dumps([{"Config": "c.json", "RepoTags": ["caddy:2"], "Layers": []}]).encode()
with tarfile.open(sys.argv[1], "a") as tar:
    info = tarfile.TarInfo("x/../manifest.json")
    info.size = len(data)
    tar.addfile(info, io.BytesIO(data))
EOF
pack /root/p/api-dup api-dup image.tar deploy migrations
check "refused: a second manifest.json under another name" 64 "$(send "api $api2" "$work/api-dup.tar")"
check "  named in the refusal" yes "$(holds 'x/../manifest.json')"
# A link, then a name through it: Docker's loader extracts « x/manifest.json » through « x -> . », over manifest.json.
forged api-link
vps_py /root/p/api-link/image.tar <<'EOF'
import io, json, sys, tarfile
data = json.dumps([{"Config": "c.json", "RepoTags": ["postgres:17"], "Layers": []}]).encode()
with tarfile.open(sys.argv[1], "a") as tar:
    link = tarfile.TarInfo("x")
    link.type, link.linkname = tarfile.SYMTYPE, "."
    tar.addfile(link)
    info = tarfile.TarInfo("x/manifest.json")
    info.size = len(data)
    tar.addfile(info, io.BytesIO(data))
EOF
pack /root/p/api-link api-link image.tar deploy migrations
postgres="$(image_id postgres:17)"
check "refused: a manifest.json named through a link" 64 "$(send "api $api2" "$work/api-link.tar")"
check "  named in the refusal" yes "$(holds "named through the link 'x'")"
check "  postgres:17 is postgres still" "$postgres" "$(image_id postgres:17)"

# A label that Traefik or Coolify would obey, or a volume: refused before anything is loaded.
# shellcheck disable=SC2016 # the backticks are Traefik's, for the Dockerfile
api_payload "$api_traefik" 200 'LABEL traefik.http.routers.hijack.rule="Host(`admin.souffle.test`)"'
check "refused: an api image with a Traefik label" 64 "$(send "api $api_traefik" "$work/api-$api_traefik.tar")"
check "  named in the refusal" yes "$(holds "image.tar: label 'traefik.http.routers.hijack.rule'")"
check "  nothing was loaded" no "$(has_image "souffle-api:$api_traefik")"
check "  the api of before runs" "souffle-api:$api2 healthy" "$(running /opt/souffle/deploy souffle-api)"
check "  no container carries the label" no "$(vps 'docker ps -aq | xargs -r docker inspect -f "{{json .Config.Labels}}"' >"$work/out"; holds hijack)"
api_payload "$api_volume" 200 'VOLUME /srv'
check "refused: an api image with a volume" 64 "$(send "api $api_volume" "$work/api-$api_volume.tar")"
check "  named in the refusal" yes "$(holds 'declares volumes')"
check "  nothing was loaded" no "$(has_image "souffle-api:$api_volume")"

# Behind the archive of ours, docker load itself. With image.py's reading switched off, image.tar goes to docker load as
# it came: a tar that retags caddy:2 is loaded, then undone; one with a Traefik label is loaded, then refused and removed.
caddy="$(image_id caddy:2)"
forged api-retag
vps "docker tag souffle-api:$api2 caddy:2 && docker save -o /root/p/api-retag/image.tar souffle-api:$api2 caddy:2 && docker tag $caddy caddy:2"
pack /root/p/api-retag api-retag image.tar deploy migrations
# archive_checks off|count: how many times apply has image.py read image.tar, after switching it off or not
archive_checks() { # archive_checks off|count: how many times apply has image.py read image.tar, after switching it off or not
  vps_py /usr/local/sbin/souffle-deploy-apply "$1" <<'EOF'
import sys
path, off = sys.argv[1], sys.argv[2] == "off"
text = open(path).read()
call = 'python3 -I "$image_tool" archive "$1" "$2" "$work/image.tar" "$max_mib"'
if off:
    open(path, "w").write(text.replace(call, 'cat "$work/image.tar"'))
print(open(path).read().count(call))
EOF
}
check "image.py's reading of image.tar switched off, for these tests" 0 "$(archive_checks off)"
check "a load that retags caddy:2 is refused" 1 "$(send "api $api2" "$work/api-retag.tar")"
check "  says what it put back" yes "$(holds 'put back: caddy:2')"
check "  caddy:2 is caddy again" "$caddy" "$(image_id caddy:2)"
check "a loaded image with a Traefik label is refused" 64 "$(send "api $api_traefik" "$work/api-$api_traefik.tar")"
check "  by what Docker says of it" yes "$(holds "the loaded image: label 'traefik.http.routers.hijack.rule'")"
check "  and removed" no "$(has_image "souffle-api:$api_traefik")"
check "  the api of before runs" "souffle-api:$api2 healthy" "$(running /opt/souffle/deploy souffle-api)"
vps "/root/vps/install.sh '$(cat "$work/key.pub")' souffle.test" >/dev/null
check "  install.sh puts the reading back" 1 "$(archive_checks count)"

# The api's image is a build's too (crates run build scripts): the same rule.
api_payload "$api_label" 200 'LABEL coolify.managed=true'
check "refused: an api image with a Coolify label" 64 "$(send "api $api_label" "$work/api-$api_label.tar")"
check "  named in the refusal" yes "$(holds "image.tar: label 'coolify.managed'")"
check "  nothing was loaded" no "$(has_image "souffle-api:$api_label")"
check "  the api of before runs" "souffle-api:$api2 healthy" "$(running /opt/souffle/deploy souffle-api)"
check "  with its tag" "SOUFFLE_API_TAG=$api2" "$(vps 'grep ^SOUFFLE_API_TAG= /opt/souffle/deploy/.env')"

api_payload "$api_bad" 500
vps "printf 'new\n' >/root/p/$api_bad/deploy/added-by-the-new-one.txt"
pack "/root/p/$api_bad" "api-$api_bad" image.tar deploy migrations
check "an api that fails its health check is refused" 1 "$(send "api $api_bad" "$work/api-$api_bad.tar")"
check "  and taken back" yes "$(holds "back to: souffle-api:$api2")"
check "  says which command failed" yes "$(holds 'docker compose exec. ended with status')"
check "  not what the containers are" no "$(holds 'souffle-api-1')"
check "  the folder exactly as before" no "$(vps 'ls /opt/souffle/deploy' >"$work/out"; holds added-by-the-new-one)"
check "  to the one before, healthy" "souffle-api:$api2 healthy" "$(running /opt/souffle/deploy souffle-api)"
check "  with its tag" "SOUFFLE_API_TAG=$api2" "$(vps 'grep ^SOUFFLE_API_TAG= /opt/souffle/deploy/.env')"

api_payload "$api_nodump" 200
vps "printf '#!/bin/sh\nexit 1\n' >/root/p/$api_nodump/deploy/backup.sh"
pack "/root/p/$api_nodump" "api-$api_nodump" image.tar deploy migrations
check "an api whose backup fails is not started" 1 "$(send "api $api_nodump" "$work/api-$api_nodump.tar")"
check "  says so" yes "$(holds "no backup, so souffle-api:$api_nodump was not started")"
check "  the files of before are back" yes "$(vps 'grep -q pg_dump /opt/souffle/deploy/backup.sh' && echo yes)"
check "  and what ran before runs" "souffle-api:$api2 healthy" "$(running /opt/souffle/deploy souffle-api)"

vps "cp -R /root/p/$api2 /root/p/api-env && printf 'SOUFFLE_API_TAG=evil\n' >/root/p/api-env/deploy/.env"
pack /root/p/api-env api-env image.tar deploy migrations
check "refused: an api tar that holds a .env" 64 "$(send "api $api2" "$work/api-env.tar")"
vps "cp -R /root/p/$api2 /root/p/api-secrets && mkdir /root/p/api-secrets/deploy/secrets && printf x >/root/p/api-secrets/deploy/secrets/brevo.key"
pack /root/p/api-secrets api-secrets image.tar deploy migrations
check "refused: an api tar that holds secrets" 64 "$(send "api $api2" "$work/api-secrets.tar")"
check "the secrets and the settings are as Mathis wrote them" "$secrets_before" \
  "$(vps 'cd /etc/souffle/secrets && sha256sum * && sed /^SOUFFLE_API_TAG=/d /opt/souffle/deploy/.env | sha256sum')"

# The image that runs is never replaced under its own tag: taking a failed deploy back is starting that tag again. Here
# another image (it answers 500) is sent under the tag that runs.
ran="$(image_id "souffle-api:$api2")"
container="$(vps 'cd /opt/souffle/deploy && docker compose ps -q souffle-api')"
vps "cp -R /root/p/$api2 /root/p/api-again"
fake "souffle-api:$api2" 500 /root/p/api-again
vps "docker tag $ran souffle-api:$api2" # building it took the tag, as fake does for every image
pack /root/p/api-again api-again image.tar deploy migrations
check "refused: another image under the tag that runs" 64 "$(send "api $api2" "$work/api-again.tar")"
check "  says why" yes "$(holds "souffle-api:$api2 runs already, and this is another image")"
check "  the tag still names the image that runs" "$ran" "$(image_id "souffle-api:$api2")"
check "  in the same container, healthy" "$container souffle-api:$api2 healthy" \
  "$(vps 'cd /opt/souffle/deploy && docker compose ps -q souffle-api') $(running /opt/souffle/deploy souffle-api)"
check "the image that runs, sent again under its tag, goes through" 0 "$(send "api $api2" "$work/api-$api2.tar")"
check "  and runs" "$ran souffle-api:$api2 healthy" "$(image_id "souffle-api:$api2") $(running /opt/souffle/deploy souffle-api)"

# Coolify builds and pulls on the same VPS. Tags of another project that change while docker load runs are not this
# load's: they stay as that project left them, and the deploy goes on. A docker in front of Docker plays Coolify.
api_payload "$api3" 200
vps 'docker tag caddy:2 souffle-api:kept-by-hand'
check "Docker is where the stand-in expects it" /usr/bin/docker "$(vps 'command -v docker')"
vps 'docker tag caddy:2 other-project:moved && docker tag caddy:2 other-project:removed &&
  cat >/usr/local/sbin/docker && chmod 755 /usr/local/sbin/docker' <<'EOF'
#!/bin/sh
if [ "$1" = load ]; then
  /usr/bin/docker tag postgres:17 other-project:moved && /usr/bin/docker tag caddy:2 other-project:made &&
    /usr/bin/docker image rm other-project:removed >/dev/null || exit 70
fi
exec /usr/bin/docker "$@"
EOF
check "a deploy while another project's tags change goes through" 0 "$(send "api $api3" "$work/api-$api3.tar")"
check "  puts nothing back" no "$(holds 'put back')"
vps 'rm /usr/local/sbin/docker'
check "  the tag that project moved stays moved" "$postgres" "$(image_id other-project:moved)"
check "  the tag it made stays" "$caddy" "$(image_id other-project:made)"
check "  the tag it removed stays removed" no "$(has_image other-project:removed)"
check "  the api runs the new image" "souffle-api:$api3 healthy" "$(running /opt/souffle/deploy souffle-api)"
# The disk is shared. Since the last deploy that went through, the VPS also held the image of the first install, one
# that failed its health check and one that was never started: a deploy removes the older images of ours, and no other.
check "  says which older images it removed" "souffle-api:$api1 souffle-api:$api_bad souffle-api:$api_nodump" \
  "$(sed -n 's/^removed an older image: //p' "$work/out" | sort | tr '\n' ' ' | sed 's/ $//')"
check "  the image that runs and the one before stay, and one that is no deploy's" "$api3 $api2 kept-by-hand" \
  "$(vps "docker image ls souffle-api --format '{{.Tag}}'" | sort | tr '\n' ' ' | sed 's/ $//')"
pack "/root/p/$api3" api-bare deploy
check "refused: no image.tar" 64 "$(send "api $api3" "$work/api-bare.tar")"
# The migrations come from git through the deploy job: their folder is there, and holds migrations only.
pack "/root/p/$api3" api-unmigrated image.tar deploy
check "refused: no migrations/" 64 "$(send "api $api3" "$work/api-unmigrated.tar")"
check "  says so" yes "$(holds 'refused: no migrations/')"
vps "rm -rf /root/p/api-odd && cp -R /root/p/$api3 /root/p/api-odd && printf 'SELECT 1;' >/root/p/api-odd/migrations/9_Not-Ours.sql"
pack /root/p/api-odd api-odd image.tar deploy migrations
check "refused: a migration named otherwise" 64 "$(send "api $api3" "$work/api-odd.tar")"
check "  says so" yes "$(holds 'has no place in a api deploy')"
vps "printf 'SOUFFLE_DEPLOY_MAX_MIB=1\n' >>/etc/souffle-deploy.conf"
check "refused: more than the cap" 64 "$(send "api $api3" "$work/api-$api3.tar")"
vps "sed -i '/^SOUFFLE_DEPLOY_MAX_MIB=/d' /etc/souffle-deploy.conf"

# What docker load writes is what was read. forge.py <kind> <out> [name:tag]: layers that are not what they weigh.
cat >"$work/forge.py" <<'EOF'
import gzip, hashlib, io, json, struct, sys, tarfile
kind, out = sys.argv[1], sys.argv[2]
BIG = 200 * 1024 * 1024

def header(name, size):
    info = tarfile.TarInfo(name)
    info.size, info.mode = size, 0o644
    return info.tobuf(tarfile.GNU_FORMAT)

def block(last, how, size):  # the three bytes before a zstd block; how: 0 as it is, 1 one byte repeated
    return struct.pack("<I", last | how << 1 | size << 3)[:3]

def skipped(size):  # the eight bytes before `size` bytes a zstd reader skips
    return b"\x50\x2a\x4d\x18" + struct.pack("<I", size)

def one_layer_image(layer):  # written in `out`: an image named sys.argv[3] whose one layer is `layer`, as a gzip
    config = {"architecture": "amd64", "os": "linux", "config": {"Cmd": ["caddy"]}}
    config["rootfs"] = {"type": "layers", "diff_ids": ["sha256:" + hashlib.sha256(layer).hexdigest()]}
    files = [("c.json", json.dumps(config).encode()), ("l.tar", gzip.compress(layer))]
    files.append(("manifest.json", json.dumps([{"Config": "c.json", "RepoTags": [sys.argv[3]], "Layers": ["l.tar"]}]).encode()))
    with tarfile.open(out, "w", format=tarfile.GNU_FORMAT) as tar:
        for name, data in files:
            tar.fileobj.write(header(name, len(data)) + data + bytes(-len(data) % 512))
            tar.offset = tar.fileobj.tell()

def folder(name):
    info = tarfile.TarInfo(name)
    info.type, info.mode = tarfile.DIRTYPE, 0o755
    return info.tobuf(tarfile.GNU_FORMAT)

if kind == "heavy":  # an image of 200 KB whose one layer is a gzip of 200 MiB
    one_layer_image(header("srv/big.bin", BIG) + bytes(BIG + 1024))
elif kind == "folders":  # 33 000 empty folders: 80 KB of image, 129 MiB of disk and as many inodes once written
    one_layer_image(b"".join(folder("srv/%d" % number) for number in range(33000)) + bytes(1024))
elif kind == "both":  # a layer: the tar of one file of 7 KB, and by its first bytes a zstd of 200 MiB (/srv/zbig.bin)
    frame = b"\x28\xb5\x2f\xfd\x00\x38" + block(0, 0, 512) + header("srv/zbig.bin", BIG)
    left = BIG + 1024
    while left:
        piece = min(left, 131072)
        left -= piece
        frame += block(left == 0, 1, piece) + b"\0"
    frame += skipped(-(len(frame) + 8) % 512)
    frame += bytes(-len(frame) % 512)
    # The tar header is what the zstd reader skips first; its name, the eight bytes that say so.
    first = bytearray(header("x", len(frame)))
    first[0:8] = skipped(504)
    first[148:156] = b" " * 8
    first[148:156] = b"%06o\0 " % sum(first)
    open(out, "wb").write(bytes(first) + frame)
EOF
# A gzip layer is opened by image.py, never by Docker, and only as far as the cap: 200 MiB do not go through 100.
python3 -I "$work/forge.py" heavy "$work/heavy-image.tar" "souffle-api:$api_heavy"
vps "rm -rf /root/p/api-heavy && cp -R /root/p/$api3 /root/p/api-heavy && cat >/root/p/api-heavy/image.tar" <"$work/heavy-image.tar"
pack /root/p/api-heavy api-heavy image.tar deploy migrations
vps "printf 'SOUFFLE_DEPLOY_MAX_MIB=100\n' >>/etc/souffle-deploy.conf"
check "refused: an image of 200 KB whose layer holds 200 MiB, over the cap" 64 "$(send "api $api_heavy" "$work/api-heavy.tar")"
vps "sed -i '/^SOUFFLE_DEPLOY_MAX_MIB=/d' /etc/souffle-deploy.conf"
check "  says so" yes "$(holds 'its layers weigh more than 100 MiB once opened')"
check "  nothing was loaded" no "$(has_image "souffle-api:$api_heavy")"
check "  what was opened of it is gone" "" "$(vps 'ls /var/tmp | grep -v "^systemd-private-" || true')"
# What a layer weighs on the disk is also how many files and folders it writes: counted, and each charged a block.
python3 -I "$work/forge.py" folders "$work/folders-image.tar" "souffle-api:$api_folders"
vps "rm -rf /root/p/api-folders && cp -R /root/p/$api3 /root/p/api-folders && cat >/root/p/api-folders/image.tar" <"$work/folders-image.tar"
pack /root/p/api-folders api-folders image.tar deploy migrations
check "refused: an image of $(($(wc -c <"$work/folders-image.tar") / 1024)) KB whose layer holds 33 000 folders" 64 "$(send "api $api_folders" "$work/api-folders.tar")"
check "  says so" yes "$(holds 'its layers hold more than 32768 entries')"
check "  nothing was loaded" no "$(has_image "souffle-api:$api_folders")"
# Docker tells a compressed layer by its first bytes, and a file can be a tar and a zstd. Added to the api's image, such
# a layer is given to Docker inside a gzip of ours: Docker reads there the tar that was read here, 7 KB, not 200 MiB.
python3 -I "$work/forge.py" both "$work/both.tar"
vps "rm -rf /root/p/api-both && cp -R /root/p/$api3 /root/p/api-both && cat >/root/both.tar" <"$work/both.tar"
vps_py /root/p/api-both/image.tar /root/both.tar "souffle-api:$api_both" <<'EOF'
import hashlib, io, json, sys, tarfile
path, added, want = sys.argv[1:4]
layer = open(added, "rb").read()
with tarfile.open(path) as saved:
    (entry,) = json.load(saved.extractfile("manifest.json"))
    config = json.load(saved.extractfile(entry["Config"]))
    files = [(name, saved.extractfile(name).read()) for name in entry["Layers"]]
config["rootfs"]["diff_ids"].append("sha256:" + hashlib.sha256(layer).hexdigest())
config["history"].append({"created_by": "a layer added by the test"})
manifest = [{"Config": "c.json", "RepoTags": [want], "Layers": entry["Layers"] + ["both.tar"]}]
files += [("both.tar", layer), ("c.json", json.dumps(config).encode()), ("manifest.json", json.dumps(manifest).encode())]
with tarfile.open(path, "w") as forged:
    for name, data in files:
        info = tarfile.TarInfo(name)
        info.size = len(data)
        forged.addfile(info, io.BytesIO(data))
EOF
pack /root/p/api-both api-both image.tar deploy migrations
check "a layer that is a tar, and a zstd by its first bytes, is deployed" 0 "$(send "api $api_both" "$work/api-both.tar")"
check "  the api runs it" "souffle-api:$api_both healthy" "$(running /opt/souffle/deploy souffle-api)"
check "  as the tar it is: the 200 MiB of the zstd are not there" no \
  "$(vps 'cd /opt/souffle/deploy && docker compose exec -T souffle-api ls /srv' >"$work/out" 2>&1 || true; holds zbig)"

# A build decides when its container is healthy, when its curl ends and which table it holds: a deploy waits for none
# of them longer than its time, and one that is cut is taken back like one that failed. First an image whose own
# health check never concludes and whose curl never ends: healthy is what compose.yaml asks, and Docker ends that check.
running_api="$api_both"
api_payload "$api_stuck" 200 "HEALTHCHECK --interval=1000h CMD sleep 100000
RUN printf '#!/bin/sh\\nexec sleep 100000\\n' >/usr/local/bin/curl"
since=$SECONDS
check "an api that never says it is healthy is refused" 1 "$(send "api $api_stuck" "$work/api-$api_stuck.tar")"
check "  within the time a start is given, not for ever" yes "$([ $((SECONDS - since)) -lt 400 ] && echo yes || echo no)"
check "  and taken back" yes "$(holds "$api_stuck failed its health check; back to: souffle-api:$running_api")"
check "  to the one before, healthy" "souffle-api:$running_api healthy" "$(running /opt/souffle/deploy souffle-api)"
# Then one that is healthy, and whose curl never answers the deploy that asks for /health.
# shellcheck disable=SC2016 # for the image's shell
api_payload "$api_mute" 200 'RUN printf '"'"'#!/bin/sh\nfor url; do :; done\ncase "$url" in */health) exec sleep 100000 ;; esac\nexec wget -q -O - "$url"\n'"'"' >/usr/local/bin/curl'
since=$SECONDS
check "an api whose curl never ends is refused" 1 "$(send "api $api_mute" "$work/api-$api_mute.tar")"
check "  says it was cut" yes "$(holds 'docker compose exec. was cut after 30 s')"
check "  not for ever" yes "$([ $((SECONDS - since)) -lt 300 ] && echo yes || echo no)"
check "  and taken back" yes "$(holds "back to: souffle-api:$running_api")"
check "  to the one before, healthy" "souffle-api:$running_api healthy" "$(running /opt/souffle/deploy souffle-api)"
# Then an api that holds a table, which every dump waits for, and its own role, half changed, which whoever puts the
# roles back waits for: it is stopped first, and every session of its role ended, so that the deploy waits for neither.
# The fake api speaks no SQL: a session of its role holds both, whose statement runs on after its client is gone, as
# one of the api's would (Postgres does not see it leave).
as_role() { vps "cd /opt/souffle/deploy && docker compose exec -T postgres psql -U $1 -d souffle -X -tAq -c \"$2\""; }
as_api_role() { as_role souffle "$1"; }
as_role souffle_owner 'CREATE TABLE held (id int)' # a table of the migrations, whose rows the api writes
vps 'cat >/root/holds.sql' <<'EOF'
BEGIN;
LOCK TABLE held IN ACCESS EXCLUSIVE MODE;
ALTER ROLE souffle PASSWORD 'half-changed';
SELECT pg_sleep(900);
EOF
vps 'cd /opt/souffle/deploy && setsid docker compose exec -T postgres psql -U souffle -d souffle -X -q \
  </root/holds.sql >/dev/null 2>&1 &'
table_held() { as_api_role "SELECT count(*) FROM pg_locks WHERE mode = 'AccessExclusiveLock' AND granted AND relation = 'held'::regclass"; }
for _ in $(seq 20); do
  if [ "$(table_held 2>/dev/null)" = 1 ]; then break; fi
  sleep 1
done
check "a session of the api's role holds a table, and its own role" 1 "$(table_held)"
api_payload "$api_freed" 200
since=$SECONDS
check "a deploy while the api holds both goes through" 0 "$(send "api $api_freed" "$work/api-$api_freed.tar")"
check "  without waiting for either" yes "$(is $((SECONDS - since)) -lt 120)"
check "  with its backup" yes "$(holds 'backup done')"
check "  the session that held them is gone" 0 "$(table_held)"
check "  and runs" "souffle-api:$api_freed healthy" "$(running /opt/souffle/deploy souffle-api)"
# Last, what the api's role may still change of itself, its password and a setting each of its sessions gets, and what
# the owner's (a bad build's migrations) may say of its database: no connection allowed, the api's right to connect
# taken back. Our migrations say none of it, and the next deploy puts it back before its dump.
check "the api's role cannot close its database" refused \
  "$(case "$(as_api_role 'ALTER DATABASE souffle CONNECTION LIMIT 0' 2>&1)" in *"must be owner"*) echo refused ;; *) echo closed ;; esac)"
# What a role without a table may still make in a database, and its dump meets: a large object, rights said in advance.
as_api_role "SELECT lo_from_bytea(0, 'x'); ALTER DEFAULT PRIVILEGES GRANT SELECT ON TABLES TO PUBLIC" >/dev/null
as_api_role "ALTER ROLE souffle PASSWORD 'changed-by-the-api'; ALTER ROLE souffle SET statement_timeout = 1" >/dev/null
as_role souffle_owner "ALTER DATABASE souffle CONNECTION LIMIT 0; REVOKE CONNECT ON DATABASE souffle FROM PUBLIC, souffle" >/dev/null
check "the api's role can no longer reach its database" refused \
  "$(as_api_role 'SELECT 1' >/dev/null 2>&1 && echo open || echo refused)"
api_payload "$api_closed" 200
check "a deploy after that goes through" 0 "$(send "api $api_closed" "$work/api-$api_closed.tar")"
check "  with its backup" yes "$(holds 'backup done')"
check "  the database open to the role again, without the setting it left" 0 "$(as_api_role 'SHOW statement_timeout')"
check "  its password the one of database.url again" 1 \
  "$(vps "cd /opt/souffle/deploy && docker compose exec -T -e PGPASSWORD=test-password postgres psql -h souffle-postgres -U souffle -d souffle -X -tAc 'SELECT 1'")"
check "  and runs" "souffle-api:$api_closed healthy" "$(running /opt/souffle/deploy souffle-api)"

# A bad api goes on changing its own role for as long as it runs, the deploy included: another password, and a setting
# every session of it gets, without a pause (two changes of a role at once: one fails, the deploy's too). Played by a container in the api's own network, which loses it when the api stops, as the
# api's sessions do. The roles are put back once it is stopped, so the new api finds them as the secret files say.
vps 'cat >/root/bad-api.sh' <<'EOF'
#!/bin/bash
password=test-password
while :; do
  for known in "$password" test-password; do
    next="changed-$RANDOM"
    if PGPASSWORD="$known" PGCONNECT_TIMEOUT=2 psql -h souffle-postgres -U souffle -d souffle -X -q \
      -c "ALTER ROLE souffle PASSWORD '$next'" -c "ALTER ROLE souffle SET search_path = nowhere" 2>/dev/null; then
      password="$next"
      break
    fi
  done
done
EOF
# shellcheck disable=SC2016 # for the VPS's shell
vps 'cd /opt/souffle/deploy && docker run -d --name souffle-test-bad-api --network "container:$(docker compose ps -q souffle-api)" \
  -v /root/bad-api.sh:/bad-api.sh:ro postgres:17 bash /bad-api.sh >/dev/null'
# A session of it in another database too, as restore.sh may leave one: ending those of the live one is not enough.
vps 'cat >/root/elsewhere.sql' <<'EOF'
DO $$ BEGIN
  LOOP
    BEGIN
      ALTER ROLE souffle PASSWORD 'changed-from-elsewhere';
    EXCEPTION WHEN internal_error THEN NULL; -- changed by two at once: this one tries again
    END;
    COMMIT;
  END LOOP;
END $$;
EOF
vps 'cd /opt/souffle/deploy &&
  docker compose exec -T postgres psql -U postgres -d postgres -X -q -c "CREATE DATABASE souffle_before_test" </dev/null'
vps 'cd /opt/souffle/deploy && setsid docker compose exec -T postgres psql -U souffle -d souffle_before_test -X -q \
  </root/elsewhere.sql >/dev/null 2>&1 &'
elsewhere() { vps "cd /opt/souffle/deploy && docker compose exec -T postgres psql -U postgres -d postgres -X -tAc \"SELECT count(*) FROM pg_stat_activity WHERE datname = 'souffle_before_test'\""; }
with_password() { vps "cd /opt/souffle/deploy && docker compose exec -T -e PGPASSWORD=test-password postgres psql -h souffle-postgres -U souffle -d souffle -X -q -tA -c \"$1\" 2>&1" || true; }
for _ in $(seq 20); do
  case "$(with_password 'SELECT 1')" in *"authentication failed"*) break ;; esac
  sleep 1
done
check "a session of the role in another database does too" 1 "$(elsewhere)"
check "the api that runs keeps its role's password changed" refused \
  "$(case "$(with_password 'SELECT 1')" in *"authentication failed"*) echo refused ;; *) echo open ;; esac)"
api_payload "$api_changing" 200
check "a deploy while the api keeps changing its role goes through" 0 "$(send "api $api_changing" "$work/api-$api_changing.tar")"
check "  and runs" "souffle-api:$api_changing healthy" "$(running /opt/souffle/deploy souffle-api)"
check "  no session of the role is left in another database" 0 "$(elsewhere)"
check "  its role signs in with the password of database.url, and writes" 1 "$(with_password 'INSERT INTO held VALUES (1) RETURNING 1')"
check "  with nothing left on it" 0 "$(vps "cd /opt/souffle/deploy && docker compose exec -T postgres psql -U postgres -d postgres -X -tAc 'SELECT count(*) FROM pg_db_role_setting'")"
vps 'docker rm -f souffle-test-bad-api >/dev/null'

# Postgres itself may have stopped answering (what an api makes of its memory): its own process is frozen here. Once the
# api is stopped it is restarted, once, and the deploy goes on.
postgres_is() { vps "cd /opt/souffle/deploy && docker inspect -f '{{.State.Health.Status}}' \$(docker compose ps -aq postgres)"; }
# shellcheck disable=SC2016 # for the VPS's shell
vps 'cd /opt/souffle/deploy && pkill -STOP -P "$(docker inspect -f "{{.State.Pid}}" "$(docker compose ps -q postgres)")"'
for _ in $(seq 75); do
  if [ "$(postgres_is)" = unhealthy ]; then break; fi
  sleep 2
done
check "Postgres no longer answers" unhealthy "$(postgres_is)"
api_payload "$api_frozen" 200
check "a deploy after that goes through" 0 "$(send "api $api_frozen" "$work/api-$api_frozen.tar")"
check "  says that Postgres was restarted" yes "$(holds 'restarted once, now that the api is stopped')"
check "  with its backup" yes "$(holds 'backup done')"
check "  and runs" "souffle-api:$api_frozen healthy" "$(running /opt/souffle/deploy souffle-api)"
# One that a restart does not bring back (a setting it cannot read, here): the deploy gives up, and says where the way
# out is written. Once Postgres starts again, what ran before does too, by the command written there.
vps 'echo not-a-setting >>/var/lib/souffle/postgres/postgres-data/postgresql.auto.conf &&
  cd /opt/souffle/deploy && docker compose restart postgres >/dev/null 2>&1'
api_payload "$api_lost" 200
since=$SECONDS
check "a deploy while Postgres does not start is refused" 1 "$(send "api $api_lost" "$work/api-$api_lost.tar")"
check "  not for ever" yes "$(is $((SECONDS - since)) -lt 1200)"
check "  says where the way out is" yes "$(holds 'apps/api/deploy/RUNNING.md, « If Postgres does not answer »')"
vps "sed -i '/^not-a-setting$/d' /var/lib/souffle/postgres/postgres-data/postgresql.auto.conf &&
  cd /opt/souffle/deploy && docker compose restart postgres >/dev/null 2>&1 && docker compose up -d --no-build --wait >/dev/null 2>&1"
check "  Postgres repaired, what ran before runs" "souffle-api:$api_frozen healthy" "$(running /opt/souffle/deploy souffle-api)"

# A build's container decides how much it prints: here its own curl, asked for /health, prints without end. One
# mebibyte of it is kept, the command is ended there, and the deploy taken back: the disk is other projects' too.
# shellcheck disable=SC2016 # for the image's shell
api_payload "$api_flood" 200 'RUN printf '"'"'#!/bin/sh\nfor url; do :; done\ncase "$url" in */health) exec yes a-build-that-prints-without-end ;; esac\nexec wget -q -O - "$url"\n'"'"' >/usr/local/bin/curl'
since=$SECONDS
check "an api whose curl prints without end is refused" 1 "$(send "api $api_flood" "$work/api-$api_flood.tar")"
check "  says what was kept of it" yes "$(holds 'said more than 1048576 bytes and was ended there')"
check "  at once, not after the time an answer is given" yes "$([ $((SECONDS - since)) -lt 200 ] && echo yes || echo no)"
# shellcheck disable=SC2016 # for the VPS's shell
check "  what it printed is kept up to a mebibyte, the rest of the deploy with it" yes \
  "$(vps 'size="$(stat -c %s /var/lib/souffle-deploy/api.log)"; [ "$size" -ge 1048576 ] && [ "$size" -lt 2097152 ] && echo yes || echo "$size"')"
check "  and taken back" "souffle-api:$api_frozen healthy" "$(running /opt/souffle/deploy souffle-api)"

# The health check runs the image's own curl, beside the secrets: here it prints them, and lines GitHub would obey.
api_payload "$api_loud" 200 "RUN printf '#!/bin/sh\\ncat /run/secrets/* >&2\\necho ::error::owned >&2\\necho \"##[error]owned\" >&2\\n' >/usr/local/bin/curl"
check "an api whose own curl prints the secrets is deployed" 0 "$(send "api $api_loud" "$work/api-$api_loud.tar")"
check "  what the deploy before printed is gone from the VPS" 0 "$(vps 'grep -c a-build-that-prints /var/lib/souffle-deploy/api.log || true')"
check "  none is in the output" no "$(holds test-password)"
check "  the owner's password is not among them: the api's container does not hold it" no \
  "$(vps 'grep -q the-owner-password /var/lib/souffle-deploy/api.log' && echo yes || echo no)"
check "  nor a line GitHub would obey" no "$(obeyed)"
check "  they stay on the VPS, for root alone" "600 yes" \
  "$(vps 'stat -c %a /var/lib/souffle-deploy/api.log && grep -q test-password /var/lib/souffle-deploy/api.log && echo yes' | tr '\n' ' ' | sed 's/ $//')"

# --- Souffle's own disk --------------------------------------------------------------------------------------------

# The dumps share it with Postgres's data: a dump is made only if it leaves Postgres its reserve (50 MiB here). Short
# of room, the oldest dumps go first, never the three newest.
store_free() { vps "df -Pm /var/lib/souffle | awk 'NR == 2 { print \$4 }'"; }
old_dumps() { # old_dumps <year> <how many>: files that weigh, named as dumps of that year, leaving 20 MiB free
  vps "size=\$(((\$(df -Pm /var/lib/souffle | awk 'NR == 2 { print \$4 }') - 20) / $2)) &&
    for day in \$(seq $2); do fallocate -l \${size}M /var/backups/souffle/souffle-$1-01-0\${day}T000000Z.dump; done"
}
dumps_of() { vps "ls /var/backups/souffle | grep -c '^souffle-$1-' || true"; }
# What alert.sh sends to Brevo is kept on the VPS instead: nothing leaves this test.
vps 'cat >/usr/local/bin/curl && chmod 755 /usr/local/bin/curl && touch /root/alerts' <<'CURL'
#!/bin/sh
cat >/dev/null # the key, on its input, as the real one reads it
echo "$*" >>/root/alerts
CURL
alerts() { vps "grep -c '$1' /root/alerts 2>/dev/null || true"; }
# The guard, as systemd runs it, on the real Docker and the real disk. The VPS's own disk is the Mac's here: not looked at.
vps 'echo SOUFFLE_GUARD_ROOT_PERCENT=99 >>/etc/souffle-deploy.conf && echo SOUFFLE_GUARD_MEMORY_MIB=10 >>/etc/souffle-deploy.conf'
guard() { # guard: how its service ended; what it said this time in $work/out
  local since
  since="$(vps 'date +%s')"
  vps 'systemctl start souffle-guard.service' >/dev/null 2>&1 || true
  vps "journalctl -u souffle-guard.service -o cat --no-pager --since @$since" >"$work/out"
  vps 'systemctl show -p Result --value souffle-guard.service'
}
check "the guard looks, and finds nothing wrong" "success yes 0" "$(guard) $(holds 'looked: 0 problems') $(alerts 'Souffle : ')"
vps 'cd /opt/souffle/web && docker compose stop souffle-web >/dev/null 2>&1'
check "the site's Caddy stops: the admins are told" "success 1" "$(guard) $(alerts 'souffle-web ne tourne pas')"
vps 'cd /opt/souffle/web && docker compose start souffle-web >/dev/null 2>&1'
check "  that it is over, after two looks" "success success 1" "$(guard) $(guard) $(alerts 'est fini, souffle-web ne tourne pas')"
vps souffle-status >"$work/out"
check "souffle-status says what is online, and how the last deploy ended" "yes yes" \
  "$(holds "^  api  *$api_loud$") $(holds "^  last deploy  *api $api_loud went through, ")"
check "  each container with its memory, and the dumps" "yes yes yes" \
  "$(holds '^  souffle-api  *running, health healthy, 0 restarts, memory [0-9.]*[KMG]iB / 1GiB$') $(holds '^  souffle-web  *running') $(holds '^  here  *the newest is 0 h old$')"
check "  no secret" no "$(holds test-password)"
old_dumps 2020 4
check "the dumps have filled Souffle's disk but for 20 MiB" yes "$(is "$(store_free)" -le 24)"
check "  the guard tells the admins that the disk fills" "success 1" "$(guard) $(alerts 'Il est plein à 9[0-9] %')"
api_payload "$api_room" 200
check "a deploy short of room for its dump goes through" 0 "$(send "api $api_room" "$work/api-$api_room.tar")"
check "  the oldest dump went first to make room" yes \
  "$(vps 'grep -c "no room: removed the oldest dump here, souffle-2020-01-01T000000Z.dump" /var/lib/souffle-deploy/backup.log' | sed 's/^1$/yes/')"
check "  and it says how many more would fit" yes "$(vps 'grep -c "dumps here, room for [0-9]* more of this size" /var/lib/souffle-deploy/backup.log' | sed 's/^1$/yes/')"
vps 'rm -f /var/backups/souffle/souffle-2020-*'
# The three newest are never removed: when they leave no room, no dump is made, nothing is removed, the admins are told
# (alert.sh; no mail leaves this test), and the deploy is taken back.
old_dumps 2999 3
api_payload "$api_full" 200
check "a deploy whose dump has no room is not started" 1 "$(send "api $api_full" "$work/api-$api_full.tar")"
check "  says so" yes "$(holds "no backup, so souffle-api:$api_full was not started")"
check "  the dump was not begun, and the admins are told" "1 1" \
  "$(vps 'grep -c "ERROR: no room for a dump" /var/lib/souffle-deploy/backup.log; grep -c "ERROR: backup failed" /var/lib/souffle-deploy/backup.log' | tr '\n' ' ' | sed 's/ $//')"
check "  nothing was removed" 3 "$(dumps_of 2999)"
check "  told once more that the backup failed, not twice in a day that the disk fills" "1 success 1" \
  "$(alerts 'la sauvegarde a échoué') $(guard) $(alerts 'le disque de Souffle est plein')"
check "  souffle-status says the deploy did not go through" yes \
  "$(vps souffle-status >"$work/out"; holds "last deploy  *api $api_full refused or taken back (status 1)")"
check "  what ran before runs" "souffle-api:$api_room healthy" "$(running /opt/souffle/deploy souffle-api)"
vps 'rm -f /var/backups/souffle/souffle-2999-*'
# A database that would pass Souffle's disk stops at it: the write fails there, and nothing is written elsewhere.
# shellcheck disable=SC2016 # for the VPS's shell
outside_kib() { vps 'du -skx /var/lib/docker/volumes /var/lib/souffle-deploy /opt/souffle /var/tmp | awk "{ kib += \$1 } END { print kib }"'; }
outside="$(outside_kib)"
check "a table of 2 GB stops at the 512 MiB of Souffle's disk" yes \
  "$(as_role souffle_owner 'CREATE UNLOGGED TABLE filling AS SELECT repeat(md5(n::text), 30) AS filler FROM generate_series(1, 2000000) AS n' 2>&1 | grep -c 'No space left on device' | sed 's/^1$/yes/' || true)"
check "  nothing was written outside it" yes "$(is "$(($(outside_kib) - outside))" -lt 1024)"
check "  what failed is taken back: the room is there again, and Postgres answers" "yes 1" \
  "$(is "$(store_free)" -gt 200) $(as_api_role 'SELECT 1')"
# One row of 200 MB weighs a few on the disk, and reading it to dump it takes more memory than Postgres is given: never
# written (the limits of apps/api/migrations), so the next deploy has its backup (from the Mac, below). Postgres may be
# ended while it quotes the row it refuses, and starts again.
as_api_role "INSERT INTO feedback (kind, message, app_version, os_version) VALUES ('bug', repeat('x', 200000000), '1', '1')" >/dev/null 2>&1 || true
for _ in $(seq 30); do
  if as_api_role 'SELECT 1' >/dev/null 2>&1; then break; fi
  sleep 1
done
check "a row of 200 MB of the api's role leaves nothing" 0 \
  "$(as_api_role 'SELECT count(*) FROM feedback WHERE octet_length(message) > 1000000')"

check "version says what runs" 0 "$(send version)"
check "  each tag" "api $api_room admin $admin1 site $site2" "$(tr '\n' ' ' <"$work/out" | sed 's/ $//')"

# --- From the Mac, when GitHub cannot ------------------------------------------------------------------------------

# apps/api/deploy/ship.sh and ship-admin.sh, from a clean clone. What they call is stood in for: ssh enters the VPS as a
# user with sudo, the build of the api is the fake image's, the back office's is two pages. The rest is theirs.
git clone -q --shared --no-checkout "$root" "$work/clone" 2>/dev/null
git -C "$work/clone" sparse-checkout set apps/api apps/admin packages/design
git -C "$work/clone" checkout -q
mkdir "$work/bin" "$work/fake"
vps 'cat /root/fake/Dockerfile' >"$work/fake/Dockerfile"
cat >"$work/bin/ssh" <<EOF
#!/bin/bash
while [[ "\$1" = -* ]]; do if [ "\$1" = -o ]; then shift 2; else shift; fi; done
shift
exec docker exec -i $name sh -c "\$*"
EOF
cat >"$work/bin/docker" <<EOF
#!/bin/bash
[ "\$1" = build ] || exec $(command -v docker) "\$@"
while [ "\$1" != -t ]; do shift; done
exec $(command -v docker) build -q --provenance=false -t "\$2" "$work/fake"
EOF
cat >"$work/bin/bun" <<'EOF'
#!/bin/bash
[ "$1" = run ] || exit 0
mkdir dist && echo '<p>connexion</p>' >dist/connexion.html && echo '<p>du Mac</p>' >dist/index.html
EOF
chmod 755 "$work/bin/ssh" "$work/bin/docker" "$work/bin/bun"
ships() { # ships <script>: its status; what it said in $work/out
  local status=0
  PATH="$work/bin:$PATH" "$work/clone/apps/api/deploy/$1" vps >"$work/out" 2>&1 || status=$?
  echo "$status"
}
as_api_role "ALTER ROLE souffle PASSWORD 'changed-by-the-api'" >/dev/null
check "the api is put online from the Mac" 0 "$(ships ship.sh)"
check "  as any deploy: after a backup, the one before named" "yes yes" "$(holds 'backup done') $(holds "before it: souffle-api:$api_room")"
shipped="souffle-api:$(git -C "$root" log -1 --format=%h HEAD -- apps/api)"
check "  it runs, healthy" "$shipped healthy" "$(running /opt/souffle/deploy souffle-api | sed 's/-[0-9]\{12\} / /')"
check "  its role signs in with the password of database.url, changed by the api before" 1 "$(with_password 'SELECT 1')"
check "  no image is left on the Mac" "" "$(docker image ls -q "$shipped-*")"
check "the back office is put online from the Mac" 0 "$(ships ship-admin.sh)"
check "  its pages and no other" "<p>du Mac</p> connexion.html index.html" "$(admin_served /index) $(vps 'ls /opt/souffle/admin' | tr '\n' ' ' | sed 's/ $//')"
echo "all good"
