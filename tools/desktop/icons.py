"""Draws the Encore icon for the Windows and Linux app: flutter/windows/runner/resources/
app_icon.ico and flutter/linux/packaging/icons/. The drawing is the Android launcher
icon's (ADR android-0004), read from its drawables by tools/roku/images.py, cut to the
same rounded square as the Roku channel's logo. Standard library only. Run again after
the icon changes:

    python3 -I -B tools/desktop/icons.py
"""
import importlib.util
import struct
import tempfile
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
ICO = ROOT / "flutter" / "windows" / "runner" / "resources" / "app_icon.ico"
HICOLOR = ROOT / "flutter" / "linux" / "packaging" / "icons" / "hicolor"
ICO_SIZES = (16, 20, 24, 32, 40, 48, 64, 96, 128, 256)
LINUX_SIZES = (16, 24, 32, 48, 64, 128, 256, 512)

spec = importlib.util.spec_from_file_location("roku_images", ROOT / "tools" / "roku" / "images.py")
roku = importlib.util.module_from_spec(spec)
spec.loader.exec_module(roku)


def png_bytes(rows):
    with tempfile.TemporaryDirectory() as folder:
        path = Path(folder) / "icon.png"
        roku.colour_png(path, rows, alpha=True)
        return path.read_bytes()


def dib_bytes(rows):
    """An icon's bitmap form: 32-bit BGRA bottom up, then the (unused) one-bit mask.
    Windows reads PNG entries only reliably at 256 pixels."""
    size = len(rows)
    pixels = bytearray()
    for y in range(size - 1, -1, -1):
        for x, (r, g, b, a) in enumerate(rows[y]):
            dither = roku.DITHER[y % 4][x % 4]
            pixels += bytes(min(int(c + dither), 255) for c in (b, g, r))
            pixels.append(round(255 * a))
    mask = bytes((size + 31) // 32 * 4 * size)
    head = struct.pack("<IiiHHIIiiII", 40, size, size * 2, 1, 32, 0, len(pixels) + len(mask), 0, 0, 0, 0)
    return head + bytes(pixels) + mask


def main():
    drawn = {size: roku.cut_out(size) for size in sorted(set(ICO_SIZES + LINUX_SIZES))}
    images = [png_bytes(drawn[s]) if s >= 256 else dib_bytes(drawn[s]) for s in ICO_SIZES]
    at = 6 + 16 * len(images)
    directory = struct.pack("<HHH", 0, 1, len(images))
    for size, image in zip(ICO_SIZES, images):
        directory += struct.pack("<BBBBHHII", size % 256, size % 256, 0, 0, 1, 32, len(image), at)
        at += len(image)
    ICO.write_bytes(directory + b"".join(images))
    for size in LINUX_SIZES:
        folder = HICOLOR / f"{size}x{size}" / "apps"
        folder.mkdir(parents=True, exist_ok=True)
        (folder / "encore.png").write_bytes(png_bytes(drawn[size]))
    print(f"{ICO.relative_to(ROOT)} and {len(LINUX_SIZES)} PNG icons")


if __name__ == "__main__":
    main()
