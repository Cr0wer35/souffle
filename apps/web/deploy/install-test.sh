#!/usr/bin/env bash
# Proves install.sh on a Mac: a site of its own on this machine, throwaway folders, apps of a few bytes. Nothing of the Mac
# is touched nor opened: the copy of the script it runs differs by its address, its folders and its PATH, all counted below.
# With the « Souffle Dev » certificate in the keychain (Mathis's Mac), the apps are signed with it and the script's own
# requirement is the one tried; without it (GitHub), an ad-hoc signature stands for it.
# Usage: install-test.sh
set -euo pipefail
cd "$(dirname "$0")"

work="$(mktemp -d)"
server=""
app_pid=""
clean_up() {
  [ -z "$server" ] || kill "$server" 2>/dev/null || true
  [ -z "$app_pid" ] || kill "$app_pid" 2>/dev/null || true
  rm -rf "$work"
}
trap clean_up EXIT

check() { # check <what> <expected> <actual>
  [ "$2" = "$3" ] || { echo "FAILED: $1: expected '$2', got '$3'" >&2; cat "$work/out" >&2 || true; exit 1; }
  echo "ok: $1"
}
says() { grep -q -- "$1" "$work/out" && echo yes || echo no; }

# --- The site, and the apps it gives ------------------------------------------------------------------------------

site="$work/site"
apps="$work/Applications"
home="$work/home+1" # a sign that means something in a pattern, as a folder may hold
mkdir -p "$site/installation" "$apps" "$home" "$work/bin" "$work/tmp"

identity="Souffle Dev"
[[ "$(security find-identity -p codesigning)" == *"\"$identity\""* ]] || identity=-
echo "signed with: $identity"

make_app() { # make_app <folder> <version> <bundle identifier> <identity>
  mkdir -p "$1/Contents/MacOS"
  # A program that only waits: « Souffle is open » is tried with it.
  cp /bin/sleep "$1/Contents/MacOS/Souffle"
  cat >"$1/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict><key>CFBundleIdentifier</key><string>$3</string><key>CFBundleExecutable</key><string>Souffle</string>
<key>CFBundlePackageType</key><string>APPL</string><key>CFBundleShortVersionString</key><string>$2</string></dict></plist>
PLIST
  codesign --force --sign "$4" --identifier "$3" "$1" 2>/dev/null
}
publish() { # publish <version> <app>: its disk image on the site, which says that version is the latest
  local stage="$work/stage"
  rm -rf "$stage"
  mkdir "$stage"
  cp -R "$2" "$stage/Souffle.app"
  hdiutil create -quiet -ov -volname Souffle -srcfolder "$stage" -format UDZO "$site/installation/Souffle-$1.dmg"
  printf '{"version":"%s"}' "$1" >"$site/version.json"
}
make_app "$work/first.app" 0.1.0 com.cr0wer35.souffle "$identity"
make_app "$work/second.app" 0.2.0 com.cr0wer35.souffle "$identity"

python3 -c '
import functools, http.server, sys
handler = functools.partial(http.server.SimpleHTTPRequestHandler, directory=sys.argv[1])
server = http.server.ThreadingHTTPServer(("127.0.0.1", 0), handler)
print(server.server_port, flush=True)
server.serve_forever()' "$site" >"$work/port" 2>/dev/null &
server=$!
until [ -s "$work/port" ]; do sleep 0.1; done
port="$(cat "$work/port")"

# --- The script, aimed at them ------------------------------------------------------------------------------------

# shellcheck disable=SC2016 # expanded by the little programs themselves
# What the script asks of the Mac, answered here: a Mac with an Apple chip on macOS 15, an app that is never opened, and
# when asked, a new app that cannot be put in place.
printf '#!/bin/sh\necho "$@" >>"%s"\n' "$work/opened" >"$work/bin/open"
# shellcheck disable=SC2016
printf '#!/bin/sh\necho "${TEST_MACOS:-15.1}"\n' >"$work/bin/sw_vers"
# shellcheck disable=SC2016
printf '#!/bin/sh\n[ "$*" = "-n hw.optional.arm64" ] && echo "${TEST_ARM:-1}"\n' >"$work/bin/sysctl"
# shellcheck disable=SC2016
printf '#!/bin/sh\ncase "${TEST_STUCK:-}$1" in stuck*/.souffle.*/Souffle.app | lost*/.souffle.*) exit 1 ;; esac\nexec /bin/mv "$@"\n' >"$work/bin/mv"
chmod +x "$work/bin/"*

