#!/bin/zsh
# usage: render-design.sh <out dir>
# Draws every screen (<out>/screens) and every shared piece and animation (<out>/pieces) as PNG, with the real app code,
# fonts and animations, for the design canvas (`make canvas`). Asks no permission and reads no user data.
set -euo pipefail
out="${1:?usage: render-design.sh <out dir>}"
mkdir -p "$out"; out="$(cd "$out" && pwd)"
cd "$(dirname "$0")/.."

swift build --build-system native

# A bare bundle, only so that the fonts and animations are found where the app looks for them. Never launched as an app.
bundle="$out/Render.app/Contents"
rm -rf "$out/Render.app" "$out/screens" "$out/pieces"
mkdir -p "$bundle/MacOS" "$bundle/Resources" "$bundle/Frameworks"
cp .build/debug/Souffle "$bundle/MacOS/Souffle"
cp Resources/Info.plist "$bundle/Info.plist"
cp -R Resources/Fonts Resources/Animations "$bundle/Resources/"
cp -R .build/debug/Lottie.framework "$bundle/Frameworks/"

# The macOS symbols the app names anywhere; the renderer skips the names that are not symbols.
grep -rhE 'systemName:|symbol|icon|systemImage|systemSymbolName' Sources/Souffle --include='*.swift' \
  | grep -oE '"[a-z0-9]+(\.[a-z0-9]+)*"' | tr -d '"' | sort -u > "$out/symbols.txt"

"$bundle/MacOS/Souffle" --render-screens "$out/screens"
"$bundle/MacOS/Souffle" --render-design "$out/pieces" "$out/symbols.txt"
rm -rf "$out/Render.app"
