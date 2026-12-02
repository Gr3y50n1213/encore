#!/usr/bin/env bash
# Runs on a booted emulator or an attached device (CI's emulator job). Takes the APK
# folder from the `check` job:
#   1. the instrumented tests (HelloScreenTest) on the debug build;
#   2. the release build (R8-shrunk, debug-signed): it starts, stays up, and its first
#      screen shows the core's sentence, read from the view tree;
#   3. screenshots of both, light and dark, into device-check/ for the review.
# Nothing here needs a network.
set -euo pipefail

apks="${1:?usage: device-check.sh <apk folder>}"
out=device-check
mkdir -p "$out"
debug="$(find "$apks" -name app-phone-debug.apk | head -n 1)"
tests="$(find "$apks" -name app-phone-debug-androidTest.apk | head -n 1)"
release="$(find "$apks" -name app-phone-release.apk | head -n 1)"
test -n "$debug" && test -n "$tests" && test -n "$release"

# On any failure, keep the device log and print the crash, so the job says why.
on_exit() {
  status=$?
  if [ "$status" -ne 0 ]; then
    adb logcat -d > "$out/logcat.txt" 2>/dev/null || true
    echo "---- crash, from logcat ----" >&2
    grep -E -A 40 'FATAL EXCEPTION|Fatal signal|E AndroidRuntime' "$out/logcat.txt" | head -n 120 >&2 || true
  fi
  exit "$status"
}
trap on_exit EXIT

adb wait-for-device
# A system app on a busy emulator (the launcher, Google Play services) now and then stops
# answering, and Android puts an "isn't responding" dialog over everything: the touch check
# then finds nothing (1 December 2026, API 36 tablet, twice). Such dialogs are hidden. A crash
# of the app itself still shows in the log, which is checked below.
adb shell settings put global hide_error_dialogs 1 || true
sdk="$(adb shell getprop ro.build.version.sdk | tr -d '\r')"
abi="$(adb shell getprop ro.product.cpu.abi | tr -d '\r')"
page="$(adb shell getconf PAGE_SIZE | tr -d '\r' || echo unknown)"
echo "device: API $sdk, $abi, page size $page" | tee "$out/device.txt"
# Room for the player's event log (debug builds log every player event) in the review.
adb logcat -G 16M || true
adb logcat -c || true

shot() { # name
  sleep 2
  adb exec-out screencap -p > "$out/$1.png"
}

# An emulator can report "booted" while its package service is still settling: wait for
# the package service to answer, then retry an install a few times. (First seen on API 37,
# whose installs failed with "Failure calling service package: Broken pipe" because the
# system kept restarting: a wrongly made virtual device, see .github/workflows/android.yml.)
wait_for_packages() {
  ready=0
  for _ in $(seq 1 60); do
    if [ "$(adb shell getprop sys.boot_completed | tr -d '\r')" = "1" ] && adb shell pm path android >/dev/null 2>&1; then
      # The user's credential-encrypted storage must be unlocked too: on API 37 the first
      # test hit "SharedPreferences in credential encrypted storage are not available until
      # after user (id 0) is unlocked" (run 43076243663). Older images don't report the
      # state this way (API 28 never matched, run 43082455400), so after 30 s of a ready
      # package service, go on.
      if adb shell dumpsys activity users 2>/dev/null | grep -q RUNNING_UNLOCKED; then return 0; fi
      ready=$((ready + 1))
      if [ "$ready" -ge 15 ]; then
        echo "the user's unlock state isn't reported here; going on" >&2
        return 0
      fi
    fi
    sleep 2
  done
  echo "the package service never answered" >&2
  return 1
}
# After a first failure the APK is copied over first and installed from there
# (--no-streaming), in case it is the streaming that broke.
install() { # apk
  for attempt in 1 2 3; do
    wait_for_packages
    if [ "$attempt" = 1 ]; then
      if adb install -r -t "$1"; then return 0; fi
    else
      if adb install --no-streaming -r -t "$1"; then return 0; fi
    fi
    echo "install of $1 failed (attempt $attempt), retrying" >&2
    sleep 10
  done
  return 1
}

