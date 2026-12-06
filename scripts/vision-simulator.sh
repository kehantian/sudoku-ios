#!/usr/bin/env bash
# Usage: scripts/vision-simulator.sh
# Prints the UDID of an Apple Vision Pro simulator on stdout (newest visionOS runtime first); everything else goes to
# stderr. Order: an existing available Apple Vision Pro device -> create one on the newest visionOS runtime.
# If no visionOS runtime is installed, the platform is downloaded once (`xcodebuild -downloadPlatform visionOS`).
# No identifier is hard-coded: runtimes are matched on xrOS / visionOS, devices and device types on "Apple Vision".
# A device is created with a device type the chosen runtime supports: the Apple Vision entries of the runtime's
# supportedDeviceTypes (`simctl list runtimes -j`), in the runtime's order. Only if the runtime lists none, the
# Apple Vision entries of `simctl list devicetypes -j` whose version range holds the runtime. Each candidate is tried
# with `simctl create` until one succeeds.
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

# Apple Vision device types to create a simulator of on the given runtime, one "identifier<TAB>name" per line, best
# first; nothing if there is none.
device_types() {
  local RUNTIMES_JSON TYPES_JSON RC=0
  RUNTIMES_JSON=$(mktemp)
  TYPES_JSON=$(mktemp)
  xcrun simctl list runtimes -j > "$RUNTIMES_JSON" 2>/dev/null || true
  xcrun simctl list devicetypes -j > "$TYPES_JSON" 2>/dev/null || true
  python3 -c '
import json, sys

def load(path):
    try:
        with open(path) as f:
            return json.load(f)
    except Exception:
        return {}

def vision(t):
    text = "%s %s" % (t.get("name", ""), t.get("identifier", ""))
    return bool(t.get("identifier")) and ("Apple Vision" in text or "Apple-Vision" in text)

runtime_id = sys.argv[3]
runtime = next((r for r in load(sys.argv[1]).get("runtimes", []) if r.get("identifier") == runtime_id), {})
all_types = [t for t in load(sys.argv[2]).get("devicetypes", []) if isinstance(t, dict)]

# 1. What the runtime itself says it supports, in its order.
picked = [t for t in (runtime.get("supportedDeviceTypes") or []) if isinstance(t, dict) and vision(t)]
source = "supportedDeviceTypes of the runtime"

# 2. Otherwise every Apple Vision device type whose runtime version range holds this runtime.
if not picked:
    source = "simctl list devicetypes (the runtime lists no Apple Vision device type)"
    def number(v):
        try:
            return int(v)
        except (TypeError, ValueError):
            return None
    parts = [int(p) for p in str(runtime.get("version", "")).split(".") if p.isdigit()][:3]
    parts += [0] * (3 - len(parts))
    encoded = (parts[0] << 16) | (parts[1] << 8) | parts[2] if any(parts) else None
    def in_range(t):
        low, high = number(t.get("minRuntimeVersion")), number(t.get("maxRuntimeVersion"))
        if encoded is None:
            return True
        return (low is None or low <= encoded) and (high is None or encoded <= high)
    candidates = [t for t in all_types if vision(t)]
    picked = [t for t in candidates if in_range(t)] or candidates
    # The newest device type first (the highest minimum runtime), then by name.
    picked.sort(key=lambda t: (-(number(t.get("minRuntimeVersion")) or 0), t.get("name", "")))

sys.stderr.write("Device type candidates from %s: %s\n"
                 % (source, ", ".join(t.get("name") or t["identifier"] for t in picked) or "none"))
seen = set()
for t in picked:
    if t["identifier"] not in seen:
        seen.add(t["identifier"])
        print("%s\t%s" % (t["identifier"], t.get("name", "")))' "$RUNTIMES_JSON" "$TYPES_JSON" "$1" || RC=$?
  rm -f "$RUNTIMES_JSON" "$TYPES_JSON"
  return $RC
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
  TYPES=$(device_types "$RUNTIME" || true)
  if [ -z "$TYPES" ]; then
    echo "no Apple Vision device type for $RUNTIME" >&2
    xcrun simctl list devicetypes >&2 || true
    exit 1
  fi
  TAB=$(printf '\t')
  while IFS="$TAB" read -r TYPE TYPE_NAME; do
    [ -n "$TYPE" ] || continue
    echo "Creating simulator 'CI Apple Vision Pro' (${TYPE_NAME:-$TYPE}, $TYPE) on $RUNTIME" >&2
    CREATE_ERR=$(mktemp)
    if CREATED=$(xcrun simctl create "CI Apple Vision Pro" "$TYPE" "$RUNTIME" </dev/null 2>"$CREATE_ERR"); then
      cat "$CREATE_ERR" >&2
      rm -f "$CREATE_ERR"
      # The UDID is the last line simctl prints.
      UDID=$(printf '%s\n' "$CREATED" | awk 'NF { line = $0 } END { print line }')
      if [ -n "$UDID" ]; then
        break
      fi
    else
      echo "simctl create failed for $TYPE:" >&2
      cat "$CREATE_ERR" >&2
      rm -f "$CREATE_ERR"
    fi
  done <<EOF
$TYPES
EOF
fi

if [ -z "$UDID" ]; then
  echo "no Apple Vision Pro simulator" >&2
  xcrun simctl list devices available >&2 || true
  exit 1
fi
echo "Picked simulator $UDID" >&2
echo "$UDID"
