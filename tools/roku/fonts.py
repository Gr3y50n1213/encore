"""Makes the Inter weights the Roku channel uses from the app's variable font (Inter, SIL
Open Font License): a Roku draws only a variable font's default weight. Run when packing
(roku.yml); needs fontTools. The results aren't committed.

    python3 -I -B tools/roku/fonts.py
"""
from pathlib import Path

from fontTools.ttLib import TTFont
from fontTools.varLib.instancer import instantiateVariableFont

ROOT = Path(__file__).resolve().parents[2]
SOURCE = ROOT / "android" / "app" / "src" / "main" / "res" / "font" / "inter_variable.ttf"
OUT = ROOT / "roku" / "fonts"
WEIGHTS = {"Regular": 400, "SemiBold": 600, "ExtraBold": 800}


def main():
    OUT.mkdir(parents=True, exist_ok=True)
    for name, weight in WEIGHTS.items():
        font = TTFont(SOURCE)
        axes = {a.axisTag: a.defaultValue for a in font["fvar"].axes}
        axes["wght"] = weight
        instance = instantiateVariableFont(font, axes)
        target = OUT / f"Inter-{name}.ttf"
        instance.save(target)
        print(f"{target.name}: {target.stat().st_size // 1024} KB")


if __name__ == "__main__":
    main()
