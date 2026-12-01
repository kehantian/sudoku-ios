#!/usr/bin/env python3
"""Reads `assetutil --info` JSON. Usage: carinfo.py <assetutil.json> <icon name>.
Prints every distinct (Name, AssetType) and the full entries whose Name is <icon name> (or whose RenditionName
(or Name) starts with it followed by a non-letter). Exit 0 if at least one such entry exists, 1 if none, 2 if unreadable."""
import json, re, sys

path, name = sys.argv[1], sys.argv[2]
try:
    raw = open(path, encoding="utf-8", errors="replace").read()
    data = json.loads(raw[raw.index("["):])
except Exception as e:  # noqa: BLE001
    print(f"unreadable assetutil output: {e}")
    sys.exit(2)

pat = re.compile(r"^" + re.escape(name) + r"([^A-Za-z]|$)")
kinds = sorted({(str(d.get("Name", "")), str(d.get("AssetType", ""))) for d in data if isinstance(d, dict)})
print("distinct (Name, AssetType):")
for n, t in kinds:
    print(f"  {n!r} {t!r}")
hits = [d for d in data if isinstance(d, dict)
        and (pat.match(str(d.get("Name", ""))) or pat.match(str(d.get("RenditionName", ""))))]
print(f"entries for {name!r}: {len(hits)}")
print("MATCHED_TYPES: " + "|".join(sorted({str(d.get("AssetType", "?")) for d in hits})))
for d in hits[:40]:
    print("  " + json.dumps(d, sort_keys=True))
sys.exit(0 if hits else 1)
