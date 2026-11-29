"""Draws the shapes and icons the Roku channel shows, into roku/images/ui/. Standard
library only. Icons come from the Android app's Material Symbols drawables (Apache-2.0),
so both apps draw the same ones. Run again after changing anything here:

    python3 -I -B tools/roku/images.py

Everything is white on transparent; the channel tints it (a Poster's blendColor).
"""
import math
import re
import struct
import zlib
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
OUT = ROOT / "roku" / "images" / "ui"
DRAWABLE = ROOT / "android" / "app" / "src" / "main" / "res" / "drawable"
ICONS = {
    "play": "sym_play_arrow_fill", "pause": "sym_pause_fill", "next": "sym_skip_next_fill",
    "previous": "sym_skip_previous_fill", "moon": "sym_bedtime", "lyrics": "sym_lyrics",
    "queue": "sym_queue_music", "shuffle": "sym_shuffle", "heart": "sym_favorite",
    "heart_on": "sym_favorite_fill", "note": "sym_music_note", "home": "sym_home_fill",
    "library": "sym_library_music_fill", "search": "sym_search", "settings": "sym_settings",
    "repeat_one": "sym_repeat_one",
    "autoplay": "sym_autoplay",
}
SAMPLES = 4  # per pixel, each way


def png(path, width, height, alpha, black=()):
    """White pixels with `alpha` (a flat list, 0..255); `black` are 9-patch marks."""
    marks = set(black)
    raw = bytearray()
    for y in range(height):
        raw.append(0)
        for x in range(width):
            if (x, y) in marks:
                raw += b"\x00\x00\x00\xff"
            else:
                a = alpha[y * width + x]
                raw += b"\xff\xff\xff" + bytes([a]) if a else b"\x00\x00\x00\x00"
    def chunk(kind, data):
        return struct.pack(">I", len(data)) + kind + data + struct.pack(">I", zlib.crc32(kind + data))
    head = struct.pack(">IIBBBBB", width, height, 8, 6, 0, 0, 0)
    path.write_bytes(b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", head) + chunk(b"IDAT", zlib.compress(bytes(raw), 9)) + chunk(b"IEND", b""))


def fill(width, height, inside):
    """Coverage of the shape `inside(x, y)` for every pixel."""
    out = [0] * (width * height)
    step = [(i + 0.5) / SAMPLES for i in range(SAMPLES)]
    for y in range(height):
        for x in range(width):
            hits = sum(1 for dy in step for dx in step if inside(x + dx, y + dy))
            out[y * width + x] = round(255 * hits / SAMPLES**2)
    return out


def in_round_rect(x, y, left, top, right, bottom, radius):
    if not (left <= x <= right and top <= y <= bottom):
        return False
    cx = min(max(x, left + radius), right - radius)
    cy = min(max(y, top + radius), bottom - radius)
    return (x - cx) ** 2 + (y - cy) ** 2 <= radius**2


def nine_patch(name, size, radius, ring=0):
    """A rounded square that stretches from its middle; `ring` draws only an outline."""
    def inside(x, y):
        outer = in_round_rect(x, y, 0, 0, size, size, radius)
        if not ring:
            return outer
        return outer and not in_round_rect(x, y, ring, ring, size - ring, size - ring, max(radius - ring, 0))

    body = fill(size, size, inside)
    full = size + 2
    alpha = [0] * (full * full)
    for y in range(size):
        alpha[(y + 1) * full + 1 : (y + 1) * full + 1 + size] = body[y * size : (y + 1) * size]
    middle = size // 2
    marks = [(0, middle), (0, middle + 1), (middle, 0), (middle + 1, 0)]
    png(OUT / f"{name}.9.png", full, full, alpha, marks)


# --- Path data (the subset Material Symbols use: M L H V Q T C Z). ---

def polygons(data):
    tokens = re.findall(r"[A-Za-z]|-?(?:\d+\.?\d*|\.\d+)(?:e-?\d+)?", data)
    shapes, current = [], []
    x = y = sx = sy = 0.0
    last_control = None
    command = None
    i = 0

    def number():
        nonlocal i
        value = float(tokens[i])
        i += 1
        return value

    def curve(points):
        for k in range(1, 17):
            t = k / 16
            level = points
            while len(level) > 1:
                level = [((1 - t) * a[0] + t * b[0], (1 - t) * a[1] + t * b[1]) for a, b in zip(level, level[1:])]
            current.append(level[0])

    while i < len(tokens):
        if tokens[i].isalpha():
            command = tokens[i]
            i += 1
        kind, relative = command.upper(), command.islower()
        ox, oy = (x, y) if relative else (0.0, 0.0)
        if kind == "Z":
            if current:
                shapes.append(current)
            current, x, y, last_control = [], sx, sy, None
            continue
        if kind == "M":
            if current:
                shapes.append(current)
            x, y = number() + ox, number() + oy
            sx, sy, current, last_control = x, y, [(x, y)], None
            command = "l" if relative else "L"
            continue
        if not current:
            current = [(x, y)]
        if kind == "L":
            x, y = number() + ox, number() + oy
            current.append((x, y))
            last_control = None
        elif kind == "H":
            x = number() + ox
            current.append((x, y))
            last_control = None
        elif kind == "V":
            y = number() + oy
            current.append((x, y))
            last_control = None
        elif kind == "Q":
            c = (number() + ox, number() + oy)
            end = (number() + ox, number() + oy)
            curve([(x, y), c, end])
            last_control, (x, y) = c, end
        elif kind == "T":
            c = (2 * x - last_control[0], 2 * y - last_control[1]) if last_control else (x, y)
            end = (number() + ox, number() + oy)
            curve([(x, y), c, end])
            last_control, (x, y) = c, end
        elif kind == "C":
            a = (number() + ox, number() + oy)
            b = (number() + ox, number() + oy)
            end = (number() + ox, number() + oy)
            curve([(x, y), a, b, end])
            last_control, (x, y) = None, end
        else:
            raise SystemExit(f"path command {command} isn't handled")
    if current:
        shapes.append(current)
    return shapes


def raster(shapes, size):
    """Non-zero winding, SAMPLES x SAMPLES per pixel, by scanline."""
    edges = []
    for shape in shapes:
        for (ax, ay), (bx, by) in zip(shape, shape[1:] + shape[:1]):
            if ay != by:
                edges.append((ax, ay, bx, by))
    counts = [0] * (size * size)
    for row in range(size * SAMPLES):
        y = (row + 0.5) / SAMPLES
        crossings = sorted(
            (ax + (y - ay) * (bx - ax) / (by - ay), 1 if by > ay else -1)
            for ax, ay, bx, by in edges
            if min(ay, by) <= y < max(ay, by)
        )
        winding, start = 0, 0.0
        for x, direction in crossings:
            if winding == 0:
                start = x
            winding += direction
            if winding == 0:
                first = max(0, math.ceil(start * SAMPLES - 0.5))
                last = min(size * SAMPLES, math.ceil(x * SAMPLES - 0.5))
                for col in range(first, last):
                    counts[(row // SAMPLES) * size + col // SAMPLES] += 1
    return [round(255 * c / SAMPLES**2) for c in counts]


def icon(name, drawable, size=96):
    xml = (DRAWABLE / f"{drawable}.xml").read_text(encoding="utf-8")
    view = float(re.search(r'viewportWidth="([\d.]+)"', xml).group(1))
    shift = re.search(r'translateY="(-?[\d.]+)"', xml)
    dy = float(shift.group(1)) if shift else 0.0
    shapes = []
    for data in re.findall(r'pathData="([^"]+)"', xml):
        shapes += [[(px * size / view, (py + dy) * size / view) for px, py in s] for s in polygons(data)]
    png(OUT / f"{name}.png", size, size, raster(shapes, size))


# --- The progress bar, Material 3's wavy one as the phone shows it (2 px to a dp). ---
HALF_WAVE = 40  # a 40 dp wavelength
PEAK = 6.0  # 3 dp either side of the middle
STROKE = 8  # 4 dp, round ends
STRIP = 1120  # wide enough for the longest bar and a wavelength of sliding
LEVELS = 8  # the wave's height in eighths, for its change between playing and paused


def wave_y(x, peak):
    """The middle of the line at x: Material draws each half wave as a quadratic curve
    with its control point twice as high as the peak, which is this parabola; the first
    half dips."""
    half = int(x // HALF_WAVE)
    u = x / HALF_WAVE - half
    return (1 if half % 2 == 0 else -1) * 4 * peak * u * (1 - u)


def squiggle():
    height, middle, radius = 24, 12, STROKE / 2
    for level in range(1, LEVELS + 1):
        peak = PEAK * level / LEVELS
        # The line's centre, finely: a pixel is part of it within half a stroke of this.
        centre = [(i / 8, middle + wave_y(i / 8, peak)) for i in range(-40, STRIP * 8 + 40)]

        def on_line(x, y):
            at = int(x * 8) + 40
            return any((x - px) ** 2 + (y - py) ** 2 <= radius**2 for px, py in centre[max(0, at - 40) : at + 41])

        # One wavelength is drawn and repeated: the shape repeats exactly.
        one = fill(2 * HALF_WAVE, height, on_line)
        row = 2 * HALF_WAVE
        alpha = [one[y * row + x % row] for y in range(height) for x in range(STRIP)]
        png(OUT / f"wave_{level}.png", STRIP, height, alpha)
    png(OUT / "dot.png", STROKE, STROKE, fill(STROKE, STROKE, lambda x, y: (x - 4) ** 2 + (y - 4) ** 2 <= 16))
    # The left half of a dot: the track's round start, which mustn't overlap the track
    # (both are see-through).
    png(OUT / "cap_left.png", 4, STROKE, fill(4, STROKE, lambda x, y: (x - 4) ** 2 + (y - 4) ** 2 <= 16))
    png(OUT / "handle.png", 8, 48, fill(8, 48, lambda x, y: in_round_rect(x, y, 0, 0, 8, 48, 4)))


def main():
    OUT.mkdir(parents=True, exist_ok=True)
    for name, drawable in ICONS.items():
        icon(name, drawable)
    png(OUT / "circle.png", 160, 160, fill(160, 160, lambda x, y: (x - 80) ** 2 + (y - 80) ** 2 <= 80**2))
    nine_patch("pill_72", 72, 36)
    nine_patch("pill_112", 112, 56)
    nine_patch("round_32", 66, 32)
    # Focus rings: 10 px larger than their button on every side, 5 px thick.
    nine_patch("ring_92", 92, 46, ring=5)
    nine_patch("ring_132", 132, 66, ring=5)
    png(OUT / "ring_circle.png", 216, 216, fill(216, 216, lambda x, y: 98**2 < (x - 108) ** 2 + (y - 108) ** 2 <= 108**2))
    nine_patch("ring_tile", 76, 34, ring=5)  # round a cover or a card
    # The same corners for the two larger covers that sit on a plain ground.
    for size, radius in ((440, 50), (156, 18)):
        png(OUT / f"corners_{size}.png", size, size, fill(size, size, lambda x, y: not in_round_rect(x, y, 0, 0, size, size, radius)))
    png(OUT / "cover_mask.png", 512, 512, fill(512, 512, lambda x, y: in_round_rect(x, y, 0, 0, 512, 512, 58)))
    # The corners of a 224 px cover, painted in the ground's colour over a square picture:
    # a grid of masks is slow to draw.
    png(OUT / "corners_224.png", 224, 224, fill(224, 224, lambda x, y: not in_round_rect(x, y, 0, 0, 224, 224, 25)))
    squiggle()
    print(f"{len(list(OUT.glob('*.png')))} images in {OUT.relative_to(ROOT)}")


if __name__ == "__main__":
    main()
