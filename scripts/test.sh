#!/usr/bin/env bash
# Runs the Swift Testing suites with the Command Line Tools alone (no Xcode).
# The Testing framework ships in a folder SwiftPM does not search without Xcode, so we point at it.
# Works with macOS /bin/bash 3.2: no empty array expansion under `set -u`.
set -euo pipefail
cd "$(dirname "$0")/.."

FRAMEWORKS=/Library/Developer/CommandLineTools/Library/Developer/Frameworks
LIBS=/Library/Developer/CommandLineTools/Library/Developer/usr/lib
# Only when the active toolchain is the Command Line Tools: with Xcode selected (CI), Xcode's own
# Testing module must be used, never the CLT copy built for another compiler version.
if [[ "$(xcode-select -p 2>/dev/null)" == *CommandLineTools* && -d "$FRAMEWORKS/Testing.framework" ]]; then
  swift test --build-system native \
    -Xswiftc "-F$FRAMEWORKS" -Xlinker "-F$FRAMEWORKS" \
    -Xlinker -rpath -Xlinker "$FRAMEWORKS" -Xlinker -rpath -Xlinker "$LIBS" "$@"
else
  swift test --build-system native "$@"
fi
