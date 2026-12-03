#!/usr/bin/env bash
# Usage: scripts/export-screenshots.sh <path.xcresult> <output dir>
# Exports all attachments from an .xcresult into <out>/raw and copies each one to <out>/<name>.<ext>,
# where <name> is the attachment name without the "_<n>_<UUID>" suffix added by xcresulttool.
# A retried test: the attachment of its last (= passing) attempt gets <name>.<ext>, earlier attempts go to
# <out>/retries/; a name attached twice in one attempt is written only as <name>-dup<k>.<ext> (fix-review M5).
# Never fails the job: problems are reported and the raw files (if any) are kept; the collect job's manifest
# check (scripts/check-screenshots.py) turns missing, duplicate or unexpected files into a failure.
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

# Group every exported attachment by its canonical base name (fix-review M5). A test retried by
# -retry-tests-on-failure attaches its screenshots once per attempt (repetitionNumber 1, 2, ...); retries stop at
# the first passing attempt, so the highest repetition is the passing one (or the last one if every attempt
# failed). That attachment gets the canonical <name>.png; older attempts go to retries/<name>.rep<k>.png.
# Two attachments with the same name in the same attempt are a test bug: no canonical file is written, both are
# kept as <name>-dup<k>.png, so the collect job's manifest check fails and lists them.
groups = {}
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
    try:
        repetition = int(att.get("repetitionNumber") or 1)
    except (TypeError, ValueError):
        repetition = 1
    groups.setdefault((base, ext), []).append((repetition, float(att.get("timestamp") or 0), exported, src))

count = 0
duplicates = 0
for (base, ext), items in sorted(groups.items()):
    top = max(item[0] for item in items)
    winners = sorted([item for item in items if item[0] == top], key=lambda item: (item[1], item[2]))
    older = sorted([item for item in items if item[0] != top], key=lambda item: (item[0], item[1], item[2]))
    if len(winners) == 1:
        repetition, _, exported, src = winners[0]
        shutil.copyfile(src, os.path.join(out, base + ext))
        count += 1
        note = " (attempt %d of %d)" % (repetition, top) if older else ""
        print("export-screenshots: %s -> %s%s" % (exported, base + ext, note))
    else:
        duplicates += 1
        print("export-screenshots: DUPLICATE: %d attachments named %s in attempt %d; no canonical file written"
              % (len(winners), base, top))
        for k, (repetition, _, exported, src) in enumerate(winners, 1):
            dest = "%s-dup%d%s" % (base, k, ext)
            shutil.copyfile(src, os.path.join(out, dest))
            print("export-screenshots: %s -> %s" % (exported, dest))
    if older:
        retries = os.path.join(out, "retries")
        os.makedirs(retries, exist_ok=True)
        for k, (repetition, _, exported, src) in enumerate(older, 1):
            dest = "%s.rep%d-%d%s" % (base, repetition, k, ext)
            shutil.copyfile(src, os.path.join(retries, dest))
            print("export-screenshots: %s -> retries/%s (superseded attempt %d)" % (exported, dest, repetition))
print("export-screenshots: %d attachment(s) named, %d duplicate name(s)" % (count, duplicates))
PY

ls -la "$OUT" || true
exit 0
