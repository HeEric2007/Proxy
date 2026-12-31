#!/bin/bash
# Builds build/Proxy.zip for a GitHub release.
set -euo pipefail
cd "$(dirname "$0")/.."
scripts/build-app.sh release
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
app="$work/Proxy.app"
ditto --norsrc --noextattr build/Proxy.app "$app"
# Leaves out debugging details, which include folder names from this Mac and are almost half of the app.
/usr/bin/strip -x "$app/Contents/MacOS/Proxy"
if grep -aq "$HOME" "$app/Contents/MacOS/Proxy"; then
    echo "The app still contains your home folder's name." >&2
    exit 1
fi
codesign --force --sign - "$app"
codesign --verify --strict "$app"
rm -f build/Proxy.zip
ditto -c -k --norsrc --noextattr --keepParent "$app" build/Proxy.zip
echo "Packaged build/Proxy.zip"
