#!/usr/bin/env bash
# Corrects a word in each layout of `page.html` through the app's own field reader, in a separate Chrome opened in the
# background: its own empty profile, no focus taken, quit at the end. The terminal needs the Accessibility permission.
set -euo pipefail
here="$(cd "$(dirname "$0")" && pwd)"
app="$here/../.."
work="$app/.build/web-fields"
mkdir -p "$work/Sources/WebFields"
rsync -a --delete "$app/Sources/SouffleCore" "$work/Sources/"
rsync -a "$here/main.swift" "$app/Sources/Souffle/Dictation/Context/AXNode.swift" \
  "$app/Sources/Souffle/Dictation/Context/FieldReading.swift" "$work/Sources/WebFields/"
cat > "$work/Package.swift" <<'P'
// swift-tools-version: 6.0
import PackageDescription
let package = Package(name: "WebFields", platforms: [.macOS(.v14)], targets: [
    .target(name: "SouffleCore"),
    .executableTarget(name: "WebFields", dependencies: ["SouffleCore"], swiftSettings: [.swiftLanguageMode(.v5)]),
])
P
if ! swift build --build-system native --package-path "$work" > "$work/build.log" 2>&1; then
  grep error "$work/build.log" | sort -u >&2; exit 1
fi
profile="$(mktemp -d)"
open -g -n -a "Google Chrome" --args --user-data-dir="$profile" --no-first-run --no-default-browser-check \
  --force-renderer-accessibility "file://$here/page.html"
pid=""
for _ in $(seq 50); do
  pid="$(pgrep -f "Google Chrome.app/Contents/MacOS/Google Chrome --user-data-dir=$profile" | head -1 || true)"
  [ -n "$pid" ] && break
  perl -e 'select undef,undef,undef,0.1'
done
trap 'kill "$pid" 2>/dev/null || true; sleep 1; rm -rf "$profile"' EXIT
"$work/.build/debug/WebFields" "$pid"
