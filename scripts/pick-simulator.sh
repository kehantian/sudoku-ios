#!/usr/bin/env bash
# Usage: scripts/pick-simulator.sh "<device name>" "<fallback 1>|<fallback 2>"
# Prints the UDID of an available simulator on stdout (newest iOS runtime first).
# Order: exact name -> fallbacks -> create the device on the newest iOS runtime -> any device of the same family.
set -euo pipefail
NAME="$1"
FALLBACKS="${2:-}"

UDID=$(xcrun simctl list devices available -j | python3 -c '
import json, re, sys
names = [sys.argv[1]] + [n for n in sys.argv[2].split("|") if n]
devs = json.load(sys.stdin)["devices"]
def ver(rt):
    m = re.search(r"iOS-(\d+)-(\d+)(?:-(\d+))?$", rt)
    return tuple(int(x or 0) for x in m.groups()) if m else None
rts = sorted([r for r in devs if ver(r)], key=ver, reverse=True)
for name in names:
    for rt in rts:
        for d in devs[rt]:
            if d.get("name") == name and d.get("isAvailable", True):
                print(d["udid"])
                sys.exit(0)
' "$NAME" "$FALLBACKS" || true)

if [ -z "$UDID" ]; then
  RT=$(xcrun simctl list runtimes available -j | python3 -c '
import json, sys
r = [x for x in json.load(sys.stdin)["runtimes"] if x.get("platform", "iOS") == "iOS" and x.get("isAvailable", True)]
r.sort(key=lambda x: tuple(int(p) for p in x["version"].split(".")), reverse=True)
print(r[0]["identifier"] if r else "")' || true)
  if [ -n "$RT" ]; then
    echo "Creating simulator '$NAME' on $RT" >&2
    UDID=$(xcrun simctl create "CI $NAME" "$NAME" "$RT" 2>/dev/null || true)
  fi
fi

if [ -z "$UDID" ]; then
  FAMILY=iPhone
  case "$NAME" in iPad*) FAMILY=iPad ;; esac
  echo "Falling back to any available $FAMILY simulator" >&2
  UDID=$(xcrun simctl list devices available | grep "$FAMILY" | grep -oE "[0-9A-F-]{36}" | head -1 || true)
fi

if [ -z "$UDID" ]; then
  echo "no simulator for $NAME" >&2
  xcrun simctl list devices available >&2 || true
  exit 1
fi
echo "Picked simulator $UDID for '$NAME'" >&2
echo "$UDID"
