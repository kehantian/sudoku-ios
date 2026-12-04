#!/usr/bin/env python3
"""Checks the collected screenshots against scripts/expected-screenshots.txt (fix-review M5).

Usage: scripts/check-screenshots.py <manifest> <shots dir> <device slug>...

For every device slug, <shots dir>/<slug>/ must hold exactly the expected top-level PNGs of its class (a slug
starting with "iPad" is class ipad, any other slug is class iphone; manifest lines are "<name> <all|iphone|ipad>", or
"<name> <device slug>" for a shot of that one device only, e.g. "light-en-01-home iPhone-17e", APP-7).
Subfolders (raw/, direct/, retries/) are ignored. XCTest's automatic debug attachments (for example
Synthesized_Event_2026-12-03_at_06.55.20_PM.png or UI_Snapshot_..., written when a test fails once and passes on
retry) are not screenshots: they are counted and listed as ignored, never as unexpected, and they can never satisfy
an expected name. Prints, per device, the missing and the unexpected files and exits 1 if any device differs (or the
manifest is malformed), else 0.
"""
import os
import re
import sys

CLASSES = ("all", "iphone", "ipad")
# A device slug as the CI matrix writes it (iPhone-17e, iPad-Pro-13-inch-M5): a fourth, per-device class.
SLUG = re.compile(r"^(iPhone|iPad)[A-Za-z0-9-]*$")

# XCTest auto attachments: a known XCTest prefix, or XCTest's export timestamp suffix
# "_<yyyy>-<mm>-<dd>_at_<hh>.<mm>.<ss>_<AM|PM>" (optionally followed by "_<n>"). snap() names never look like this.
XCTEST_PREFIXES = ("Synthesized_Event_", "UI_Snapshot_", "Debug_Description_", "Element_Debug_Description_",
                   "App_UI_Hierarchy_", "Screen_Recording_", "kXCTAttachment")
XCTEST_STAMP = re.compile(r"_\d{4}-\d{2}-\d{2}_at_\d{1,2}\.\d{2}\.\d{2}(_[AP]M)?(_\d+)?$")


def is_xctest_attachment(name):
    return name.startswith(XCTEST_PREFIXES) or XCTEST_STAMP.search(name) is not None


def read_manifest(path):
    """{name: class}; raises ValueError on a malformed or duplicate line."""
    expected = {}
    with open(path, encoding="utf-8") as f:
        for number, raw in enumerate(f, 1):
            line = raw.strip()
            if not line or line.startswith("#"):
                continue
            parts = line.split()
            if len(parts) != 2 or not (parts[1] in CLASSES or SLUG.match(parts[1])):
                raise ValueError("%s:%d: expected '<name> <all|iphone|ipad|<device slug>>', got %r"
                                 % (path, number, line))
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
    return {name for name, c in expected.items() if c == "all" or c == cls or c == slug}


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
        ignored = sorted(name for name in have if name not in want and is_xctest_attachment(name))
        have = have - set(ignored)
        missing = sorted(want - have)
        unexpected = sorted(have - want)
        for name in ignored:
            print("  ignored (XCTest debug attachment): %s.png" % name)
        if not missing and not unexpected:
            print("check-screenshots: %s: ok, %d PNGs (%s)%s" % (slug, len(have), device_class(slug),
                  ", %d XCTest debug attachments ignored" % len(ignored) if ignored else ""))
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
