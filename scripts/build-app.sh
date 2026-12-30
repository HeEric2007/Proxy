#!/bin/bash
# Builds build/Proxy.app. Usage: scripts/build-app.sh [debug|release]
set -euo pipefail
cd "$(dirname "$0")/.."
config="${1:-release}"
swift build -c "$config" --product Proxy
bin="$(swift build -c "$config" --show-bin-path)/Proxy"
app="build/Proxy.app"
mkdir -p "$app/Contents/MacOS"
cp Resources/Info.plist "$app/Contents/Info.plist"
cp "$bin" "$app/Contents/MacOS/Proxy"
# Folders on the Desktop can pick up Finder metadata, which code signing rejects.
xattr -cr "$app"
codesign --force --sign - "$app"
echo "Built $app"
