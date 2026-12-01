"""Draws the watchapp's icons (pebble/resources/images/*.png).

Run from the repository root: python3 -I -B pebble/tools/make_icons.py
The PNGs are committed; this script is how they were made, so they can be redrawn.

The action bar's icons (prev, play, pause, next) are 18 x 18, 8-bit greyscale, opaque: a
white glyph on black, the action bar's own black. Opaque on purpose: the action bar draws a
1-bit icon with GCompOpAssign and any other with GCompOpSet, and an opaque black-and-white
icon looks the same either way, on the black-and-white and the colour Pebbles.

menu_icon.png, the app's icon in the watch's list of apps, is the Encore mark (the Android
app icon's repeat sign) in black on nothing: 25 x 25, 8-bit greyscale with alpha.
"""

import os
import struct
import sys
import zlib

SIZE = 18
MENU_SIZE = 25
MARK_HEIGHT = 23
OUT = os.path.join("pebble", "resources", "images")

# The PNG colour types used here.
GREY = 0
GREY_ALPHA = 4


def triangle(px, py, a, b, c):
    """Whether the pixel centre (px + 0.5, py + 0.5) is inside triangle abc."""
    x, y = px + 0.5, py + 0.5

    def side(p, q):
        return (q[0] - p[0]) * (y - p[1]) - (q[1] - p[1]) * (x - p[0])

    s1, s2, s3 = side(a, b), side(b, c), side(c, a)
    return (s1 >= 0 and s2 >= 0 and s3 >= 0) or (s1 <= 0 and s2 <= 0 and s3 <= 0)


def bar(px, py, x0, x1, y0, y1):
    return x0 <= px < x1 and y0 <= py < y1


def glyph(name, px, py):
    if name == "play":
        return triangle(px, py, (5, 3), (5, 15), (15, 9))
    if name == "pause":
        return bar(px, py, 4, 8, 3, 15) or bar(px, py, 10, 14, 3, 15)
    if name == "prev":
        return bar(px, py, 3, 5, 3, 15) or triangle(px, py, (15, 3), (15, 15), (5, 9))
    if name == "next":
        return bar(px, py, 13, 15, 3, 15) or triangle(px, py, (3, 3), (3, 15), (13, 9))
    raise ValueError(name)


def mark(px, py):
    """Whether the pixel centre is on the Encore mark in the menu icon."""
    # The app icon's own shapes (android/.../ic_launcher_foreground.xml): the mark spans
    # x 37.5 to 71.3 and y 35 to 73 there.
    scale = 38 / MARK_HEIGHT
    left = (MENU_SIZE - 33.8 / scale) / 2
    top = (MENU_SIZE - MARK_HEIGHT) / 2
    x = (px + 0.5 - left) * scale + 37.5
    y = (py + 0.5 - top) * scale + 35

    def dot(cx, cy):
        return (x - cx) ** 2 + (y - cy) ** 2 <= 4.7 ** 2

    def pill(start, width):
        radius = width / 2
        nearest = min(max(y, 35 + radius), 73 - radius)
        return (x - start - radius) ** 2 + (y - nearest) ** 2 <= radius ** 2

    return dot(42.2, 46.2) or dot(42.2, 61.8) or pill(51.5, 4.8) or pill(60.9, 10.4)


def png(rows, size, colour):
    def chunk(kind, data):
        body = kind + data
        return struct.pack(">I", len(data)) + body + struct.pack(">I", zlib.crc32(body) & 0xFFFFFFFF)

    raw = b"".join(bytes(1) + bytes(row) for row in rows)
    header = struct.pack(">IIBBBBB", size, size, 8, colour, 0, 0, 0)  # 8 bits a sample
    return b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", header) + chunk(b"IDAT", zlib.compress(raw, 9)) + chunk(b"IEND", b"")


def write(name, data):
    with open(os.path.join(OUT, name + ".png"), "wb") as f:
        f.write(data)


def main():
    os.makedirs(OUT, exist_ok=True)
    for name in ("prev", "play", "pause", "next"):
        rows = [[255 if glyph(name, x, y) else 0 for x in range(SIZE)] for y in range(SIZE)]
        write(name, png(rows, SIZE, GREY))
    # Grey and alpha, pixel by pixel: black where the mark is, clear elsewhere.
    rows = [
        [v for x in range(MENU_SIZE) for v in (0, 255 if mark(x, y) else 0)]
        for y in range(MENU_SIZE)
    ]
    write("menu_icon", png(rows, MENU_SIZE, GREY_ALPHA))
    return 0


if __name__ == "__main__":
    sys.exit(main())