aim() { # aim <what> <by what>: replaces one whole line of the copy, and only one
  [ "$(grep -cxF -- "$1" "$work/install.sh")" = 1 ] || { echo "FAILED: install.sh no longer says once: $1" >&2; exit 1; }
  WHAT="$1" BY="$2" perl -i -pe 'chomp; $_ = $ENV{BY} if $_ eq $ENV{WHAT}; $_ .= "\n"' "$work/install.sh"
}
cp install.sh "$work/install.sh"
aim 'PATH=/usr/bin:/bin:/usr/sbin:/sbin' "PATH=$work/bin:/usr/bin:/bin:/usr/sbin:/sbin"
aim 'site=https://trysouffle.com' "site=http://127.0.0.1:$port"
aim 'protocol=https' 'protocol=http'
aim 'shared=/Applications' "shared=$apps"
if [ "$identity" = - ]; then
  # An ad-hoc signature has no certificate: our two apps, by what they hold (one hash per kind of chip).
  holds_of() { codesign -d -r- "$1" 2>/dev/null | sed -n 's/^#* *designated => //p'; }
  aim "ours='identifier \"com.cr0wer35.souffle\" and certificate leaf = H\"08b81615fd814ca8df767d6120399e3687235888\"'" \
    "ours='identifier \"com.cr0wer35.souffle\" and ($(holds_of "$work/first.app") or $(holds_of "$work/second.app"))'"
fi

run() { # run [VARIABLE=value]...: as the page says, through a pipe; its exit code
  rm -f "$work/opened"
  # macOS's own bash, 3.2, in French: a newer one, from Homebrew, hides what it trips on (an accent right after a variable).
  env HOME="$home" TMPDIR="$work/tmp" LC_ALL=fr_FR.UTF-8 "$@" /bin/bash <"$work/install.sh" >"$work/out" 2>&1 && echo 0 || echo $?
}
version_in() { # the version of the app in that folder, or none
  if [ -d "$1/Souffle.app" ]; then /usr/libexec/PlistBuddy -c 'Print CFBundleShortVersionString' "$1/Souffle.app/Contents/Info.plist"; else echo none; fi
}
left_behind() { # what a run must never leave: a folder beside the app, a download, a disk image still open
  { find "$apps" "$home" -mindepth 1 -maxdepth 2 -name '.souffle*'; find "$work/tmp" -mindepth 1 -maxdepth 1; hdiutil info | grep -F "$work/tmp"; } | wc -l | tr -d ' '
}

# --- What it does -------------------------------------------------------------------------------------------------

printf '{"version":null}' >"$site/version.json"
check "no version on the site: it stops" 1 "$(run)"
check "  and says so" yes "$(says 'pas encore disponible')"

publish 0.1.0 "$work/first.app"
check "a first install" 0 "$(run)"
check "  the app is in Applications" 0.1.0 "$(version_in "$apps")"
check "  with no quarantine, which is what would have it blocked" no "$([[ "$(xattr -r "$apps/Souffle.app")" == *quarantine* ]] && echo yes || echo no)"
check "  still signed as it was" 0 "$(codesign --verify --deep --strict "$apps/Souffle.app" 2>/dev/null && echo 0 || echo 1)"
check "  it is opened, once, from there" "$apps/Souffle.app" "$(cat "$work/opened")"
check "  nothing is left behind" 0 "$(left_behind)"

publish 0.2.0 "$work/second.app"
check "run again, it updates" "0 0.2.0" "$(run) $(version_in "$apps")"
check "  nothing is left behind, the version before included" 0 "$(left_behind)"

# Closing the app ourselves could cut a meeting being recorded: the script waits for the person to do it.
"$apps/Souffle.app/Contents/MacOS/Souffle" 600 &
app_pid=$!
rm -f "$work/out"
run >"$work/code" &
waiting=$!
for _ in $(seq 100); do
  if grep -qs 'Quittez' "$work/out"; then break; fi
  sleep 0.2
done
check "Souffle open: it asks to quit it" yes "$(says 'Quittez')"
check "  and touches nothing meanwhile" yes "$(kill -0 "$app_pid" 2>/dev/null && echo yes || echo no)"
kill "$app_pid"
wait "$app_pid" 2>/dev/null || true
app_pid=""
wait "$waiting"
check "  once it is closed, it goes on" "0 0.2.0" "$(cat "$work/code") $(version_in "$apps")"

# --- What it refuses, the app in place staying as it is -----------------------------------------------------------

