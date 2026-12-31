#!/bin/bash
# Runs the tests, then builds "dist/Topside.app".
set -euo pipefail
cd "$(dirname "$0")"
tmp=$(mktemp -d); trap 'rm -rf "$tmp"' EXIT
swiftc -swift-version 5 Sources/Core.swift Sources/Away.swift Sources/Limits.swift Sources/Codex.swift Sources/Store.swift Sources/Mac.swift Sources/Network.swift Sources/Day.swift Sources/Answer.swift Sources/Usage.swift Sources/Cleanup.swift Sources/Category.swift Sources/Logos.swift Sources/Subscriptions.swift Sources/Tool.swift Sources/Review.swift Sources/Pending.swift Sources/CloudBill.swift Sources/Paper.swift Tests/main.swift -o "$tmp/tests" & t=$!
swiftc -swift-version 5 -O Sources/*.swift -o "$tmp/Topside" & b=$!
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
