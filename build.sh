#!/bin/zsh
# Builds DialogSort.app next to this script (ad-hoc signed).
set -euo pipefail
cd "${0:A:h}"

app=build/DialogSort.app
rm -rf "$app"
mkdir -p "$app/Contents/MacOS" build/module-cache
cp Info.plist "$app/Contents/Info.plist"
swiftc -O -swift-version 5 -module-cache-path build/module-cache \
    Sources/main.swift -o "$app/Contents/MacOS/DialogSort"
codesign --force --sign - "$app"
echo "Built $PWD/$app"
