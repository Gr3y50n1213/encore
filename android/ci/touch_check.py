#!/usr/bin/env python3
"""Opens sheets with real input on a booted emulator (device-check.sh, step 1g7).

`adb shell input` goes through Android's own input pipeline, as a finger or a keyboard
does, so the pictures show what a person sees. The Compose tests drive the app without it,
which leaves Android in keyboard focus mode.

Needs the debug build with a profile open (the demo library of step 1g4). Checks:

- "Who's listening?", opened by a tap, upright and sideways, at normal and 200% text:
  its last button, Settings, is reached (after a scroll only where the screen is too
  small) and opens Settings;
- a tap or a long press leaves no focused control behind (no focus ring);
- for comparison, the same sheets opened with keys, with what then has the focus.

Pictures go to <out>/screens/ as api<level>-touch-*.png and api<level>-keys-*.png.
Exit status 1 if a check of a sheet opened by touch fails. The keyboard part only reports.
"""

import re
import subprocess
import sys
import time
import xml.etree.ElementTree as ET

PACKAGE = "uk.gcartee.encore.debug"
ACTIVITY = PACKAGE + "/uk.gcartee.encore.app.MainActivity"
AVATAR = "Profiles and settings"
ALBUM = "Night Greenhouse"  # one of the demo library's albums
KEY_BACK, KEY_TAB, KEY_ENTER, KEY_MENU, KEY_PAUSE = 4, 61, 66, 82, 127

out = sys.argv[1]
failures = []


def adb(*args, timeout=60):
    return subprocess.run(["adb", *args], capture_output=True, timeout=timeout).stdout


def shell(*args):
    return adb("shell", *args).decode("utf-8", "replace").strip()


sdk = shell("getprop", "ro.build.version.sdk")


def shot(name):
    time.sleep(1.5)
    with open(f"{out}/screens/api{sdk}-{name}.png", "wb") as file:
        file.write(adb("exec-out", "screencap", "-p"))
    print(f"picture: api{sdk}-{name}.png")


def dump():
    """The view tree of the front window."""
    for _ in range(8):
        shell("rm", "-f", "/sdcard/touch.xml")
        shell("uiautomator", "dump", "/sdcard/touch.xml")
        data = adb("exec-out", "cat", "/sdcard/touch.xml")
        if b"<hierarchy" in data:
            return ET.fromstring(data[data.index(b"<?xml") if b"<?xml" in data else 0:])
        time.sleep(2)
    raise RuntimeError("uiautomator gave no view tree")


def words(node):
    """A node's own words and those inside it."""
    found = []
    for each in node.iter("node"):
        for key in ("text", "content-desc"):
            if each.get(key):
                found.append(each.get(key))
    return found


def bounds(node):
    return tuple(int(v) for v in re.findall(r"-?\d+", node.get("bounds", "[0,0][0,0]")))


def find(tree, label):
    for node in tree.iter("node"):
        if label in (node.get("text"), node.get("content-desc")):
            return node
    return None


def wait_for(label, seconds=20):
    until = time.time() + seconds
    while True:
        tree = dump()
        node = find(tree, label)
        if node is not None or time.time() > until:
            return tree, node
        time.sleep(1)


