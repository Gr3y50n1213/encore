"""Checks the Roku channel before it is packed (roku.yml): the manifest has what a
channel needs, every SceneGraph XML file parses, every script a component names is
in the package, and every image the manifest names is a PNG of Roku's size."""
import re
import struct
import sys
import xml.etree.ElementTree as ET
from pathlib import Path

SIZES = {"mm_icon_focus_hd": (290, 218), "mm_icon_focus_fhd": (540, 405), "splash_screen_fhd": (1920, 1080)}


def png_size(p):
    head = p.read_bytes()[:24]
    if head[:8] != b"\x89PNG\r\n\x1a\n":
        raise SystemExit(f"{p} is not a PNG")
    return struct.unpack(">II", head[16:24])


RESERVED = set(
    "and createobject dim each else elseif end endfunction endif endsub endwhile exit exitfor exitwhile false for "
    "function goto if invalid let next not objfun or print rem return run step stop sub tab then to true type while mod".split()
)
BUILTINS = set("left right mid len str val int abs instr chr asc ucase lcase wait sleep rnd box pos getinterface formatjson parsejson".split())


# Roku's own SceneGraph nodes: a channel's component may not take one of their names.
ROKU_NODES = set(
    "node group layoutgroup scene rectangle label scrollinglabel scrollabletext simplelabel poster maskgroup font "
    "animation sequentialanimation parallelanimation timer contentnode video audio soundeffect channelstore task "
    "arraygrid labellist markuplist markupgrid postergrid checklist radiobuttonlist rowlist zoomrowlist targetlist "
    "targetgroup targetset timegrid overhang busyspinner trickplaybar dialog progressdialog standarddialog "
    "standardmessagedialog standardprogressdialog standardkeyboarddialog standardpinpaddialog pindialog keyboarddialog "
    "keyboard dynamickeyboard minikeyboard dynamicminikeyboard dynamicpinpad pinpad texteditbox voicetexteditbox "
    "button buttongroup panel panelset listpanel gridpanel infopane".split()
)
# Objects a Roku doesn't allow on the screen's thread: only a Task or main.brs may make them.
TASK_ONLY = ("rourltransfer", "roregistrysection", "roregistry", "rodatagramsocket", "rostreamsocket")


def check_threads(root, scripts, owner, extends):
    if extends == "Task":
        return
    for uri in scripts:
        for number, line in enumerate((root / uri.removeprefix("pkg:/")).read_text(encoding="utf-8").splitlines(), 1):
            made = re.search(r'CreateObject\(\s*"(\w+)"', line.split("'")[0], re.I)
            if made and made.group(1).lower() in TASK_ONLY:
                raise SystemExit(f"{uri}:{number}: {made.group(1)} can't be made on the screen's thread ({owner})")


def check_names(root, scripts, owner):
    """BrightScript ignores case: a variable named like a function, a built-in or a
    reserved word breaks the script (it crashed the channel in the simulator once)."""
    code = {}
    for uri in scripts:
        text = (root / uri.removeprefix("pkg:/")).read_text(encoding="utf-8")
        code[uri] = [re.sub(r'"[^"]*"', '""', line).split("'")[0] for line in text.splitlines()]
    functions = set()
    for lines in code.values():
        for line in lines:
            m = re.match(r"\s*(?:function|sub)\s+([A-Za-z_]\w*)", line, re.I)
            if m:
                name = m.group(1).lower()
                if name in RESERVED | BUILTINS:
                    raise SystemExit(f"{owner}: a function may not be called {m.group(1)}")
                functions.add(name)
    for uri, lines in code.items():
        for number, line in enumerate(lines, 1):
            names = re.findall(r"(?:^\s*|\bthen\s+|\belse\s+|\s:\s+)([A-Za-z_]\w*)[#&!%$]?\s*(?:=(?!=)|\+=|-=)", line, re.I)
            names += re.findall(r"^\s*for\s+(?:each\s+)?([A-Za-z_]\w*)", line, re.I)
            signature = re.match(r"\s*(?:function|sub)\s+\w+\s*\((.*)\)", line, re.I)
            if signature:
                names += re.findall(r"(?:^|,)\s*([A-Za-z_]\w*)", signature.group(1))
            for name in names:
                low = name.lower()
                if low in functions or low in RESERVED | BUILTINS:
                    raise SystemExit(f"{uri}:{number}: '{name}' is a function or reserved word in {owner}")


def main(root):
    root = Path(root)
    manifest = {}
    for line in (root / "manifest").read_text(encoding="utf-8").splitlines():
        if line and not line.startswith("#") and "=" in line:
            k, v = line.split("=", 1)
            manifest[k] = v
    for k in ("title", "major_version", "minor_version", "build_version", "mm_icon_focus_hd"):
        if k not in manifest:
            raise SystemExit(f"manifest has no {k}")
    for k, size in SIZES.items():
        if k in manifest:
            p = root / manifest[k].removeprefix("pkg:/")
            if png_size(p) != size:
                raise SystemExit(f"{p} is {png_size(p)}, Roku wants {size}")
    if not (root / "source" / "main.brs").exists():
        raise SystemExit("source/main.brs is missing")
    for x in sorted((root / "components").glob("*.xml")):
        tree = ET.parse(x)
        scripts = []
        for s in tree.iter("script"):
            uri = s.get("uri", "")
            if uri and not (root / uri.removeprefix("pkg:/")).exists():
                raise SystemExit(f"{x.name} names {uri}, which is not in the package")
            if uri:
                scripts.append(uri)
        check_names(root, scripts, x.name)
        component = tree.getroot()
        if component.get("name", "").lower() in ROKU_NODES:
            raise SystemExit(f"{x.name}: Roku already has a component called {component.get('name')}")
        check_threads(root, scripts, x.name, component.get("extends", ""))
        # A plain Node has only the fields code gives it later: an animation aimed at
        # one from the XML is refused on a real Roku (the simulator allows it).
        plain = {n.get("id") for n in component.iter("Node") if n.get("id")}
        for n in component.iter():
            target = n.get("fieldToInterp", "").split(".")[0]
            if target in plain:
                raise SystemExit(f"{x.name}: aim the animation at {target} in code, after the field is added")
    check_names(root, [f"pkg:/source/{p.name}" for p in sorted((root / "source").glob("*.brs"))], "source")
    # Every file the channel names in full is in the package.
    for source in sorted(root.rglob("*")):
        if source.suffix in (".xml", ".brs"):
            for name in re.findall(r"pkg:/([A-Za-z0-9_./-]+\.(?:png|ttf|brs|xml))", source.read_text(encoding="utf-8")):
                if not (root / name).exists():
                    raise SystemExit(f"{source.name} names pkg:/{name}, which is not in the package")
    print(f"roku channel ok: {manifest['title']} {manifest['major_version']}.{manifest['minor_version']}.{manifest['build_version']}")


if __name__ == "__main__":
    main(sys.argv[1])
