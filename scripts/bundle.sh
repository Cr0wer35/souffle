#!/usr/bin/env bash
# Builds Souffle in release mode and assembles dist/Souffle.app (ad-hoc signed).
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
APP="$ROOT/dist/Souffle.app"

cd "$ROOT"
# The default build system fails with the Command Line Tools alone; the native one works.
swift build -c release --build-system native
BIN="$(swift build -c release --build-system native --show-bin-path)/Souffle"

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN" "$APP/Contents/MacOS/Souffle"
cp "$ROOT/Resources/Info.plist" "$APP/Contents/Info.plist"

# Ad-hoc signature: macOS ties the Accessibility grant to it, so each rebuild asks again.
codesign --force --sign - "$APP"
echo "Built $APP"
