"""Gather the licence texts of every Rust crate linked into the desktop app or the
companion server.

    python3 -I -B tools/desktop/rust_licences.py core encore-dart OUT.txt
    python3 -I -B tools/desktop/rust_licences.py server encore-server OUT.txt [TARGET]

Reads `cargo metadata --locked` for the target (this computer's unless one is named), follows the normal
dependencies of the named package (not build or test ones: they aren't shipped), and
takes the LICENSE, COPYING, COPYRIGHT, NOTICE and UNLICENSE files each registry or git
crate carries. Crates with the same text share one entry. A crate that ships no such
file gets the standard text of a licence it declares, taken from another crate (MIT
from the text below, with the crate's authors), and the run fails if there is none.

The output is entries divided by a line of equals signs, each a "crates:" line, an
empty line and the text, as the desktop app's licence page reads it. The CMake build
writes it into the app's data folder (flutter/encore_core.cmake); the server's release
files and its Docker image carry it as THIRD_PARTY_LICENSES.txt (server/Dockerfile,
release.yml). Standard library only.
"""

import json
import os
import re
import subprocess
import sys

DIVIDER = "=" * 72
FILES = re.compile(r"^(licen[cs]e|copying|copyright|notice|unlicense)", re.IGNORECASE)

MIT = """MIT License

Copyright (c) {authors}

Permission is hereby granted, free of charge, to any person obtaining a copy of this
software and associated documentation files (the "Software"), to deal in the Software
without restriction, including without limitation the rights to use, copy, modify,
merge, publish, distribute, sublicense, and/or sell copies of the Software, and to
permit persons to whom the Software is furnished to do so, subject to the following
conditions:

The above copyright notice and this permission notice shall be included in all copies
or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR IMPLIED,
INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY, FITNESS FOR A
PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE AUTHORS OR COPYRIGHT
HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER LIABILITY, WHETHER IN AN ACTION OF
CONTRACT, TORT OR OTHERWISE, ARISING FROM, OUT OF OR IN CONNECTION WITH THE SOFTWARE
OR THE USE OR OTHER DEALINGS IN THE SOFTWARE."""

# A phrase each standard text holds, to find one in another crate's files.
MARKS = {
    "Apache-2.0": "TERMS AND CONDITIONS FOR USE, REPRODUCTION, AND DISTRIBUTION",
    "MPL-2.0": "Mozilla Public License Version 2.0",
    "Unicode-3.0": "UNICODE LICENSE V3",
}


def shipped(metadata, root_name):
    """The ids of the packages linked into `root_name`."""
    by_name = {p["name"]: p["id"] for p in metadata["packages"] if p["source"] is None}
    nodes = {n["id"]: n for n in metadata["resolve"]["nodes"]}
    seen, todo = set(), [by_name[root_name]]
    while todo:
        current = todo.pop()
        if current in seen:
            continue
        seen.add(current)
        for dep in nodes[current]["deps"]:
            if any(kind["kind"] is None for kind in dep["dep_kinds"]):
                todo.append(dep["pkg"])
    return seen


def texts_of(folder):
    found = []
    for name in sorted(os.listdir(folder)):
        path = os.path.join(folder, name)
        if FILES.match(name) and os.path.isdir(path):
            found.extend(texts_of_all(path))
        elif FILES.match(name) and os.path.getsize(path) < 200_000:
            with open(path, encoding="utf-8", errors="replace") as f:
                found.append(f.read().replace("\r\n", "\n").strip())
    return [t for t in found if t]


def texts_of_all(folder):
    """Every file of a licences folder."""
    found = []
    for name in sorted(os.listdir(folder)):
        path = os.path.join(folder, name)
        if os.path.isfile(path) and os.path.getsize(path) < 200_000:
            with open(path, encoding="utf-8", errors="replace") as f:
                found.append(f.read().replace("\r\n", "\n").strip())
    return found


def main():
    if len(sys.argv) not in (4, 5):
        sys.exit(__doc__)
    workspace, root_name, out = sys.argv[1:4]
    target = sys.argv[4] if len(sys.argv) == 5 else next(
        line.split()[1]
        for line in subprocess.check_output(["rustc", "-vV"], text=True).splitlines()
        if line.startswith("host:")
    )
    metadata = json.loads(
        subprocess.check_output(
            ["cargo", "metadata", "--locked", "--format-version", "1", "--filter-platform", target],
            cwd=workspace,
        )
    )
    wanted = shipped(metadata, root_name)
    crates = sorted(
        (p for p in metadata["packages"] if p["id"] in wanted and p["source"] is not None),
        key=lambda p: (p["name"], p["version"]),
    )
    entries = {}  # text -> crate names
    bare = []
    for p in crates:
        label = f"{p['name']} {p['version']}"
        texts = texts_of(os.path.dirname(p["manifest_path"]))
        if not texts:
            bare.append(p)
        for text in texts:
            entries.setdefault(text, []).append(label)

    standard = {}
    for spdx, mark in MARKS.items():
        standard[spdx] = next(
            (t for t in sorted(entries, key=len) if mark.lower() in t.lower()), None
        )
    problems = []
    for p in bare:
        label = f"{p['name']} {p['version']}"
        declared = p.get("license") or ""
        authors = ", ".join(re.sub(r"\s*<[^>]*>", "", a) for a in p.get("authors") or [])
        said = f"{label} ships no licence file. Its package declares: {declared or 'nothing'}."
        text = None
        if re.search(r"\bMIT\b", declared):
            text = MIT.format(authors=authors or f"the {p['name']} authors")
        else:
            text = next((standard[s] for s in MARKS if s in declared and standard[s]), None)
        if text is None:
            problems.append(said)
            continue
        entries.setdefault(f"{said}\n\n{text}", []).append(label)
        print(said)
    if problems:
        sys.exit("No licence text for:\n" + "\n".join(problems))

    parts = [
        f"crates: {', '.join(names)}\n\n{text}"
        for text, names in sorted(entries.items(), key=lambda e: e[1])
    ]
    with open(out, "w", encoding="utf-8", newline="\n") as f:
        f.write(f"\n{DIVIDER}\n".join(parts) + "\n")
    print(f"{len(crates)} crates, {len(parts)} licence texts, {os.path.getsize(out)} bytes")


if __name__ == "__main__":
    main()
