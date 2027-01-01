#!/bin/bash
# Runs the tests, then builds "dist/Paperwork.app". With --install it goes to /Applications instead.
set -euo pipefail
cd "$(dirname "$0")"
tmp=$(mktemp -d); trap 'rm -rf "$tmp"' EXIT
swiftc -swift-version 5 -module-name Paperwork $(ls Sources/*.swift | grep -v /main.swift) Tests/*.swift -o "$tmp/tests" & t=$!
swiftc -swift-version 5 -O -module-name Paperwork Sources/*.swift -o "$tmp/Paperwork" & b=$!
wait $t; wait $b
parts=(invoice page log finds model places profile outdated removing resume preview jobs answers tailor search prepare helper window settings); ids=()
for p in "${parts[@]}"; do "$tmp/tests" "$p" "$PWD/Resources/fonts" > "$tmp/$p.txt" 2>&1 & ids+=($!); done
/usr/bin/python3 -I -B Tests/test_finder.py > "$tmp/finder.txt" 2>&1 & f=$!
bad=0
for i in "${!parts[@]}"; do wait "${ids[$i]}" || bad=1; grep -v '^ok ' "$tmp/${parts[$i]}.txt" || true; done
if wait $f; then echo "finder: $(grep -o '^Ran [0-9]*' "$tmp/finder.txt" | cut -c5-) passed"; else bad=1; cat "$tmp/finder.txt"; fi
[ $bad = 0 ] || { echo "Tests failed"; exit 1; }
app="dist/Paperwork.app"
rm -rf "$app"; mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp Info.plist "$app/Contents/Info.plist"
cp -R Resources/fonts Resources/jobs Resources/AppIcon.icns extension "$app/Contents/Resources/"
mv "$tmp/Paperwork" "$app/Contents/MacOS/Paperwork"
codesign --force --sign - "$app"
# The Chrome helper in a real browser, with this app at the other end.
if command -v node > /dev/null && ls -d ~/Library/Caches/ms-playwright/chromium-* > /dev/null 2>&1; then
    node --test Tests/form.test.mjs > "$tmp/form.txt" 2>&1 && echo "form: $(grep -oE 'pass [0-9]+' "$tmp/form.txt" | cut -c6-) passed" || { cat "$tmp/form.txt"; echo "Tests failed"; exit 1; }
else echo "form: skipped, it needs node and a Chromium from Playwright"; fi
echo "Built $app"
if [ "${1:-}" = "--install" ]; then
    to="/Applications/Paperwork.app"; on=$(pgrep -f "^$to/Contents/MacOS/Paperwork" || true)
    [ -z "$on" ] || { kill $on; while kill -0 $on 2>/dev/null; do sleep 0.1; done; }
    rm -rf "$to"; ditto "$app" "$to"
    rm -rf "$app"       # or Spotlight shows the app twice
    [ -z "$on" ] || open -g "$to" --args --quiet
    echo "Installed $to"
fi
