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

"$ROOT/scripts/bundle.sh"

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