echo "== 1. Instrumented tests (debug)"
install "$debug"
install "$tests"
runner=uk.gcartee.encore.debug.test/androidx.test.runner.AndroidJUnitRunner
signin=uk.gcartee.encore.app.SignInAndBrowseTest
offline=uk.gcartee.encore.app.OfflineAndCarTest
playback=uk.gcartee.encore.app.PlaybackFlowTest
sleep_sheet=uk.gcartee.encore.app.SleepTimerSheetTest
widget=uk.gcartee.encore.app.NowPlayingWidgetTest
lock_page=uk.gcartee.encore.app.LockScreenWidgetsPageTest # Phase 9 (WP8)
collections=uk.gcartee.encore.app.CollectionWidgetsTest # Phase 9 (WP7)
gallery=uk.gcartee.encore.app.WidgetGalleryTest # widgets redesign, 11 November 2026
audio_page=uk.gcartee.encore.app.AudioSettingsPageTest # ADR android-0011
library_pages=uk.gcartee.encore.app.LibraryFeaturesTest
demo=uk.gcartee.encore.app.DemoAndRecapTest # the demo library; it makes a profile of its own
large=uk.gcartee.encore.app.LargeScreenTest # boards 29 and 43: keyboard, mouse, drops
bigtext=uk.gcartee.encore.app.LargeTextRtlTest # plan section 24: 200% text and right to left together
desk=uk.gcartee.encore.app.DesktopWindowTest # ADR android-0019: window sizes, keyboard, mouse
# First on a fresh install (no profile yet), everything but the replay tests.
adb shell am instrument -w -r -e notClass "$signin,$offline,$playback,$sleep_sheet,$widget,$lock_page,$collections,$gallery,$audio_page,$library_pages,$demo,$large,$bigtext,$desk" "$runner" | tee "$out/instrument.txt"
# The recap cards' fingerprints and contact sheets (RecapSnapshotTest), kept either way.
mkdir -p "$out/recap"
adb exec-out run-as uk.gcartee.encore.debug cat files/recap-snapshots.txt > "$out/recap/recap-snapshots.txt" 2>/dev/null || true
for f in $(adb shell run-as uk.gcartee.encore.debug ls files 2>/dev/null | tr -d '\r' | grep '^sheet-.*png$' || true); do
  adb exec-out run-as uk.gcartee.encore.debug cat "files/$f" > "$out/recap/$f" || true
done
# Judged at the end, so one failure here doesn't hide the later tests' results.
first_ok=0
grep -q '^OK (' "$out/instrument.txt" && first_ok=1
# Phase 9 (WP6, WP7): each in a process of its own, so "a widget update never starts the
# core" is checked.
adb shell am instrument -w -r -e class "$widget" "$runner" | tee "$out/instrument-widget.txt"
grep -q '^OK (' "$out/instrument-widget.txt" || { echo "the widget test failed" >&2; exit 1; }
adb shell am instrument -w -r -e class "$collections" "$runner" | tee "$out/instrument-collections.txt"
grep -q '^OK (' "$out/instrument-collections.txt" || { echo "the Mixes and Recently played widget test failed" >&2; exit 1; }
# Widgets redesign: every widget at every size it may be placed, hosted for real. Nothing may be
# cropped, buttons are 48 dp, corners are the system's; pages of screenshots for the review.
# The screenshots are kept even when it fails (they are what shows why).
echo "== 1a. The widget gallery"
adb shell am instrument -w -r -e class "$gallery" "$runner" | tee "$out/instrument-gallery.txt" || true
mkdir -p "$out/screens"
for f in $(adb shell 'ls /data/local/tmp/encore-shot-widgets-*.png 2>/dev/null' | tr -d '\r'); do
  adb pull "$f" "$out/screens/api$sdk-$(basename "$f" | sed 's/^encore-shot-//')" > /dev/null || true
done
adb shell 'rm -f /data/local/tmp/encore-shot-widgets-*.png' || true
# Judged after the other tests have run, so one bad widget size doesn't hide their results.
gallery_ok=0
grep -q '^OK (' "$out/instrument-gallery.txt" && gallery_ok=1

