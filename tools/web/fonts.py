"""Makes the Inter weights the web players use from the app's variable font (Inter, SIL
Open Font License). As tools/roku/fonts.py does, with one difference: the glyphs carry no
"overlapping outlines" flag, which the font check of old TV engines (Chromium 53 and
earlier) refuses, dropping the whole font. Run by web-build.yml; needs fontTools. The
results aren't committed.

    python3 -I -B tools/web/fonts.py     writes web/dist/fonts-made/
"""
from pathlib import Path

from fontTools.ttLib import TTFont
from fontTools.varLib.instancer import OverlapMode, instantiateVariableFont

ROOT = Path(__file__).resolve().parents[2]
SOURCE = ROOT / "android" / "app" / "src" / "main" / "res" / "font" / "inter_variable.ttf"
OUT = ROOT / "web" / "dist" / "fonts-made"
WEIGHTS = {"Regular": 400, "SemiBold": 600, "ExtraBold": 800, "Black": 900}
# Bit 6 of a simple glyph's first flags (OVERLAP_SIMPLE), bit 10 of a component's.
OVERLAP_SIMPLE = 0x40
OVERLAP_COMPOUND = 0x0400


def main():
    OUT.mkdir(parents=True, exist_ok=True)
    for name, weight in WEIGHTS.items():
        font = TTFont(SOURCE)
        axes = {a.axisTag: a.defaultValue for a in font["fvar"].axes}
        axes["wght"] = weight
        instance = instantiateVariableFont(font, axes, overlap=OverlapMode.KEEP_AND_DONT_SET_FLAGS)
        glyf = instance["glyf"]
        for glyph_name in instance.getGlyphOrder():
            glyph = glyf[glyph_name]
            if glyph.isComposite():
                for part in glyph.components:
                    part.flags &= ~OVERLAP_COMPOUND
            elif glyph.numberOfContours > 0:
                for i in range(len(glyph.flags)):
                    glyph.flags[i] &= ~OVERLAP_SIMPLE
        # Each weight under its own family name, so nothing takes one for another.
        family = f"Encore Inter {name}"
        for record in instance["name"].names:
            new = {1: family, 2: "Regular", 4: family, 6: family.replace(" ", ""), 16: family, 17: "Regular"}.get(record.nameID)
            if new:
                record.string = new
        instance["OS/2"].usWeightClass = weight
        target = OUT / f"Inter-{name}.ttf"
        instance.save(target)
        print(f"{target.name}: {target.stat().st_size // 1024} KB")


if __name__ == "__main__":
    main()
