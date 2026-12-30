#!/bin/bash
# Runs the tests, then lets Chrome start the helper. Undo it with: ./setup.sh --remove
# Options: --quick skips the tests in a browser, --profile <folder> sets up another browser profile, for testing.
set -euo pipefail
cd "$(dirname "$0")"
here=$(pwd -P); name=local.pinpoint; id=kkkonjagpccdamffidhpjlpimbfmepap
hosts="$HOME/Library/Application Support/Google/Chrome/NativeMessagingHosts"; remove=; quick=
while [ $# -gt 0 ]; do
  case $1 in
    --remove) remove=1 ;;
    --quick) quick=1 ;;
    --profile) hosts="${2:?Which folder?}/NativeMessagingHosts"; shift ;;
    *) echo "I don't know $1. Use --remove, --quick or --profile <folder>." >&2; exit 1 ;;
  esac
  shift
done
file="$hosts/$name.json"

if [ -n "$remove" ]; then
  rm -f "$file"
  echo "The helper is no longer connected to Chrome."
  echo "To finish, open chrome://extensions and click Remove on Pinpoint. That deletes its notes too."
  exit
fi

/usr/bin/python3 -c "" 2>/dev/null || { echo "Python is missing. Install Apple's command line tools with: xcode-select --install" >&2; exit 1; }
/usr/bin/python3 tests/test_helper.py & py=$!
if command -v node >/dev/null; then
  tests=(tests/unit.test.mjs); [ -n "$quick" ] || tests+=(tests/e2e.test.mjs)
  node --test --test-reporter=dot "${tests[@]}"
else
  echo "Node isn't installed, so only the helper is tested."
fi
wait $py

chmod 755 helper/pinpoint_helper.py
mkdir -p "$hosts"
/usr/bin/python3 -I - "$file" "$here/helper/pinpoint_helper.py" "$name" "$id" <<'PY'
import json, os, sys
file, helper, name, id = sys.argv[1:]
with open(file + ".new", "w") as f:
    json.dump({"name": name, "description": "Saves Pinpoint's pictures and finds project folders", "path": helper, "type": "stdio", "allowed_origins": ["chrome-extension://%s/" % id]}, f, indent=2)
os.replace(file + ".new", file)
PY

cat <<END

The helper is connected. If Pinpoint isn't in Chrome yet:

  1. Open chrome://extensions and switch on Developer mode (top right).
  2. Click Load unpacked and choose this folder:
     $here/extension
  3. For pages opened from a file, click Details on Pinpoint and switch on
     Allow access to file URLs.

Then press Control + Shift + N on any page. Run this again if you move the folder.
END