echo "== 1b. Sign in to the Jellyfin replay, browse, play"
# The owner's anonymized recording, served on this host and reached from the device
# through adb reverse (tools/ci/replay_jellyfin.py).
rm -f "$out/replay-url.txt"
python3 -I -B tools/ci/replay_jellyfin.py tools/fixtures/jellyfin/recorded.json "$out/replay-url.txt" &
replay_pid=$!
for _ in $(seq 1 100); do [ -s "$out/replay-url.txt" ] && break; sleep 0.1; done
replay="$(cat "$out/replay-url.txt")"
port="${replay##*:}"
adb reverse "tcp:$port" "tcp:$port"
adb shell am instrument -w -r -e class "$signin" -e replayUrl "$replay" "$runner" | tee "$out/instrument-signin.txt"
echo "== 1c. Phase 8: download an album, play it with no network, browse it as a car"
# Signed in by 1b; the replay serves made-up audio. The test turns the network back on.
adb shell am instrument -w -r -e class "$offline" -e replayUrl "$replay" "$runner" | tee "$out/instrument-offline.txt"
adb shell svc wifi enable || true
adb shell svc data enable || true
echo "== 1d. A song that ends plays the next one, which was already loaded"
adb shell am instrument -w -r -e class "$playback" -e replayUrl "$replay" "$runner" | tee "$out/instrument-playback.txt"
echo "== 1e. Phase 9: the sleep timer sheet (set, cancel, Undo)"
adb shell am instrument -w -r -e class "$sleep_sheet" -e replayUrl "$replay" "$runner" | tee "$out/instrument-sleep-sheet.txt"
echo "== 1f. Phase 9 (WP6): the Now Playing widget's buttons with no activity open"
adb shell am instrument -w -r -e class "$widget" -e replayUrl "$replay" "$runner" | tee "$out/instrument-widget-play.txt"
echo "== 1f2. Phase 9 (WP7): a Mixes widget tile starts a mix with no activity open"
adb shell am instrument -w -r -e class "$collections" -e replayUrl "$replay" "$runner" | tee "$out/instrument-collections-play.txt"
echo "== 1g. Phase 9 (WP8): Settings > Lock screen and widgets"
adb shell am instrument -w -r -e class "$lock_page" -e replayUrl "$replay" "$runner" | tee "$out/instrument-lock-page.txt"
echo "== 1g2. ADR android-0011: Settings > Playback and quality, crossfade and the equalizer"
adb shell am instrument -w -r -e class "$audio_page" -e replayUrl "$replay" "$runner" | tee "$out/instrument-audio-page.txt"
echo "== 1g3. Liked Songs, Genres, Smart shuffle and reordering a playlist"
adb shell am instrument -w -r -e class "$library_pages" -e replayUrl "$replay" "$runner" | tee "$out/instrument-library-pages.txt"
echo "== 1g3b. Boards 29 and 43: keyboard, right click, drops"
adb shell am instrument -w -r -e class "$large" -e replayUrl "$replay" "$runner" | tee "$out/instrument-large.txt"
echo "== 1g4. The demo library, recap snippets, card position, Recap off and its widget"
adb shell am instrument -w -r -e class "$demo" "$runner" | tee "$out/instrument-demo.txt"
echo "== 1g5. 200% text and right to left on the main screens (the demo library from 1g4)"
adb shell settings put system font_scale 2.0
sleep 3
adb shell am instrument -w -r -e class "$bigtext" -e largeTextRtl true "$runner" | tee "$out/instrument-large-rtl.txt" || true
adb shell settings put system font_scale 1.0 || true
sleep 3
echo "== 1g6. Desktop windows: sizes, keyboard, mouse (the demo library)"
adb shell am instrument -w -r -e class "$desk" "$runner" | tee "$out/instrument-desktop.txt" || true
# The test puts the display back; again here in case it was cut off.
adb shell wm size reset || true
adb shell wm density reset || true
sleep 3
echo "== 1g7. Sheets opened by real touches and by keys (the demo library)"
# Best effort until judged below: android/ci/touch_check.py says what it saw.
touch_ok=0
if python3 -I -B android/ci/touch_check.py "$out" 2>&1 | tee "$out/touch-check.txt"; then touch_ok=1; fi
echo "== 1h. Phase 9 (WP8): the Start a mix tile, added and clicked from the shell"
# Best effort, never fails the job: not every emulator image has the statusbar service's
# add-tile and click-tile commands. A tap should start playback headlessly (the service
# opens the last active profile), which shows as a playing media session. The result,
# or why nothing could be checked, goes to tile.txt for the review.
tile=uk.gcartee.encore.debug/uk.gcartee.encore.app.tile.StartMixTileService
{
  adb shell am force-stop uk.gcartee.encore.debug || true
  echo "add-tile:";   adb shell cmd statusbar add-tile "$tile" 2>&1 || echo "(add-tile not available)"
  sleep 2
  echo "click-tile:"; adb shell cmd statusbar click-tile "$tile" 2>&1 || echo "(click-tile not available)"
  sleep 8
  echo "media sessions (state=3 playing, 6 buffering):"
  adb shell dumpsys media_session 2>&1 | grep -E 'package=uk.gcartee.encore|state=PlaybackState' | head -n 12 || true
  if adb shell dumpsys media_session 2>&1 | grep -A 12 'package=uk.gcartee.encore' | grep -Eq 'state=(3|6)'; then
    echo "RESULT: the tile started playback"
  else
    echo "RESULT: playback not seen (the emulator may not support tile clicks; not a failure)"
  fi
  adb shell cmd statusbar remove-tile "$tile" 2>&1 || true
} 2>&1 | tee "$out/tile.txt" || true
adb shell input keyevent KEYCODE_MEDIA_PAUSE || true
# The player's story for the review: the app's decisions and Media3's events.
adb logcat -d -s CorePlayback:V EncorePlayer:V Crossfade:V > "$out/logcat-playback.txt" 2>/dev/null || true
adb reverse --remove "tcp:$port" || true
kill "$replay_pid" || true
# The screens the test photographed, for the review.
mkdir -p "$out/screens"
for f in $(adb shell 'ls /data/local/tmp/encore-shot-*.png 2>/dev/null' | tr -d '\r'); do
  adb pull "$f" "$out/screens/api$sdk-$(basename "$f" | sed 's/^encore-shot-//')" > /dev/null || true