refused() { # refused <what> <words> [VARIABLE=value]...
  local what="$1" words="$2"
  shift 2
  check "refused: $what" "1 0.2.0" "$(run "$@") $(version_in "$apps")"
  check "  says why" yes "$(says "$words")"
  check "  opens nothing, leaves nothing behind" "no 0" "$([ -e "$work/opened" ] && echo yes || echo no) $(left_behind)"
}
make_app "$work/other.app" 0.3.0 com.cr0wer35.souffle -
publish 0.3.0 "$work/other.app"
refused "our name, signed by somebody else" 'signature'
make_app "$work/named.app" 0.3.0 com.example.souffle "$identity"
publish 0.3.0 "$work/named.app"
refused "another app" 'signature'
cp -R "$work/second.app" "$work/changed.app"
echo changed >>"$work/changed.app/Contents/Info.plist"
publish 0.3.0 "$work/changed.app"
refused "our app, changed after it was signed" 'signature'
publish 0.3.0 "$work/first.app"
refused "an older app under a newer name" 'version'
printf 'not a disk image' >"$site/installation/Souffle-0.3.0.dmg"
refused "a file that is no disk image" 'ouvert'
rm "$site/installation/Souffle-0.3.0.dmg"
refused "an installer that is not there" 'téléchargé.'
# shellcheck disable=SC2016 # never expanded, that is the point
for version in '0.3' '../../evil' '0.3.0"; touch pwned; "' '$(id)'; do
  printf '{"version":"%s"}' "$version" >"$site/version.json"
  refused "a version that is not one: $version" 'pas encore disponible'
done
rm "$site/version.json"
refused "a site that does not answer" 'répond'
publish 0.2.0 "$work/second.app"
publish 0.1.0 "$work/first.app"
refused "a site that gives an older version again" 'plus récente'
publish 0.2.0 "$work/second.app"
refused "a new app that cannot be put in place: the one before comes back" 'laissé remplacer' TEST_STUCK=stuck
refused "an Intel Mac" 'puce Apple' TEST_ARM=0
refused "macOS 13" 'ou plus récent. Ce Mac' TEST_MACOS=13.6

check "neither the new app nor the one before can be put back: it fails" "1 none" "$(run TEST_STUCK=lost) $(version_in "$apps")"
kept="$(find "$apps" -maxdepth 2 -name before.app)"
check "  the one before is kept" 0.2.0 "$(/usr/libexec/PlistBuddy -c 'Print CFBundleShortVersionString' "$kept/Contents/Info.plist" || true)"
check "  and says where" yes "$(says "$kept")"
rm -rf "${kept%/*}"

rm -rf "$apps/Souffle.app"
make_app "$apps/Souffle.app" 9.9.9 com.example.souffle -
check "another app of the same name is not replaced" "1 9.9.9" "$(run) $(version_in "$apps")"
check "  says why" yes "$(says 'autre app')"
rm -rf "$apps/Souffle.app"

# Versions are numbers, not words: 0.10.0 comes after 0.9.0.
make_app "$work/ninth.app" 0.9.0 com.cr0wer35.souffle "$identity"
make_app "$work/tenth.app" 0.10.0 com.cr0wer35.souffle "$identity"
cp -R "$work/tenth.app" "$apps/Souffle.app"
publish 0.9.0 "$work/ninth.app"
check "0.10.0 is not replaced by 0.9.0" "1 0.10.0" "$(run) $(version_in "$apps")"
rm -rf "$apps/Souffle.app"
publish 0.3.0 "$work/other.app"
# shellcheck disable=SC2329 # called by install.sh, or rather never
codesign() { :; } # what the person's shell may export under the name of a tool
export -f codesign
check "a function named codesign does not stand for the tool" "1 none" "$(run) $(version_in "$apps")"
unset -f codesign
publish 0.2.0 "$work/second.app"

# Cut anywhere by the network, nothing of it runs: the whole is one function, called by the last line.
head -c "$(($(wc -c <"$work/install.sh") - 12))" "$work/install.sh" >"$work/cut.sh"
env HOME="$home" /bin/bash <"$work/cut.sh" >"$work/out" 2>&1 || true
check "a script received in part does nothing" none "$(version_in "$apps")"

chmod a-w "$apps"
check "no right to write in Applications: one's own folder" "0 0.2.0" "$(run) $(version_in "$home/Applications")"
"$home/Applications/Souffle.app/Contents/MacOS/Souffle" 600 &
app_pid=$!
rm -f "$work/out"
run >"$work/code" &
waiting=$!
for _ in $(seq 60); do
  if [ -s "$work/code" ] || grep -qs 'Quittez' "$work/out"; then break; fi
  sleep 0.2
done
check "  open from there, it asks to quit it all the same" yes "$(says 'Quittez')"
kill "$app_pid"
wait "$app_pid" 2>/dev/null || true
app_pid=""
wait "$waiting"
chmod u+w "$apps"
check "  nothing is left behind" 0 "$(left_behind)"
echo "install.sh: all good"
