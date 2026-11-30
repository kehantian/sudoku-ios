#!/usr/bin/env python3
"""Writes App/Assets.xcassets/AppIcon.appiconset/icon-1024.png (opaque RGB, 1024x1024).

Standard library only. Design: accent-blue diagonal gradient, a white rounded board with a 3x3 box grid,
thin cell lines and a few highlighted cells.

Usage: python3 scripts/make_icon.py [output.png]
"""
import os
import struct
import sys
import zlib

SIZE = 1024
TOP = (0x2F, 0x6F, 0xED)      # accent (light)
BOTTOM = (0x6E, 0xA0, 0xFF)   # accent (dark)
BOARD = (0xFF, 0xFF, 0xFF)
LINE_BOX = (0x1F, 0x3A, 0x7A)
LINE_CELL = (0xC9, 0xD6, 0xF2)
HILITE = (0xD6, 0xE3, 0xFF)
SELECT = (0x9F, 0xBE, 0xFF)


def lerp(a, b, t):
    return tuple(int(round(a[i] + (b[i] - a[i]) * t)) for i in range(3))


def inside_rounded(x, y, x0, y0, x1, y1, r):
    if x < x0 or x >= x1 or y < y0 or y >= y1:
        return False
    cx = min(max(x, x0 + r), x1 - 1 - r)
    cy = min(max(y, y0 + r), y1 - 1 - r)
    dx = x - cx
    dy = y - cy
    return dx * dx + dy * dy <= r * r


def render():
    margin = 176
    b0 = margin
    b1 = SIZE - margin
    side = b1 - b0
    cell = side / 9.0
    radius = 48
    box_w = 10
    cell_w = 3
    selected = (4, 4)
    same_row_col = set()
    for k in range(9):
        same_row_col.add((selected[0], k))
        same_row_col.add((k, selected[1]))
    for r in range(3, 6):
        for c in range(3, 6):
            same_row_col.add((r, c))

    rows = []
    for y in range(SIZE):
        row = bytearray()
        for x in range(SIZE):
            t = (x + y) / (2.0 * (SIZE - 1))
            color = lerp(TOP, BOTTOM, t)
            if inside_rounded(x, y, b0, b0, b1, b1, radius):
                lx = x - b0
                ly = y - b0
                ci = min(8, int(lx / cell))
                ri = min(8, int(ly / cell))
                color = BOARD
                if (ri, ci) == selected:
                    color = SELECT
                elif (ri, ci) in same_row_col:
                    color = HILITE
                # box lines win over cell lines
                on_box = any(abs(lx - k * cell) <= box_w / 2.0 or abs(ly - k * cell) <= box_w / 2.0
                             for k in (3, 6))
                on_cell = any(abs(lx - k * cell) <= cell_w / 2.0 or abs(ly - k * cell) <= cell_w / 2.0
                              for k in (1, 2, 4, 5, 7, 8))
                if on_box:
                    color = LINE_BOX
                elif on_cell:
                    color = LINE_CELL
                # outer border
                if lx < box_w or ly < box_w or lx >= side - box_w or ly >= side - box_w:
                    if not inside_rounded(x, y, b0 + box_w, b0 + box_w, b1 - box_w, b1 - box_w, radius - box_w):
                        color = LINE_BOX
            row.extend(color)
        rows.append(bytes(row))
    return rows


def png_bytes(rows):
    raw = b"".join(b"\x00" + r for r in rows)

    def chunk(kind, data):
        body = kind + data
        return struct.pack(">I", len(data)) + body + struct.pack(">I", zlib.crc32(body) & 0xFFFFFFFF)

    ihdr = struct.pack(">IIBBBBB", SIZE, SIZE, 8, 2, 0, 0, 0)  # 8-bit RGB, no alpha
    return (b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", ihdr)
            + chunk(b"IDAT", zlib.compress(raw, 9)) + chunk(b"IEND", b""))


def main():
    here = os.path.dirname(os.path.abspath(__file__))
    default = os.path.join(here, "..", "App", "Assets.xcassets", "AppIcon.appiconset", "icon-1024.png")
    out = sys.argv[1] if len(sys.argv) > 1 else default
    os.makedirs(os.path.dirname(os.path.abspath(out)), exist_ok=True)
    with open(out, "wb") as f:
        f.write(png_bytes(render()))
    print("wrote", os.path.normpath(out))


if __name__ == "__main__":
    main()