done
adb shell 'rm -f /data/local/tmp/encore-shot-*.png' || true
grep -q '^OK (1 test)' "$out/instrument-signin.txt" || { echo "the sign-in test failed" >&2; exit 1; }
grep -q '^OK (1 test)' "$out/instrument-offline.txt" || { echo "the offline and car test failed" >&2; exit 1; }
grep -q '^OK (' "$out/instrument-playback.txt" || { echo "the playback flow test failed" >&2; exit 1; }
grep -q '^OK (' "$out/instrument-sleep-sheet.txt" || { echo "the sleep timer sheet test failed" >&2; exit 1; }
grep -q '^OK (' "$out/instrument-widget-play.txt" || { echo "the widget play test failed" >&2; exit 1; }
grep -q '^OK (' "$out/instrument-collections-play.txt" || { echo "the Mixes widget play test failed" >&2; exit 1; }
grep -q '^OK (' "$out/instrument-lock-page.txt" || { echo "the Lock screen and widgets page test failed" >&2; exit 1; }
grep -q '^OK (' "$out/instrument-audio-page.txt" || { echo "the crossfade and equalizer settings test failed" >&2; exit 1; }
grep -q '^OK (' "$out/instrument-library-pages.txt" || { echo "the library pages test failed" >&2; exit 1; }
grep -q '^OK (' "$out/instrument-large.txt" || { echo "the large screen test failed" >&2; exit 1; }
grep -q '^OK (' "$out/instrument-demo.txt" || { echo "the demo library and recap test failed" >&2; exit 1; }
grep -q '^OK (1 test)' "$out/instrument-large-rtl.txt" || { echo "the 200% text and right to left check failed" >&2; exit 1; }
grep -q '^OK (' "$out/instrument-desktop.txt" || { echo "the desktop window test failed" >&2; exit 1; }
[ "$first_ok" = 1 ] || { echo "instrumented tests failed (instrument.txt)" >&2; exit 1; }
[ "$touch_ok" = 1 ] || { echo "the touch check of the sheets failed (touch-check.txt)" >&2; exit 1; }
[ "$gallery_ok" = 1 ] || { echo "the widget gallery found problems (instrument-gallery.txt)" >&2; exit 1; }
# The release build below must start fresh again, on Welcome.
adb uninstall uk.gcartee.encore.debug > /dev/null || true

echo "== 2. Release build"
install "$release"
adb shell am start -W -n uk.gcartee.encore/uk.gcartee.encore.app.MainActivity | tee "$out/start.txt"
sleep 4
pid="$(adb shell pidof uk.gcartee.encore | tr -d '\r' || true)"
if [ -z "$pid" ]; then
  adb logcat -d > "$out/logcat.txt"
  echo "the release build is not running after start" >&2
  grep -A 20 'FATAL EXCEPTION' "$out/logcat.txt" >&2 || true
  exit 1
fi
# uiautomator can answer "null root node" while the first frame is still drawing (seen
# once on API 28, 9 November 2026): try again for a few seconds.
for try in 1 2 3 4 5; do
  adb shell rm -f /sdcard/ui.xml
  adb shell uiautomator dump /sdcard/ui.xml > /dev/null || true
  if adb shell cat /sdcard/ui.xml > "$out/ui-release.xml" 2> /dev/null && grep -q '<hierarchy' "$out/ui-release.xml"; then break; fi
  echo "uiautomator gave no view tree (try $try); trying again"
  sleep 2
