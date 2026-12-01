"""Fail when a library that ships in an APK is missing from THIRD_PARTY_LICENSES.md, is listed
at another version, or declares a licence nobody reviewed (plan section 24). The Rust side is
tools/ci/check_licences.py.

    python3 -I -B check_licences.py THIRD_PARTY_LICENSES.md <gradle home> <tree>... [--watch <tree>...]
    python3 -I -B check_licences.py --self-test

Each <tree> is the output of `gradlew <module>:dependencies --configuration <...RuntimeClasspath>`.
Phone and TV libraries each need a table row "| group:artifact | version |", and every row must
still ship. The watch's libraries may instead be named in the watch section's text. Licences come
from the POMs in the Gradle cache (following <parent> when a POM declares none). A POM the
cache doesn't hold (GitHub's cache cleanup drops files a run didn't read) is fetched from the
public repositories instead.
Standard library only.
"""

import pathlib
import re
import sys
import time
import urllib.error
import urllib.request
import xml.etree.ElementTree as ET

WATCH_HEADING = "## In the watch APK"
# Where the libraries come from (the build's repositories), for a POM the cache lacks.
REPOSITORIES = (
    "https://dl.google.com/dl/android/maven2",
    "https://repo.maven.apache.org/maven2",
    # Where android/settings.gradle.kts gets rustls-platform-verifier.
    "https://github.com/rustls/rustls-platform-verifier/raw/maven-archive/android-release-support/maven",
)
# What a POM may call a reviewed licence.
REVIEWED = [
    r"apache.*2(\.0)?",
    r"\bmit\b",
    r"bsd.*3|3-clause bsd|new bsd",
    r"mozilla public license.*2|mpl-2",
]
# Closed source but approved by the owner, for these groups only (tools/ci/licences.json).
GOOGLE_SDK = r"android software development kit license"
GOOGLE_GROUPS = ("com.google.android.gms",)
# POMs that declare nothing, read by hand and recorded in THIRD_PARTY_LICENSES.md.
UNDECLARED = {"org.rustls:rustls-platform-verifier"}

LINE = re.compile(r"[+\\]--- ([\w.\-]+):([\w.\-]+)(?::(\{[^}]*\}|[^\s]+))?(?: -> ([^\s]+))?(.*)$")
ROW = re.compile(r"^\| *([\w.\-]+:[\w.\-]+) *\| *([^| ]+) *\|", re.M)


def parse_tree(text):
    """{"group:artifact": version} of the resolved libraries: no constraints, BOMs or projects."""
    found = {}
    for line in text.splitlines():
        m = LINE.search(line)
        if not m:
            continue
        group, artifact, declared, resolved, rest = m.groups()
        # "(c)" is a version constraint, not a dependency; a BOM ships nothing.
        if "(c)" in rest or artifact.endswith("-bom") or artifact == "bom":
            continue
        if resolved and ":" in resolved:  # replaced by another module
            group, artifact, resolved = resolved.split(":")
        version = resolved or declared
        if version:
            found[f"{group}:{artifact}"] = version
    return found


def allowed(module, names):
    """Whether one of the licences a POM declares (it may offer a choice) is reviewed."""
    if not names:
        return module in UNDECLARED
    for name in (n.lower() for n in names):
        if any(re.search(p, name) for p in REVIEWED):
            return True
        if re.search(GOOGLE_SDK, name) and module.split(":")[0] in GOOGLE_GROUPS:
            return True
    return False


def compare(doc, apps, watch):
    """The problems between the document and the resolved libraries."""
    head, _, tail = doc.partition(WATCH_HEADING)
    rows = dict(ROW.findall(head))
    watch_rows = dict(ROW.findall(tail))
    problems = []
    for module, version in sorted(apps.items()):
        if module not in rows:
            problems.append(f"{module} {version} ships in the app but has no row")
        elif rows[module] != version:
            problems.append(f"{module} ships at {version}, listed at {rows[module]}")
    for module in sorted(set(rows) - set(apps)):
        problems.append(f"{module} is listed but no longer ships in the phone or TV app")
    for module, version in sorted(watch.items()):
        listed = watch_rows.get(module, rows.get(module))
        artifact = module.split(":")[1]
        # A library's platform variant ("-android", "-jvm") is covered by its own name.
        plain = re.sub(r"-(android|jvm)$", "", artifact)
        named = any(f"`{a}`" in tail for a in (artifact, plain)) or module.rsplit("-", 1)[0] in watch_rows
        if listed is None and not named:
            problems.append(f"{module} {version} ships on the watch but is not listed or named")
        elif module in watch_rows and watch_rows[module] != version:
            problems.append(f"{module} ships on the watch at {version}, listed at {watch_rows[module]}")
    return problems


