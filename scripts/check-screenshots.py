#!/usr/bin/env python3
"""Checks the collected screenshots against scripts/expected-screenshots.txt (fix-review M5).

Usage: scripts/check-screenshots.py <manifest> <shots dir> <device slug>...

For every device slug, <shots dir>/<slug>/ must hold exactly the expected top-level PNGs of its class (a slug
starting with "iPad" is class ipad, any other slug is class iphone; manifest lines are "<name> <all|iphone|ipad>").
Subfolders (raw/, direct/, retries/) are ignored. Prints, per device, the missing and the unexpected files and
exits 1 if any device differs (or the manifest is malformed), else 0.
"""
import os
import sys

CLASSES = ("all", "iphone", "ipad")


def read_manifest(path):
    """{name: class}; raises ValueError on a malformed or duplicate line."""
    expected = {}
    with open(path, encoding="utf-8") as f:
        for number, raw in enumerate(f, 1):
            line = raw.strip()
            if not line or line.startswith("#"):
                continue
            parts = line.split()
            if len(parts) != 2 or parts[1] not in CLASSES:
                raise ValueError("%s:%d: expected '<name> <all|iphone|ipad>', got %r" % (path, number, line))
            name, cls = parts
            if name.endswith(".png"):
                raise ValueError("%s:%d: name without .png expected: %r" % (path, number, name))
            if name in expected:
                raise ValueError("%s:%d: duplicate name %r" % (path, number, name))
            expected[name] = cls
    if not expected:
        raise ValueError("%s: no entries" % path)
    return expected


def device_class(slug):
    return "ipad" if slug.startswith("iPad") else "iphone"


def expected_for(expected, slug):
    cls = device_class(slug)
    return {name for name, c in expected.items() if c == "all" or c == cls}


def actual_pngs(folder):
    if not os.path.isdir(folder):
        return None
    names = set()
    for entry in os.listdir(folder):
        full = os.path.join(folder, entry)
        if os.path.isfile(full) and entry.lower().endswith(".png"):
            names.add(entry[: -len(".png")])
    return names


def main(argv):
    if len(argv) < 4:
        print(__doc__.strip())
        return 2
    manifest, shots, slugs = argv[1], argv[2], argv[3:]
    try:
        expected = read_manifest(manifest)
    except (OSError, ValueError) as error:
        print("check-screenshots: bad manifest: %s" % error)
        return 1
    failed = False
    for slug in slugs:
        want = expected_for(expected, slug)
        have = actual_pngs(os.path.join(shots, slug))
        if have is None:
            print("check-screenshots: %s: FAILED, no folder %s (expected %d PNGs)"
                  % (slug, os.path.join(shots, slug), len(want)))
            failed = True
            continue
        missing = sorted(want - have)
        unexpected = sorted(have - want)
        if not missing and not unexpected:
            print("check-screenshots: %s: ok, %d PNGs (%s)" % (slug, len(have), device_class(slug)))
            continue
        failed = True
        print("check-screenshots: %s: FAILED, %d of %d expected PNGs present (%s)"
              % (slug, len(want) - len(missing), len(want), device_class(slug)))
        for name in missing:
            print("  missing:    %s.png" % name)
        for name in unexpected:
            print("  unexpected: %s.png" % name)
    if failed:
        print("check-screenshots: the screenshot set does not match %s" % manifest)
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