done
# A fresh install opens on Welcome (board 22), whose name comes from the core's
# app_name(), the one brand constant (core/encore-core/src/brand.rs).
name="$(sed -nE 's/^pub const APP_NAME: &str = "([^"]+)";/\1/p' core/encore-core/src/brand.rs)"
test -n "$name"
grep -Fq "text=\"$name\"" "$out/ui-release.xml" \
  || { echo "the core's name ($name) is not on the release build's first screen" >&2; exit 1; }
grep -Fq 'text="Get started"' "$out/ui-release.xml" \
  || { echo "Welcome's Get started is not on screen" >&2; exit 1; }
# A tap on empty space puts Android in touch mode, as for a person: the tests' key presses
# would otherwise leave a keyboard focus ring in these two pictures.
adb shell input tap 5 300 || true
shot "release-light-api$sdk"

echo "== 3. Dark theme"
adb shell cmd uimode night yes || true
shot "release-dark-api$sdk"
adb shell cmd uimode night no || true

adb logcat -d > "$out/logcat.txt"
# Only the app's own crashes count (as in showcase.sh). A new emulator image's Google Play
# services now and then falls over on its own, which says nothing about the app. (No
# `grep -q` at the end of the pipe: with pipefail it would hide a match.)
ours="$(grep -A 3 'FATAL EXCEPTION' "$out/logcat.txt" | grep 'Process: uk\.gcartee\.encore' || true)"
if [ -n "$ours" ]; then
  grep -A 20 'FATAL EXCEPTION' "$out/logcat.txt" >&2
  exit 1
fi
echo "device-check: passed on API $sdk ($abi)"

# Pictures of real desktop windows (their title bar over the app), for the review, on the
# tablet only. Best effort, after everything is judged: it needs Android's freeform
# windows, which take a restart to switch on.
# A tablet by its screen: the shorter side is at least 1500 pixels (the emulator doesn't
# call itself one in ro.build.characteristics).
read -r wide high <<< "$(adb shell wm size | grep -oE '[0-9]+x[0-9]+' | head -n 1 | tr x ' ')"
short=$((wide < high ? wide : high))
if [ "${short:-0}" -ge 1500 ]; then
  echo "== 4. Desktop windows on the tablet (best effort)"
  (
    set +e
    adb shell settings put global enable_freeform_support 1
    adb shell settings put global force_desktop_mode_on_external_displays 1
    adb reboot
    adb wait-for-device
    wait_for_packages
    sleep 20
    adb shell input keyevent KEYCODE_WAKEUP
    adb shell wm dismiss-keyguard
    install "$debug"
    app=uk.gcartee.encore.debug
    # The demo library, made by one of the desktop tests, which also leaves it open.
    adb shell am instrument -w -r -e class "$desk#askingForAnotherWindowKeepsOneAndItsMusic" "$app.test/androidx.test.runner.AndroidJUnitRunner"
    adb shell am force-stop "$app"
    adb shell am start -W --windowingMode 5 -n "$app/uk.gcartee.encore.app.MainActivity"
    sleep 6
    shot "desk-window-light-api$sdk"
    task="$(adb shell am stack list | tr -d '\r' | grep -E "taskId=[0-9]+: $app/" | sed -E 's/.*taskId=([0-9]+).*/\1/' | head -n 1)"
    echo "task: $task"
    if [ -n "$task" ]; then
      adb shell am task resize "$task" 100 100 900 1100
      sleep 4
      shot "desk-window-narrow-api$sdk"
      adb shell am task resize "$task" 60 60 2400 1400
      sleep 4
      shot "desk-window-wide-api$sdk"
    fi
    adb shell cmd uimode night yes
    sleep 3
    shot "desk-window-dark-api$sdk"
    adb shell cmd uimode night no
    sleep 3
    shot "desk-window-light-again-api$sdk"
    # What the system was told about the title bar.
    adb shell dumpsys activity activities | grep -iE "appearance|taskDescription" | head -n 20
    adb shell dumpsys window windows | grep -E -B 2 -A 12 "Window\{.*$app" | grep -E "mWindowingMode|windowingMode|captionBar|mBounds|Frames" | head -n 40
  ) 2>&1 | tee "$out/desktop-window.txt" || true
fi
