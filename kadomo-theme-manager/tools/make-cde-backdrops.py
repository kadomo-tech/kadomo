#!/usr/bin/env python3
"""Draws the Solaris themes' CDE-style backdrops.

CDE desktops showed a palette color with a small pattern tiled over it, not a
photo. This draws two, raised bricks lit from the top left like CDE's 3D
controls and a flat CDE mauve, into themes/synthwave/backgrounds/ after its own
two. The Solaris themes get only the flat one, mauve into
themes/solaris-dark/backgrounds/ and light lavender into
themes/solaris-light/backgrounds/. They are full 4K, since a crisp pattern
blurs when macOS scales a small image up. Run it again after changing the
colors below:

    python3 tools/make-cde-backdrops.py

Standard library only.
"""
import os
import struct
import zlib

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
W, H = 3840, 2160
# Each set: the brick's face, lit edge, shadowed edge, and mortar, the flat
# color, and where it goes (theme, the number the bricks' file name starts with,
# or None for no bricks, and the number the flat one's starts with).
SETS = [
    # The dark theme's plum shades, with its background as the mortar.
    ("#3a2c4d", "#4e3d66", "#2a1f38", "#1b1226", "#4a3a5e", [("solaris-dark", None, 4), ("synthwave", 2, 3)]),
    # Light lavender.
    ("#e3d9f0", "#f3edfa", "#cbbde0", "#bfafd8", "#dcd0ec", [("solaris-light", None, 1)]),
]


def rgb(h):
    h = h.lstrip("#")
    return bytes(int(h[i:i + 2], 16) for i in (0, 2, 4))


def png(path, rows):
    raw = b"".join(b"\x00" + r for r in rows)

    def chunk(k, d):
        return struct.pack(">I", len(d)) + k + d + struct.pack(">I", zlib.crc32(k + d) & 0xffffffff)

    with open(path, "wb") as f:
        f.write(b"\x89PNG\r\n\x1a\n")
        f.write(chunk(b"IHDR", struct.pack(">IIBBBBB", W, H, 8, 2, 0, 0, 0)))
        f.write(chunk(b"IDAT", zlib.compress(raw, 9)))
        f.write(chunk(b"IEND", b""))


BW, BH, BEV, GAP = 96, 48, 4, 4


def brick_row(y, face, light, shadow, mortar):
    course, yy = divmod(y, BH)
    off = (BW // 2) * (course % 2)
    row = bytearray()
    for x in range(W):
        xx = (x + off) % BW
        if xx >= BW - GAP or yy >= BH - GAP:
            c = mortar
        elif xx < BEV or yy < BEV:
            c = shadow if (BW - GAP - xx) + (BH - GAP - yy) < 0 else light
        elif xx >= BW - GAP - BEV or yy >= BH - GAP - BEV:
            c = shadow
        else:
            c = face
        row += c
    return bytes(row)


for face, light, shadow, mortar, flat, out in SETS:
    colors = [rgb(c) for c in (face, light, shadow, mortar)]
    cache = {}
    rows = []
    for y in range(H):
        key = (y // BH % 2, y % BH)
        if key not in cache:
            cache[key] = brick_row(y, *colors)
        rows.append(cache[key])
    flat_row = rgb(flat) * W
    for theme, bricks, n in out:
        # Solaris Light's flat one is lavender, not mauve.
        plain = "lavender" if theme == "solaris-light" else "mauve"
        images = [(f"{n}-cde-{plain}.png", [flat_row] * H)]
        if bricks is not None:
            images.insert(0, (f"{bricks}-cde-bricks.png", rows))
        for name, image in images:
            png(os.path.join(ROOT, "themes", theme, "backgrounds", name), image)
            print(f"themes/{theme}/backgrounds/{name}")
