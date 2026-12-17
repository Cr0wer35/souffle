#!/usr/bin/env bash
# The conversion of the Mac's sound, fed memory that is taken back after each piece, as macOS does when a device changes:
# reading it again crashed a recording (2026-12-17). No sound, no window, no permission; ten seconds. Run it after any
# change in `PCMDownsampler`.
set -euo pipefail
app="$(cd "$(dirname "$0")/../.." && pwd)"
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
grep -v '^import SouffleCore' "$app/Sources/Souffle/Meetings/Capture/PCMDownsampler.swift" > "$work/PCMDownsampler.swift"
cp "$app"/scripts/sound-memory/main.swift "$(grep -rl 'enum AudioLevel' "$app/Sources/SouffleCore")" "$work/"
swiftc -O -swift-version 5 "$work"/*.swift -o "$work/check"
"$work/check"