def tap(node):
    left, top, right, bottom = bounds(node)
    shell("input", "tap", str((left + right) // 2), str((top + bottom) // 2))
    time.sleep(1.5)


def hold(node):
    left, top, right, bottom = bounds(node)
    x, y = str((left + right) // 2), str((top + bottom) // 2)
    shell("input", "swipe", x, y, x, y, "900")
    time.sleep(1.5)


def key(code):
    shell("input", "keyevent", str(code))
    time.sleep(0.4)


def screen():
    """The display as it is turned now, in pixels, and pixels per dp."""
    found = re.search(r"cur=(\d+)x(\d+)", shell("dumpsys", "window", "displays"))
    densities = re.findall(r"density: (\d+)", shell("wm", "density"))
    return int(found.group(1)), int(found.group(2)), int(densities[-1]) / 160


def focused(tree):
    """Controls with the focus: smaller than half the screen, so not the app's own view."""
    width, height, _ = screen()
    found = []
    for node in tree.iter("node"):
        if node.get("focused") != "true" or node.get("package") != PACKAGE:
            continue
        left, top, right, bottom = bounds(node)
        if (right - left) * (bottom - top) < width * height / 2:
            found.append((words(node), node.get("bounds")))
    return found


def fresh():
    shell("am", "force-stop", PACKAGE)
    shell("am", "start", "-W", "-n", ACTIVITY)
    time.sleep(3)


def check(ok, what):
    print(("ok: " if ok else "FAILED: ") + what)
    if not ok:
        failures.append(what)


def settings_button(tree):
    """The Settings pill, if it is whole and clear of the foot of the screen."""
    _, height, dp = screen()
    parents = {child: parent for parent in tree.iter() for child in parent}
    for node in tree.iter("node"):
        if node.get("text") != "Settings":
            continue
        button = node
        while button.get("clickable") != "true" and parents.get(button) is not None and parents[button].tag == "node":
            button = parents[button]
        left, top, right, bottom = bounds(button)
        margin = 20 if height > screen()[0] else 8
        limit = height - margin * dp
        # A button cut by the end of the sheet's scrolling part reaches its edge; whole,
        # it ends above it by the sheet's own space.
        above = parents.get(button)
        while above is not None and above.tag == "node":
            if above.get("scrollable") == "true":
                limit = min(limit, bounds(above)[3] - 4 * dp)
                break
            above = parents.get(above)
        if bottom - top >= 44 * dp and bottom <= limit:
            return button
    return None


def profile_sheet(name, turned, scale, may_scroll):
    shell("settings", "put", "system", "user_rotation", str(turned))
    shell("settings", "put", "system", "font_scale", scale)
    time.sleep(3)
    fresh()
    width, height, _ = screen()
    resized = False
    if name.startswith("sideways") and width < height:
        # The API 28 emulator ignores the rotation setting: give the display the sideways
        # size instead, which the app meets the same way.
        shell("wm", "size", f"{height}x{width}")
        resized = True
        time.sleep(3)
        fresh()
    try:
        open_settings_from_the_sheet(name, may_scroll)
    finally:
        if resized:
            shell("wm", "size", "reset")
            time.sleep(3)


def open_settings_from_the_sheet(name, may_scroll):
    width, height, _ = screen()
    check((width > height) == name.startswith("sideways"), f"{name}: the screen is {width} by {height}")
    _, avatar = wait_for(AVATAR)
    if avatar is None:
        check(False, f"{name}: the profile picture is not on Home")
        return
    tap(avatar)
    tree, title = wait_for("Who's listening?")
    check(title is not None, f"{name}: a tap opens Who's listening?")
    shot(f"touch-profile-{name}")
    check(not focused(tree), f"{name}: nothing has the focus after a tap {focused(tree)}")
    button = settings_button(tree)
    swipes = 0
    width, height, _ = screen()
    while button is None and swipes < 5:
        shell("input", "swipe", str(width // 2), str(height * 8 // 10), str(width // 2), str(height * 3 // 10), "300")
        time.sleep(1.5)
        swipes += 1
        tree = dump()
        button = settings_button(tree)
    if swipes:
        shot(f"touch-profile-{name}-scrolled")
    check(button is not None, f"{name}: Settings is whole on the screen ({swipes} swipes)")
    if not may_scroll:
        check(swipes == 0, f"{name}: Settings shows without a scroll")
    if button is not None:
        tap(button)
        # The page's Back button: its rows can all be below the fold (sideways, 200% text).
        tree, back = wait_for("Back")
        check(back is not None and find(tree, "Who's listening?") is None, f"{name}: a tap on Settings opens Settings")
        shot(f"touch-settings-{name}")


def album_menu():
    fresh()
    _, library = wait_for("Library")
    if library is None:
        check(False, "album menu: no Library tab")
        return
    tap(library)
    _, album = wait_for(ALBUM)
    if album is None:
        check(False, f"album menu: {ALBUM} is not in Library")
        return
    hold(album)
    tree, item = wait_for("Play next")
    check(item is not None, "a long press opens the album's menu")
    shot("touch-album-menu")
    check(not focused(tree), f"nothing has the focus after a long press {focused(tree)}")
    key(KEY_BACK)


def tab_to(label, presses=60):
    """Presses Tab until the control with [label] has the focus."""
    for _ in range(presses):
        key(KEY_TAB)
        now = focused(dump())
        if any(label in said for said, _ in now):
            return True
    return False


def by_keys(name, label, tab, opener, expect):
    """The same sheet reached and opened with keys; reports only."""
    fresh()
    if tab:
        _, node = wait_for(tab)
        if node is not None:
            tap(node)
    wait_for(label)
    if not tab_to(label):
        print(f"note: keys never reached {label}")
        return
    key(opener)
    tree, item = wait_for(expect)
    print(f"note: {name} by keys opened: {item is not None}; focus: {focused(tree)}")
    shot(f"keys-{name}")


shell("mkdir", "-p", "/data/local/tmp")
subprocess.run(["mkdir", "-p", f"{out}/screens"], check=False)
try:
    shell("input", "keyevent", str(KEY_PAUSE))
    shell("settings", "put", "system", "accelerometer_rotation", "0")
    # Which way is upright differs: a tablet's natural way is sideways.
    shell("settings", "put", "system", "user_rotation", "0")
    time.sleep(2)
    natural_upright = screen()[1] > screen()[0]
    upright, sideways = (0, 1) if natural_upright else (1, 0)
    profile_sheet("upright", upright, "1.0", may_scroll=False)
    profile_sheet("upright-large-text", upright, "2.0", may_scroll=True)
    profile_sheet("sideways", sideways, "1.0", may_scroll=True)
    profile_sheet("sideways-large-text", sideways, "2.0", may_scroll=True)
    shell("settings", "put", "system", "user_rotation", str(upright))
    shell("settings", "put", "system", "font_scale", "1.0")
    time.sleep(3)
    album_menu()
    by_keys("profile", AVATAR, None, KEY_ENTER, "Who's listening?")
    by_keys("album-menu", ALBUM, "Library", KEY_MENU, "Play next")
except Exception as error:  # say why, and still put the device back
    check(False, f"the check stopped: {error!r}")
finally:
    shell("settings", "put", "system", "font_scale", "1.0")
    shell("settings", "put", "system", "user_rotation", "0")
    shell("settings", "put", "system", "accelerometer_rotation", "1")
    shell("am", "force-stop", PACKAGE)

print(f"{len(failures)} failed")
sys.exit(1 if failures else 0)
