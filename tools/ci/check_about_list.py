"""Every library built into the Android app must be in the list its About screen shows:
core/THIRD_PARTY_LICENSES.md, the "Compiled into the apps" and "Added in Phase 10" tables.

    python3 -I -B tools/ci/check_about_list.py
    python3 -I -B tools/ci/check_about_list.py --self-test

Needs cargo. Standard library only.
"""

import subprocess
import sys

SECTIONS = ("Compiled into the apps", "Added in Phase 10")


def listed(text):
    names, section = set(), ""
    for line in text.splitlines():
        line = line.strip()
        if line.startswith("#"):
            section = line.lstrip("#").strip()
        elif line.startswith("|") and section.startswith(SECTIONS):
            cells = [c.strip() for c in line.strip("|").split("|")]
            if len(cells) >= 3 and cells[0] != "Crate" and not cells[0].startswith("-"):
                names.add(cells[0])
    return names


def built(tree):
    """Names from `cargo tree --prefix none -f {p}`, this project's own left out."""
    return {line.split()[0] for line in tree.splitlines() if line.strip() and not line.startswith("encore")}


def self_test():
    text = "## Compiled into the apps\n| Crate | Version | L |\n| --- | --- | --- |\n| a | 1 | MIT |\n## Server\n| b | 1 | MIT |\n"
    assert listed(text) == {"a"}
    assert built("encore-core v1.0.0\na v1.0.0\nb v2.0.0 (*)\n\n") == {"a", "b"}
    print("self-test OK")


def main():
    if "--self-test" in sys.argv:
        self_test()
        return 0
    tree = subprocess.run(
        ["cargo", "tree", "--locked", "--manifest-path", "core/Cargo.toml", "-p", "encore-core",
         "-e", "normal", "--target", "aarch64-linux-android", "--prefix", "none", "-f", "{p}"],
        capture_output=True, text=True, check=True,
    ).stdout
    with open("core/THIRD_PARTY_LICENSES.md", encoding="utf-8") as f:
        missing = sorted(built(tree) - listed(f.read()))
    if missing:
        print("In the Android app, but not in the list its About screen shows "
              "(core/THIRD_PARTY_LICENSES.md): " + ", ".join(missing))
        return 1
    print(f"{len(built(tree))} libraries in the Android app, all listed")
    return 0


if __name__ == "__main__":
    sys.exit(main())
