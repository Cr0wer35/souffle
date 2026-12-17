#!/usr/bin/env bash
# Builds Souffle in release mode and assembles dist/Souffle.app (ad-hoc signed).
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
# APP_PATH builds elsewhere (e.g. to test a bundle without replacing the app in use).
APP="${APP_PATH:-$ROOT/dist/Souffle.app}"

cd "$ROOT"
# The default build system fails with the Command Line Tools alone; the native one works.
BUILD_FLAGS=(-c release --build-system native)
# LIVE_CORRECTION_PROBE=1 compiles the live-correction stress probe in (tasks/live-correction/plan.md).
# Never shipped: make-dmg.sh refuses such a binary.
if [[ "${LIVE_CORRECTION_PROBE:-}" == "1" ]]; then
  BUILD_FLAGS+=(-Xswiftc -DLIVE_CORRECTION_PROBE)
fi
swift build "${BUILD_FLAGS[@]}"
BIN_DIR="$(swift build "${BUILD_FLAGS[@]}" --show-bin-path)"
BIN="$BIN_DIR/Souffle"

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources" "$APP/Contents/Frameworks"
cp "$BIN" "$APP/Contents/MacOS/Souffle"
cp "$ROOT/Resources/Info.plist" "$APP/Contents/Info.plist"
if compgen -G "$ROOT/Resources/Fonts/*.ttf" >/dev/null; then
  mkdir -p "$APP/Contents/Resources/Fonts"
  cp "$ROOT"/Resources/Fonts/*.ttf "$APP/Contents/Resources/Fonts/"
  # Licence OFL : elle accompagne la police partout où elle est distribuée.
  cp "$ROOT"/Resources/Fonts/*.txt "$APP/Contents/Resources/Fonts/"
fi

# Lottie (precompiled framework, dynamically linked; rpath @executable_path/../Frameworks set in Package.swift).
cp -R "$BIN_DIR/Lottie.framework" "$APP/Contents/Frameworks/"
mkdir -p "$APP/Contents/Resources/Animations"
cp "$ROOT"/Resources/Animations/*.json "$APP/Contents/Resources/Animations/"

# App icon, drawn by the app itself from the logo.
ICONSET="$(mktemp -d)/AppIcon.iconset"
"$BIN" --render-iconset "$ICONSET"
iconutil --convert icns --output "$APP/Contents/Resources/AppIcon.icns" "$ICONSET"
rm -rf "$(dirname "$ICONSET")"

# Signature with the hardened runtime, as the notarised build will have.
# macOS ties the Accessibility grant to the signature: with an ad-hoc signature it is lost on every
# rebuild, with a stable certificate it is kept. Default: the local "Souffle Dev" certificate if present.
IDENTITY="${SIGN_IDENTITY:-Souffle Dev}"
if ! security find-identity -p codesigning | grep -q "\"$IDENTITY\""; then
  echo "No \"$IDENTITY\" certificate: ad-hoc signature (Accessibility will be asked again after each build)."
  IDENTITY="-"
fi
# Nested code first: the app's signature seals the framework's.
codesign --force --options runtime --sign "$IDENTITY" "$APP/Contents/Frameworks/Lottie.framework"
codesign --force --options runtime --entitlements "$ROOT/Resources/Souffle.entitlements" --sign "$IDENTITY" "$APP"
echo "Built $APP"
