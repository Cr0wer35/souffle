#!/usr/bin/env bash
# What Claude makes of a meeting with the app's own prompts: the compte rendu with the user's notes, then questions
# asked to both models. The meeting is made up (`meeting.txt`); the model is called through the `claude` command line
# (no API key read).
#
#   ./scripts/meeting-claude/run.sh                  the compte rendu, then every question to Haiku and Opus
#   ./scripts/meeting-claude/run.sh --style=short    the compte rendu in one style; --style=custom takes the instructions after it
#   ./scripts/meeting-claude/run.sh "Qui signe ?"    one question, to both
set -euo pipefail
here="$(cd "$(dirname "$0")" && pwd)"
app="$here/../.."
work="$app/.build/meeting-claude"
mkdir -p "$work/Sources/MeetingClaude" "$work/empty"
rsync -a --delete "$app/Sources/SouffleCore" "$work/Sources/"
rsync -a "$here/main.swift" "$work/Sources/MeetingClaude/"
cat > "$work/Package.swift" <<'P'
// swift-tools-version: 6.0
import PackageDescription
let package = Package(name: "MeetingClaude", platforms: [.macOS(.v14)], targets: [
    .target(name: "SouffleCore"),
    .executableTarget(name: "MeetingClaude", dependencies: ["SouffleCore"], swiftSettings: [.swiftLanguageMode(.v5)]),
])
P
if ! swift build --build-system native --package-path "$work" > "$work/build.log" 2>&1; then
  grep error "$work/build.log" | sort -u >&2; exit 1
fi
cd "$work/empty"
exec "$work/.build/debug/MeetingClaude" "$here/${MEETING:-meeting}.txt" "$@"
