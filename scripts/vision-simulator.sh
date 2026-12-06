#!/usr/bin/env bash
# Usage: scripts/vision-simulator.sh
# Prints the UDID of an Apple Vision Pro simulator on stdout (newest visionOS runtime first); everything else goes to
# stderr. Order: an existing available Apple Vision Pro device -> create one on the newest visionOS runtime.
# If no visionOS runtime is installed, the platform is downloaded once (`xcodebuild -downloadPlatform visionOS`).
# No identifier is hard-coded: runtimes are matched on xrOS / visionOS, devices and device types on "Apple Vision".
set -euo pipefail

# Identifier of the newest available visionOS runtime, or nothing.
newest_runtime() {
  xcrun simctl list runtimes available -j | python3 -c '
import json, re, sys
found = []
for r in json.load(sys.stdin).get("runtimes", []):
    text = " ".join(str(r.get(k, "")) for k in ("identifier", "platform", "name"))
    if not re.search(r"xrOS|visionOS", text, re.I):
        continue
    if not r.get("isAvailable", True):
        continue
    version = tuple(int(p) for p in re.findall(r"\d+", str(r.get("version", "0"))))
    found.append((version, r.get("identifier", "")))
found.sort(reverse=True)
print(found[0][1] if found else "")'
}

# UDID of an available Apple Vision device on the given runtime, or nothing.
existing_device() {
  xcrun simctl list devices available -j | python3 -c '
import json, sys
devices = json.load(sys.stdin).get("devices", {}).get(sys.argv[1], [])
for d in devices:
    if "Apple Vision" in d.get("name", "") and d.get("isAvailable", True):
        print(d["udid"])
        break' "$1"
}

# Identifier of an Apple Vision device type (the plain "Apple Vision Pro" first), or nothing.
device_type() {
  xcrun simctl list devicetypes -j | python3 -c '
import json, sys
types = [t for t in json.load(sys.stdin).get("devicetypes", []) if "Apple Vision" in t.get("name", "")]
types.sort(key=lambda t: (t.get("name") != "Apple Vision Pro", t.get("name", "")))
print(types[0]["identifier"] if types else "")'
}

RUNTIME=$(newest_runtime || true)
if [ -z "$RUNTIME" ]; then
  echo "No visionOS simulator runtime installed; downloading the visionOS platform" >&2
  xcodebuild -downloadPlatform visionOS >&2
  RUNTIME=$(newest_runtime || true)
fi
if [ -z "$RUNTIME" ]; then
  echo "no visionOS simulator runtime" >&2
  xcrun simctl list runtimes >&2 || true
  exit 1
fi
echo "visionOS runtime: $RUNTIME" >&2

UDID=$(existing_device "$RUNTIME" || true)
if [ -z "$UDID" ]; then
  TYPE=$(device_type || true)
  if [ -z "$TYPE" ]; then
    echo "no Apple Vision device type" >&2
    xcrun simctl list devicetypes >&2 || true
    exit 1
  fi
  echo "Creating simulator 'CI Apple Vision Pro' ($TYPE) on $RUNTIME" >&2
  UDID=$(xcrun simctl create "CI Apple Vision Pro" "$TYPE" "$RUNTIME")
fi

if [ -z "$UDID" ]; then
  echo "no Apple Vision Pro simulator" >&2
  xcrun simctl list devices available >&2 || true
  exit 1
fi
echo "Picked simulator $UDID" >&2
echo "$UDID"
