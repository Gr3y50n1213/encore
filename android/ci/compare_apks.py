"""Fail unless two folders hold the same APKs, byte for byte; say which entries differ.

    python3 -I -B compare_apks.py <folder> <folder>
Standard library only.
"""

import hashlib
import pathlib
import sys
import zipfile


def entries(path):
    with zipfile.ZipFile(path) as z:
        return {i.filename: (hashlib.sha256(z.read(i)).hexdigest(), i.date_time, i.compress_type) for i in z.infolist()}


def main(first, second):
    a = {p.name: p for p in pathlib.Path(first).glob("*.apk")}
    b = {p.name: p for p in pathlib.Path(second).glob("*.apk")}
    if not a or set(a) != set(b):
        print(f"different files: {sorted(a)} and {sorted(b)}")
        return 1
    failed = False
    for name in sorted(a):
        one, two = a[name].read_bytes(), b[name].read_bytes()
        if one == two:
            print(f"same: {name} {hashlib.sha256(one).hexdigest()}")
            continue
        failed = True
        x, y = entries(a[name]), entries(b[name])
        differ = sorted(n for n in set(x) | set(y) if x.get(n) != y.get(n))
        print(f"DIFFERENT: {name}: {len(differ)} entries: {differ[:30] or 'only the order or the zip padding'}")
    return 1 if failed else 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1], sys.argv[2]))
