#!/usr/bin/env bash
# Builds dist/Souffle-<version>.dmg.
#
# Without configuration: ad-hoc signed DMG, fine for a few friends
#   (they open it from System Settings > Privacy & Security > "Open Anyway").
# With an Apple Developer account, set both variables to get a DMG that opens without warning:
#   DEVELOPER_ID="Developer ID Application: Your Name (TEAMID)"
#   NOTARY_PROFILE=souffle   # created once with: xcrun notarytool store-credentials souffle
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
APP="$ROOT/dist/Souffle.app"

# The live-correction stress probe never ships.
if [[ -n "${LIVE_CORRECTION_PROBE:-}" ]]; then
  echo "LIVE_CORRECTION_PROBE is set: a DMG is never built with the live-correction probe." >&2
  exit 1
fi

"$ROOT/scripts/bundle.sh"

# Second guard, on the binary itself (a build left over with the probe would carry its symbols).
# nm runs on its own so a failure to read the binary refuses the DMG instead of passing the guard.
SYMBOLS="$(nm "$APP/Contents/MacOS/Souffle")" || { echo "nm could not read the binary: refusing to build the DMG." >&2; exit 1; }
if grep LiveCorrectionProbe >/dev/null <<<"$SYMBOLS"; then
  echo "The binary contains the live-correction probe: rebuild without LIVE_CORRECTION_PROBE." >&2
  exit 1
fi

VERSION="$(/usr/libexec/PlistBuddy -c "Print CFBundleShortVersionString" "$APP/Contents/Info.plist")"
DMG="$ROOT/dist/Souffle-$VERSION.dmg"

if [[ -n "${DEVELOPER_ID:-}" ]]; then
  codesign --force --options runtime --timestamp \
    --entitlements "$ROOT/Resources/Souffle.entitlements" \
    --sign "$DEVELOPER_ID" "$APP"
fi

# Disk image with the app and a shortcut to /Applications for drag-and-drop install.
STAGE="$(mktemp -d)"
cp -R "$APP" "$STAGE/"
ln -s /Applications "$STAGE/Applications"
rm -f "$DMG"
hdiutil create -volname "Souffle" -srcfolder "$STAGE" -ov -format UDZO "$DMG" >/dev/null
rm -rf "$STAGE"

if [[ -n "${DEVELOPER_ID:-}" ]]; then
  codesign --force --timestamp --sign "$DEVELOPER_ID" "$DMG"
  if [[ -n "${NOTARY_PROFILE:-}" ]]; then
    xcrun notarytool submit "$DMG" --keychain-profile "$NOTARY_PROFILE" --wait
    xcrun stapler staple "$DMG"
  fi
  echo "Signed DMG: $DMG"
else
  echo "DMG not notarised (friends follow docs/install.md): $DMG"
fi
