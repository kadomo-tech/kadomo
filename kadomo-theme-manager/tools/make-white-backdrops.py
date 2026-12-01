#!/usr/bin/env python3
"""Draws the White theme's wallpapers into themes/white/backgrounds/.

No pictures, only the theme's whites. First five plain fields: pure white,
then the theme's own off-whites from lightest to grayest.

- 0-white: #ffffff, the white of OmniWM's bar under a light theme.
- 1-paper: #fafaf8, the theme's lighter_background.
- 2-off-white: #f2f2ef, its background, the Braun panel color.
- 3-bone: #e9e9e5, its dark_background.
- 4-stone: #dddcd7, its darker_background.

Then five gradients between those same colors:

- 5-fade: white at the top down to stone at the bottom.
- 6-rise: the other way and gentler, bone at the top down to white at the bottom.
- 7-slant: paper in the top left corner across to stone in the bottom right.
- 8-halo: white in the middle, falling off to bone at the corners.
- 9-horizon: paper above and bone below, meeting in a soft band.

The gradients are dithered, since the colors are only a few levels apart and
would band on a big display otherwise.

Run it again after changing the colors below:

    python3 tools/make-white-backdrops.py

Standard library only.
"""
import math
import os
import random
import struct
import zlib

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
OUT = os.path.join(ROOT, "themes", "white", "backgrounds")
W, H = 1920, 1080

FIELDS = [
    ("0-white.png", "#ffffff"),
    ("1-paper.png", "#fafaf8"),
    ("2-off-white.png", "#f2f2ef"),
    ("3-bone.png", "#e9e9e5"),
    ("4-stone.png", "#dddcd7"),
]


def rgb(h):
    h = h.lstrip("#")
    return tuple(int(h[i:i + 2], 16) for i in (0, 2, 4))


def smooth(t):
    t = 0.0 if t < 0 else 1.0 if t > 1 else t
    return t * t * (3 - 2 * t)


# Each gradient: two colors and how far from the first to the second a point
# is, for x and y both running 0 to 1.
GRADIENTS = [
    ("5-fade.png", "#ffffff", "#dddcd7", lambda x, y: y),
    ("6-rise.png", "#e9e9e5", "#ffffff", lambda x, y: y),
    ("7-slant.png", "#fafaf8", "#dddcd7", lambda x, y: (x + y) / 2),
    ("8-halo.png", "#ffffff", "#e9e9e5", lambda x, y: smooth(math.hypot(x - 0.5, y - 0.5) / math.hypot(0.5, 0.5))),
    ("9-horizon.png", "#fafaf8", "#e9e9e5", lambda x, y: smooth((y - 0.45) / 0.3)),
]


def gradient(name, w, h, a, b, at, seed):
    rnd = random.Random(seed).random
    raw = bytearray()
    for y in range(h):
        raw.append(0)
        fy = y / (h - 1)
        for x in range(w):
            t = at(x / (w - 1), fy)
            # One dither value for all three channels keeps the grain gray.
            d = rnd()
            raw += bytes(min(255, int(a[i] + (b[i] - a[i]) * t + d)) for i in range(3))
    write(name, w, h, bytes(raw))


def png(name, w, h, color):
    row = b"\x00" + bytes(color) * w
    write(name, w, h, row * h)


def write(name, w, h, raw):

    def chunk(kind, data):
        return struct.pack(">I", len(data)) + kind + data + struct.pack(">I", zlib.crc32(kind + data) & 0xffffffff)

    with open(os.path.join(OUT, name), "wb") as f:
        f.write(b"\x89PNG\r\n\x1a\n")
        f.write(chunk(b"IHDR", struct.pack(">IIBBBBB", w, h, 8, 2, 0, 0, 0)))
        f.write(chunk(b"IDAT", zlib.compress(raw, 9)))
        f.write(chunk(b"IEND", b""))
    print(f"themes/white/backgrounds/{name}")


if __name__ == "__main__":
    os.makedirs(OUT, exist_ok=True)
    for old in os.listdir(OUT):
        os.remove(os.path.join(OUT, old))
    for name, color in FIELDS:
        png(name, W, H, rgb(color))
    for seed, (name, a, b, at) in enumerate(GRADIENTS):
        gradient(name, W, H, rgb(a), rgb(b), at, seed)
