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

# App icon, drawn by the app itself from the logo.
ICONSET="$(mktemp -d)/AppIcon.iconset"
"$BIN" --render-iconset "$ICONSET"
iconutil --convert icns --output "$APP/Contents/Resources/AppIcon.icns" "$ICONSET"
rm -rf "$(dirname "$ICONSET")"

# Ad-hoc signature with the hardened runtime, as the notarised build will have.
# macOS ties the Accessibility grant to the signature, so each rebuild asks again.
codesign --force --options runtime --entitlements "$ROOT/Resources/Souffle.entitlements" --sign - "$APP"
echo "Built $APP"
