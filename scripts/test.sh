#!/usr/bin/env bash
# Run `swift test` with swift-testing on a Command Line Tools–only toolchain.
# CLT ships Testing.framework outside SwiftPM's default search path, so add it explicitly.
set -euo pipefail
cd "$(dirname "$0")/.."
F="$(xcode-select -p)/Library/Developer/Frameworks"
exec swift test \
  -Xswiftc -F -Xswiftc "$F" \
  -Xlinker -F -Xlinker "$F" \
  -Xlinker -rpath -Xlinker "$F" \
  "$@"
