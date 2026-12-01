#!/usr/bin/env python3
"""Prints RGBA at points of a PNG. Usage: pngpix.py <png> x,y [x,y ...]; coordinates are in a 1024 x 1024 space
and scaled to the image size. Stdlib only (zlib); non-interlaced PNG, any bit depth 8/16, colour types 0/2/3/4/6."""
import struct, sys, zlib

def read_png(path):
    b = open(path, "rb").read()
    assert b[:8] == b"\x89PNG\r\n\x1a\n", "not a PNG"
    i, idat, plte = 8, b"", None
    while i < len(b):
        n, t = struct.unpack(">I4s", b[i:i + 8])
        c = b[i + 8:i + 8 + n]
        if t == b"IHDR":
            w, h, depth, ctype, _, _, inter = struct.unpack(">IIBBBBB", c)
        elif t == b"PLTE":
            plte = c
        elif t == b"IDAT":
            idat += c
        i += 12 + n
    assert inter == 0, "interlaced PNG not supported"
    ch = {0: 1, 2: 3, 3: 1, 4: 2, 6: 4}[ctype]
    bpp = max(1, ch * depth // 8)
    stride = (w * ch * depth + 7) // 8
    raw = zlib.decompress(idat)
    return w, h, depth, ctype, ch, bpp, stride, raw, plte

def rows_until(raw, stride, bpp, last):
    prev = bytearray(stride)
    out = []
    p = 0
    for _ in range(last + 1):
        f = raw[p]
        line = bytearray(raw[p + 1:p + 1 + stride])
        p += 1 + stride
        for x in range(stride):
            a = line[x - bpp] if x >= bpp else 0
            up = prev[x]
            c = prev[x - bpp] if x >= bpp else 0
            if f == 1:
                line[x] = (line[x] + a) & 255
            elif f == 2:
                line[x] = (line[x] + up) & 255
            elif f == 3:
                line[x] = (line[x] + ((a + up) >> 1)) & 255
            elif f == 4:
                pa, pb, pc = abs(up - c), abs(a - c), abs(a + up - 2 * c)
                pr = a if (pa <= pb and pa <= pc) else (up if pb <= pc else c)
                line[x] = (line[x] + pr) & 255
        out.append(line)
        prev = line
    return out

def main():
    path, pts = sys.argv[1], [tuple(int(v) for v in s.split(",")) for s in sys.argv[2:]]
    w, h, depth, ctype, ch, bpp, stride, raw, plte = read_png(path)
    scaled = [(min(w - 1, x * w // 1024), min(h - 1, y * h // 1024)) for x, y in pts]
    rows = rows_until(raw, stride, bpp, max(y for _, y in scaled))
    print(f"{path}: {w}x{h} depth {depth} colour type {ctype}")
    for (x0, y0), (x, y) in zip(pts, scaled):
        line = rows[y]
        if depth == 16:
            v = [line[(x * ch + k) * 2] for k in range(ch)]
        elif depth == 8:
            v = [line[x * ch + k] for k in range(ch)]
        else:
            print(f"  {x0},{y0}: bit depth {depth} not supported")
            continue
        if ctype == 3:
            v = list(plte[v[0] * 3:v[0] * 3 + 3]) + [255]
        elif ctype == 0:
            v = [v[0]] * 3 + [255]
        elif ctype == 4:
            v = [v[0]] * 3 + [v[1]]
        elif ctype == 2:
            v = v + [255]
        print(f"  {x0},{y0}: rgba {v[0]} {v[1]} {v[2]} {v[3]}  #{v[0]:02X}{v[1]:02X}{v[2]:02X}")

main()
