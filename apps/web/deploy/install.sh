#!/bin/bash
# Installs Souffle on a Mac, or updates it: curl -fsSL https://trysouffle.com/install.sh | bash
#
# It downloads the version the site gives, checks that the app is signed by Souffle, puts it in Applications and opens it.
# No password asked, nothing kept beside the app. Served from the installers' folder of the VPS, which only ship.sh
# writes: never from the pages, which a build makes. What it cannot protect: the command itself, which people copy from a
# page. Proved by install-test.sh.
#
# All of it is in functions, called by the last line: received in part, it does nothing. Written for macOS's own bash, 3.2,
# which takes the first byte of an accent for a part of the name before it: « ${version}… », never « $version… ».
set -euo pipefail

# The tools of macOS and no others, whatever the Mac has installed or the person's shell exports under their names.
while read -r _ _ name; do unset -f "$name"; done < <(declare -F)
PATH=/usr/bin:/bin:/usr/sbin:/sbin
site=https://trysouffle.com
protocol=https
shared=/Applications
# The app's name and the certificate that signs it (apps/macos/scripts/create-dev-certificate.sh). Whoever took the site
# alone could not make an app that passes; ship.sh reads this line too, and sends no installer it would refuse.
ours='identifier "com.cr0wer35.souffle" and certificate leaf = H"08b81615fd814ca8df767d6120399e3687235888"'

work="" # the download, in the temporary folder
beside="" # the app being put in place, next to where it goes: a rename then replaces it at once
app="" # where it goes
installed=no

say() { printf '%s\n' "$*"; }
stop() {
  printf '\n%s\n' "$*" >&2
  exit 1
}

clean_up() {
  local code=$?
  [ -z "$work" ] || hdiutil detach -quiet -force "$work/image" >/dev/null 2>&1 || true
  # Stopped between the two renames: the app of before goes back. If it cannot, it stays where it is, never removed.
  if [ -n "$beside" ] && [ -d "$beside/before.app" ] && [ ! -e "$app" ] && ! mv "$beside/before.app" "$app" 2>/dev/null; then
    printf '%s\n' "L’ancienne app est gardée ici : $beside/before.app" >&2
  elif [ -n "$beside" ]; then
    rm -rf "$beside" 2>/dev/null || true
  fi
  [ -z "$work" ] || rm -rf "$work"
  # bash 3.2 forgets, here, that an error of its own ended the script.
  [ "$installed" = yes ] || [ "$code" != 0 ] || code=1
  exit "$code"
}

fetch() { curl -q --fail --location --proto "=$protocol" --connect-timeout 20 "$@"; }

check_mac() {
  [ "$(id -u)" != 0 ] || stop "Lancez la commande sans sudo : Souffle s’installe pour vous, sans mot de passe."
  [ "$(sysctl -n hw.optional.arm64 2>/dev/null || true)" = 1 ] || stop "Souffle demande un Mac avec puce Apple (M1 ou plus récent)."
  local macos
  macos="$(sw_vers -productVersion)"
  [ "${macos%%.*}" -ge 14 ] || stop "Souffle demande macOS 14 ou plus récent. Ce Mac a macOS $macos."
}

