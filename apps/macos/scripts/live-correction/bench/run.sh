#!/usr/bin/env bash
# How often the corrections are right: the app's prompt, reply parser and diff, on a corpus of typed lines.
# The model is called through the `claude` command line (no API key read); only lines of the corpus are sent.
#
#   ./scripts/live-correction/bench/run.sh tune      one corpus
#   ./scripts/live-correction/bench/run.sh check 3   three times each line: the model does not always answer the same
#   ./scripts/live-correction/bench/run.sh punctuation 1 punctuation   with a choice of « Ce que Souffle corrige » on
#   BENCH_MODEL=mistral-small-4 ./scripts/live-correction/bench/run.sh check     another model, at its host, with times and price
#
# The names are in `CorrectionProviders.swift`; their keys are read from the environment, never written (`compare.sh` asks for them).
set -euo pipefail
here="$(cd "$(dirname "$0")" && pwd)"
app="$here/../../.."
work="$app/.build/correction-bench"
rm -rf "$work/Sources/CorrectionBench"
mkdir -p "$work/Sources/CorrectionBench" "$work/empty"
rsync -a --delete "$app/Sources/SouffleCore" "$work/Sources/"
rsync -a "$here"/*.swift "$app/scripts/models/Provider.swift" "$work/Sources/CorrectionBench/"
cat > "$work/Package.swift" <<'P'
// swift-tools-version: 6.0
import PackageDescription
let package = Package(name: "CorrectionBench", platforms: [.macOS(.v14)], targets: [
    .target(name: "SouffleCore"),
    .executableTarget(name: "CorrectionBench", dependencies: ["SouffleCore"], swiftSettings: [.swiftLanguageMode(.v5)]),
])
P
if ! swift build --build-system native --package-path "$work" > "$work/build.log" 2>&1; then
  grep error "$work/build.log" | sort -u >&2; exit 1
fi
corpus="$(cd "$here/../corpus" && pwd)/${1:-tune}.txt"
cd "$work/empty"
exec "$work/.build/debug/CorrectionBench" "$corpus" "${2:-1}" "${@:3}"
