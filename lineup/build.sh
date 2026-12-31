#!/bin/bash
# Runs the tests, then builds "dist/Lineup.app".
set -euo pipefail
cd "$(dirname "$0")"
tmp=$(mktemp -d); trap 'rm -rf "$tmp"' EXIT
swiftc -swift-version 5 -module-name Lineup $(ls Sources/*.swift | grep -v /main.swift) Tests/main.swift -o "$tmp/tests" & t=$!
swiftc -swift-version 5 -O -module-name Lineup Sources/*.swift -o "$tmp/Lineup" & b=$!
wait $t; wait $b
"$tmp/tests" "$PWD/Tests"
app="dist/Lineup.app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp Info.plist "$app/Contents/Info.plist"
cp Resources/AppIcon.icns "$app/Contents/Resources/"
mv "$tmp/Lineup" "$app/Contents/MacOS/Lineup"
codesign --force --sign - "$app"
# Other tools find the command line here.
data="${LINEUP_HOME:-$HOME/Library/Application Support/Lineup}"
mkdir -p -m 700 "$data"
echo "$PWD/$app/Contents/MacOS/Lineup" > "$data/command-path"
echo "Built $app"
