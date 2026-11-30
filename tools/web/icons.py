"""Draws the web, webOS and Tizen players' icons from the Android launcher's drawables,
with the Roku channel's drawing code (tools/roku/images.py). Standard library only; the
results aren't committed.

    python3 -I -B tools/web/icons.py     writes web/dist/icons/
"""
import importlib.util
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
OUT = ROOT / "web" / "dist" / "icons"


def drawing():
    spec = importlib.util.spec_from_file_location("encore_images", ROOT / "tools" / "roku" / "images.py")
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


def main():
    art = drawing()
    for name in ("web", "webos", "tizen"):
        (OUT / name).mkdir(parents=True, exist_ok=True)
    art.colour_png(OUT / "web" / "icon.png", art.cut_out(512), alpha=True)
    art.colour_png(OUT / "webos" / "icon.png", art.logo(80, 80))
    art.colour_png(OUT / "webos" / "largeIcon.png", art.logo(130, 130))
    size = 360
    left, top = (1920 - size) // 2, (1080 - size) // 2
    screen = [[list(art.SPLASH) for _ in range(1920)] for _ in range(1080)]
    for y, row in enumerate(art.cut_out(size)):
        for x, (r, g, b, inside) in enumerate(row):
            screen[top + y][left + x] = [under + (over - under) * inside for under, over in zip(art.SPLASH, (r, g, b))]
    art.colour_png(OUT / "webos" / "splash.png", screen)
    art.colour_png(OUT / "tizen" / "icon.png", art.logo(512, 423))
    print("icons written to", OUT.relative_to(ROOT))


if __name__ == "__main__":
    main()
