#!/usr/bin/env bash
# Runs the Swift Testing suites with the Command Line Tools alone (no Xcode).
# The Testing framework ships in a folder SwiftPM does not search without Xcode, so we point at it.
# Works with macOS /bin/bash 3.2: no empty array expansion under `set -u`.
set -euo pipefail
cd "$(dirname "$0")/.."

FRAMEWORKS=/Library/Developer/CommandLineTools/Library/Developer/Frameworks
LIBS=/Library/Developer/CommandLineTools/Library/Developer/usr/lib
if [[ -d "$FRAMEWORKS/Testing.framework" ]]; then
  swift test --build-system native \
    -Xswiftc "-F$FRAMEWORKS" -Xlinker "-F$FRAMEWORKS" \
    -Xlinker -rpath -Xlinker "$FRAMEWORKS" -Xlinker -rpath -Xlinker "$LIBS" "$@"
else
  swift test --build-system native "$@"
fi
