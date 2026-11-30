#!/usr/bin/env bash
# Usage: scripts/export-screenshots.sh <path.xcresult> <output dir>
# Exports all attachments from an .xcresult into <out>/raw and copies each one to <out>/<name>.<ext>,
# where <name> is the attachment name without the "_<n>_<UUID>" suffix added by xcresulttool.
# Never fails the job: problems are reported and the raw files (if any) are kept.
set -uo pipefail
XCRESULT="${1:-build/ui.xcresult}"
OUT="${2:-shots}"
mkdir -p "$OUT/raw"

if [ ! -d "$XCRESULT" ]; then
  echo "export-screenshots: $XCRESULT not found; nothing to export"
  exit 0
fi

if ! xcrun xcresulttool export attachments --path "$XCRESULT" --output-path "$OUT/raw"; then
  echo "export-screenshots: xcresulttool export attachments failed"
  exit 0
fi

python3 - "$OUT/raw" "$OUT" <<'PY' || echo "export-screenshots: renaming failed; raw files kept"
import json, os, re, shutil, sys

raw, out = sys.argv[1], sys.argv[2]
manifest_path = os.path.join(raw, "manifest.json")
if not os.path.isfile(manifest_path):
    print("export-screenshots: no manifest.json; raw files kept")
    sys.exit(0)

with open(manifest_path) as f:
    manifest = json.load(f)

def entries(node):
    """Yields every attachment dict found anywhere in the manifest."""
    if isinstance(node, dict):
        if "exportedFileName" in node:
            yield node
        for value in node.values():
            if isinstance(value, (list, dict)):
                yield from entries(value)
    elif isinstance(node, list):
        for item in node:
            yield from entries(item)

suffix = re.compile(r"_\d+_[0-9A-Fa-f]{8}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{12}$")
count = 0
for att in entries(manifest):
    exported = att.get("exportedFileName")
    if not exported:
        continue
    src = os.path.join(raw, exported)
    if not os.path.isfile(src):
        continue
    ext = os.path.splitext(exported)[1] or ".png"
    human = att.get("suggestedHumanReadableName") or exported
    base = os.path.splitext(human)[0] if human.lower().endswith(ext.lower()) else human
    base = suffix.sub("", base)
    base = re.sub(r"[^A-Za-z0-9._-]+", "_", base).strip("_") or "attachment"
    dest = os.path.join(out, base + ext)
    n = 2
    while os.path.exists(dest):
        dest = os.path.join(out, "%s-%d%s" % (base, n, ext))
        n += 1
    shutil.copyfile(src, dest)
    count += 1
    print("export-screenshots: %s -> %s" % (exported, os.path.basename(dest)))
print("export-screenshots: %d attachment(s) named" % count)
PY

ls -la "$OUT" || true
exit 0
