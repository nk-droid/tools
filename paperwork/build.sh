#!/bin/bash
# Runs the tests, then builds "dist/Paperwork.app". With --install it also goes to /Applications.
set -euo pipefail
cd "$(dirname "$0")"
tmp=$(mktemp -d); trap 'rm -rf "$tmp"' EXIT
swiftc -swift-version 5 -module-name Paperwork $(ls Sources/*.swift | grep -v /main.swift) Tests/main.swift -o "$tmp/tests" & t=$!
swiftc -swift-version 5 -O -module-name Paperwork Sources/*.swift -o "$tmp/Paperwork" & b=$!
wait $t; wait $b
parts=(invoice page log finds model places profile resume window); ids=()
for p in "${parts[@]}"; do "$tmp/tests" "$p" "$PWD/Resources/fonts" > "$tmp/$p.txt" 2>&1 & ids+=($!); done
bad=0
for i in "${!parts[@]}"; do wait "${ids[$i]}" || bad=1; grep -v '^ok ' "$tmp/${parts[$i]}.txt" || true; done
[ $bad = 0 ] || { echo "Tests failed"; exit 1; }
app="dist/Paperwork.app"
rm -rf "$app"; mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp Info.plist "$app/Contents/Info.plist"
cp -R Resources/fonts Resources/AppIcon.icns "$app/Contents/Resources/"
mv "$tmp/Paperwork" "$app/Contents/MacOS/Paperwork"
codesign --force --sign - "$app"
echo "Built $app"
if [ "${1:-}" = "--install" ]; then
    to="/Applications/Paperwork.app"; on=$(pgrep -f "^$to/Contents/MacOS/Paperwork" || true)
    [ -z "$on" ] || { kill $on; while kill -0 $on 2>/dev/null; do sleep 0.1; done; }
    rm -rf "$to"; ditto "$app" "$to"
    [ -z "$on" ] || open -g "$to" --args --quiet
    echo "Installed $to"
fi
