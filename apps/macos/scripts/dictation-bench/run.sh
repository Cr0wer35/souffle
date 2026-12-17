#!/usr/bin/env bash
# How good a dictation comes out: the app's own rules and prompt, on a corpus of made-up sentences, with Claude asked as the app asks.
#
#   ANTHROPIC_API_KEY=… ./scripts/dictation-bench/run.sh tune      one corpus
#   ANTHROPIC_API_KEY=… ./scripts/dictation-bench/run.sh check 3   three times each sentence: the model does not always answer the same
#   … run.sh check 3 careful                                       with « Soignée » instead of « Rapide »
#
# The key is read from the environment, never shown nor written. Only the corpus is sent. Both corpora, three times: a few cents.
set -euo pipefail
here="$(cd "$(dirname "$0")" && pwd)"
app="$here/../.."
[[ -n ${ANTHROPIC_API_KEY:-} ]] || { echo "ANTHROPIC_API_KEY is empty: nothing was sent." >&2; exit 1; }
work="$app/.build/dictation-bench"
rm -rf "$work/Sources/DictationBench"
mkdir -p "$work/Sources/DictationBench"
rsync -a --delete "$app/Sources/SouffleCore" "$work/Sources/"
rsync -a "$here"/*.swift "$work/Sources/DictationBench/"
cat > "$work/Package.swift" <<'P'
// swift-tools-version: 6.0
import PackageDescription
let package = Package(name: "DictationBench", platforms: [.macOS(.v14)], targets: [
    .target(name: "SouffleCore"),
    .executableTarget(name: "DictationBench", dependencies: ["SouffleCore"], swiftSettings: [.swiftLanguageMode(.v5)]),
])
P
if ! swift build --build-system native --package-path "$work" > "$work/build.log" 2>&1; then
  grep error "$work/build.log" | sort -u >&2; exit 1
fi
exec "$work/.build/debug/DictationBench" "$here/corpus/${1:-tune}.txt" "${2:-1}" "${3:-fast}"