def fetch_pom(group, artifact, version):
    """The POM's text from the public repositories, or None (a 404 in each, or no network)."""
    path = f"{group.replace('.', '/')}/{artifact}/{version}/{artifact}-{version}.pom"
    for repository in REPOSITORIES:
        for attempt in range(3):
            try:
                with urllib.request.urlopen(f"{repository}/{path}", timeout=30) as answer:
                    return answer.read()
            except urllib.error.HTTPError as error:
                if error.code == 404:
                    break
            except OSError:
                pass
            time.sleep(2)
    return None


def pom_names(cache, module, version, depth=0):
    group, artifact = module.split(":")
    pom = next((cache / group / artifact / version).glob(f"*/{artifact}-{version}.pom"), None)
    if depth > 4:
        return None if depth == 0 else []
    data = pom.read_bytes() if pom is not None else fetch_pom(group, artifact, version)
    if data is None:
        return None if depth == 0 else []
    root = ET.fromstring(data)
    ns = {"m": root.tag.split("}")[0].strip("{")} if root.tag.startswith("{") else {"m": ""}
    q = (lambda t: f"m:{t}") if ns["m"] else (lambda t: t)
    names = [n.text.strip() for n in root.findall(f"{q('licenses')}/{q('license')}/{q('name')}", ns) if n.text]
    if names:
        return names
    parent = root.find(q("parent"), ns)
    if parent is None:
        return []
    value = lambda t: parent.find(q(t), ns).text.strip()
    return pom_names(cache, f"{value('groupId')}:{value('artifactId')}", value("version"), depth + 1) or []


def self_test():
    tree = """
+--- a.b:one:1.0
|    \\--- a.b:two:{strictly 1.0} -> 2.0 (*)
|    +--- a.b:three -> 3.0
+--- a.b:con:9 (c)
+--- a.b:x-bom:1
\\--- project :wearlink
"""
    got = parse_tree(tree)
    assert got == {"a.b:one": "1.0", "a.b:two": "2.0", "a.b:three": "3.0"}, got
    assert allowed("a:b", ["The Apache Software License, Version 2.0"])
    assert allowed("a:b", ["LGPL-2.1-or-later", "Apache License Version 2.0"])
    assert not allowed("a:b", ["GNU General Public License v3.0"])
    assert not allowed("a:b", ["Android Software Development Kit License"])
    assert allowed("com.google.android.gms:b", ["Android Software Development Kit License"])
    assert not allowed("a:b", [])
    doc = "| a.b:one | 1.0 | x |\n| a.b:gone | 1 | x |\n## In the watch APK\n`two`\n"
    problems = compare(doc, {"a.b:one": "1.1", "a.b:new": "1"}, {"a.b:two-android": "2", "a.b:other": "1"})
    assert len(problems) == 4, problems
    # A POM missing from the cache is read from the repositories instead.
    global fetch_pom
    real = fetch_pom
    try:
        fetch_pom = lambda g, a, v: b"<project><licenses><license><name>The Apache Software License, Version 2.0</name></license></licenses></project>" if a == "here" else None
        assert pom_names(pathlib.Path("/no/such/cache"), "a.b:here", "1") == ["The Apache Software License, Version 2.0"]
        assert pom_names(pathlib.Path("/no/such/cache"), "a.b:nowhere", "1") is None
    finally:
        fetch_pom = real
    print("check_licences: self-test passed")


def main(argv):
    if argv == ["--self-test"]:
        self_test()
        return 0
    doc_path, home, *trees = argv
    split = trees.index("--watch") if "--watch" in trees else len(trees)
    apps, watch = {}, {}
    for target, paths in ((apps, trees[:split]), (watch, trees[split + 1:])):
        for path in paths:
            found = parse_tree(pathlib.Path(path).read_text(encoding="utf-8", errors="replace"))
            if not found:
                print(f"no libraries read from {path}", file=sys.stderr)
                return 1
            target.update(found)
    problems = compare(pathlib.Path(doc_path).read_text(encoding="utf-8"), apps, watch)
    cache = pathlib.Path(home) / "caches/modules-2/files-2.1"
    for module, version in sorted({**apps, **watch}.items()):
        names = pom_names(cache, module, version)
        if names is None:
            problems.append(f"{module} {version}: no POM in the Gradle cache")
        elif not allowed(module, names):
            problems.append(f"{module} {version}: licence not reviewed: {names or 'none declared'}")
    for p in problems:
        print(p, file=sys.stderr)
    print(f"check_licences: {len(apps)} app and {len(watch)} watch libraries, {len(problems)} problems")
    return 1 if problems else 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
