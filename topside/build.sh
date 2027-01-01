#!/bin/bash
# Runs the tests, then builds "dist/Topside.app".
set -euo pipefail
cd "$(dirname "$0")"
tmp=$(mktemp -d); trap 'rm -rf "$tmp"' EXIT
swiftc -swift-version 5 -Onone -wmo $(ls Sources/*.swift | grep -v /main.swift) Tests/main.swift -o "$tmp/tests" & t=$!
swiftc -swift-version 5 -O -wmo Sources/*.swift -o "$tmp/Topside" & b=$!
cc -O2 -Wall -Wextra Hook/answer.c -o "$tmp/answer"
wait $t; wait $b
"$tmp/tests" "$tmp/answer"
app="dist/Topside.app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp Info.plist "$app/Contents/Info.plist"
cp logos.json "$app/Contents/Resources/logos.json"
cp Resources/AppIcon.icns "$app/Contents/Resources/"
mv "$tmp/Topside" "$app/Contents/MacOS/Topside"
mv "$tmp/answer" "$app/Contents/Resources/answer"
codesign --force --sign - "$app/Contents/Resources/answer"
codesign --force --sign - "$app"
echo "Built $app"
