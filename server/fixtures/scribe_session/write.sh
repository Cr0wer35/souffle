#!/usr/bin/env bash
# Writes `cases.json`: the settings the Mac app puts in the address of its transcription socket, for each of its choices, found
# by the app's own code (`ElevenLabsRequest`). `relay::scribe_session` must find the same ones. Written on 2026-12-17, from the
# app at 54af548; no longer runs once the app takes these settings from the server: the cases stay.
set -euo pipefail
here="$(cd "$(dirname "$0")" && pwd)"
core="$here/../../../apps/macos/Sources/SouffleCore"
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
find "$core" -name '*.swift' -print0 | xargs -0 swiftc -swift-version 6 -suppress-warnings -o "$work/write" "$here/main.swift"
"$work/write" > "$work/cases.json"
mv "$work/cases.json" "$here/cases.json"
