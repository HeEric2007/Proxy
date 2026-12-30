#!/bin/bash
# Runs the tests. With only the Command Line Tools installed, Swift needs to be told where Testing lives.
set -euo pipefail
cd "$(dirname "$0")/.."
dev="$(xcode-select -p)"
flags=()
if [[ "$dev" == *CommandLineTools* ]]; then
    fw="$dev/Library/Developer/Frameworks"
    lib="$dev/Library/Developer/usr/lib"
    flags=(-Xswiftc -F -Xswiftc "$fw" -Xlinker -F -Xlinker "$fw"
           -Xlinker -rpath -Xlinker "$fw" -Xlinker -rpath -Xlinker "$lib")
fi
swift test --scratch-path .build/tests ${flags[@]+"${flags[@]}"} "$@"