latest_version() { # exactly {"version":"1.2.3"}, or nothing is installed
  local answer
  answer="$(fetch --silent --max-time 30 "$site/version.json")" || stop "trysouffle.com ne répond pas. Vérifiez votre connexion, puis relancez la commande."
  [[ "$answer" =~ ^\{\"version\":\"([0-9]+\.[0-9]+\.[0-9]+)\"\}$ ]] || stop "Souffle n’est pas encore disponible. Revenez bientôt sur trysouffle.com."
  printf '%s' "${BASH_REMATCH[1]}"
}

choose_place() { # Applications, or one's own folder of that name on a Mac whose owner is somebody else
  local folder="$shared"
  if [ ! -w "$folder" ]; then
    folder="$HOME/Applications"
    mkdir -p "$folder"
  fi
  app="$folder/Souffle.app"
  if [ -e "$app" ] && [ "$(value_in "$app" CFBundleIdentifier)" != com.cr0wer35.souffle ]; then
    stop "Une autre app s’appelle déjà Souffle dans $folder. Renommez-la, puis relancez la commande."
  fi
}

refuse_older() { # refuse_older <version>: a site that gives an old version again would bring back what was fixed since
  local here
  here="$(value_in "$app" CFBundleShortVersionString)"
  if is_newer "$here" "$1"; then
    stop "Vous avez déjà une version plus récente de Souffle ($here). Le site donne la $1 : rien n’a été changé."
  fi
}

is_newer() { # is_newer <a> <b>: 0.10.0 is newer than 0.9.0; what is not three numbers never is
  local a b i
  [[ "$1" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] || return 1
  IFS=. read -r -a a <<<"$1"
  IFS=. read -r -a b <<<"$2"
  for i in 0 1 2; do
    if [ "${a[i]}" -ne "${b[i]}" ]; then [ "${a[i]}" -gt "${b[i]}" ]; return; fi
  done
  return 1
}

value_in() { /usr/libexec/PlistBuddy -c "Print $2" "$1/Contents/Info.plist" 2>/dev/null || true; }

download() { # download <version>: the app, checked, in $beside/Souffle.app
  local version="$1" image="$work/Souffle.dmg" new="$beside/Souffle.app"
  say "Téléchargement de Souffle ${version}…"
  fetch --progress-bar --output "$image" "$site/installation/Souffle-$version.dmg" ||
    stop "Souffle n’a pas pu être téléchargé. Vérifiez votre connexion, puis relancez la commande."
  mkdir "$work/image"
  hdiutil attach -quiet -nobrowse -readonly -noautoopen -mountpoint "$work/image" "$image" >/dev/null 2>&1 ||
    stop "Le fichier téléchargé n’a pas pu être ouvert. Relancez la commande."
  # The copy is what is checked, since it is what will run.
  ditto "$work/image/Souffle.app" "$new" || stop "Souffle n’a pas pu être copié. Vérifiez la place libre sur votre Mac."
  hdiutil detach -quiet "$work/image" >/dev/null 2>&1 || true
  if ! codesign --verify --deep --strict -R="$ours" "$new" 2>/dev/null; then
    stop "La signature de l’app n’est pas celle de Souffle : rien n’a été installé. Écrivez-nous, l’adresse est sur trysouffle.com."
  fi
  [ "$(value_in "$new" CFBundleShortVersionString)" = "$version" ] ||
    stop "Le fichier reçu n’est pas la version ${version} : rien n’a été installé. Réessayez plus tard."
}

is_open() { # by its place, letter for letter: a folder's name may hold signs that mean something in a pattern
  ps -xo command= | APP="$app/Contents/MacOS/Souffle" awk 'index($0, ENVIRON["APP"]) == 1 { open = 1 } END { exit !open }'
}

wait_until_closed() { # never closed from here: a meeting may be recording
  is_open || return 0
  say "Souffle est ouvert. Quittez-le (son icône en haut de l’écran, puis Quitter) : la suite se fait toute seule."
  while is_open; do sleep 1; done
}

put_in_place() {
  local refused="macOS n’a pas laissé remplacer l’app. Mettez l’ancienne à la corbeille, puis relancez la commande."
  if [ -e "$app" ]; then mv "$app" "$beside/before.app" 2>/dev/null || stop "$refused"; fi
  mv "$beside/Souffle.app" "$app" 2>/dev/null || stop "$refused"
}

main() {
  local version
  check_mac
  version="$(latest_version)"
  choose_place
  refuse_older "$version"
  trap clean_up EXIT
  trap 'exit 130' INT TERM HUP
  work="$(mktemp -d)"
  beside="$(mktemp -d "${app%/*}/.souffle.XXXXXX")"
  download "$version"
  wait_until_closed
  put_in_place
  installed=yes
  open "$app"
  say "Souffle $version est installé. À vous de parler."
}

main "$@"
