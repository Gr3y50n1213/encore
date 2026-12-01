#!/usr/bin/env bash
# Screenshots of one form of Encore for the review, with invented data only, into
# showcase/. Run on a booted emulator by .github/workflows/android.yml:
#   bash android/ci/showcase.sh APK_DIR phone|tablet|tv|wear
# phone, tablet and tv run ShowcaseTest on the demo library (ADR android-0015); tv uses
# the tv flavor's debug build. wear installs the watch's debug build, fills it through its
# debug-only DemoActivity (wear/src/debug) and photographs the app and the tile.
set -euo pipefail

apks="$1"
form="$2"
out=showcase
mkdir -p "$out"
log="${RUNNER_TEMP:-/tmp}/showcase-logcat.txt"
trap 'adb logcat -d > "$log" 2>/dev/null || true; grep -E -A 30 "FATAL EXCEPTION|E AndroidRuntime" "$log" | head -n 60 || true' EXIT

adb wait-for-device
for _ in $(seq 1 60); do
  [ "$(adb shell getprop sys.boot_completed | tr -d '\r')" = "1" ] && break
  sleep 2
done

install() { # file name
  local apk
  apk="$(find "$apks" -name "$1" | head -n 1)"
  [ -n "$apk" ] || { echo "no $1 under $apks" >&2; return 1; }
  for _ in 1 2 3; do
    if adb install --no-streaming -r -t "$apk"; then return 0; fi
    sleep 10
  done
  return 1
}

if [ "$form" = wear ]; then
  app=uk.gcartee.encore.debug
  install wear-debug.apk
  adb shell svc power stayon true || true
  adb shell settings put system screen_off_timeout 600000 || true
  shot() { sleep "${2:-3}"; adb exec-out screencap -p > "$out/wear-$1.png"; }
  adb shell am force-stop "$app"
  adb shell input keyevent KEYCODE_WAKEUP
  adb shell am start -W -n "$app/uk.gcartee.encore.wear.DemoActivity"
  # A just-booted watch emulator shows "Starting..." for a long while, and may drop the
  # first start: wait until the demo song is on screen, asking again now and then.
  seen=0
  for attempt in $(seq 1 36); do
    sleep 5
    adb shell uiautomator dump /sdcard/encore-ui.xml > /dev/null 2>&1 || true
    if adb shell cat /sdcard/encore-ui.xml 2>/dev/null | grep -q 'Low Water'; then seen=1; break; fi
    if [ $((attempt % 6)) = 0 ]; then
      adb shell input keyevent KEYCODE_WAKEUP
      adb shell am force-stop "$app"
      adb shell am start -W -n "$app/uk.gcartee.encore.wear.DemoActivity" || true
    fi
  done
  if [ "$seen" != 1 ]; then
    echo "the watch app never showed the demo song" >&2
    adb logcat -d | grep -E -A 20 'FATAL EXCEPTION|E AndroidRuntime' | head -n 60 >&2 || true
  fi
  shot 01-now-playing 3
  size="$(adb shell wm size | grep -oE '[0-9]+x[0-9]+' | tail -n 1)"
  w="${size%x*}"
  h="${size#*x}"
  swipe() { adb shell input swipe $((w / 2)) $((h * $1 / 100)) $((w / 2)) $((h * $2 / 100)) "$3"; }
  swipe 80 15 150
  shot 02-more
  swipe 75 35 600
  shot 03-up-next
  swipe 75 35 600
  shot 04-more-actions
  # The tile, through Wear OS's debugging broadcasts.
  adb shell input keyevent KEYCODE_HOME
  adb shell am broadcast -a com.google.android.wearable.app.DEBUG_SURFACE \
    --es operation add-tile --ecn component "$app/uk.gcartee.encore.wear.MixesTileService"
  sleep 3
  adb shell am broadcast -a com.google.android.wearable.app.DEBUG_SYSUI \
    --es operation show-tile --ei index 0
  # The emulator's first tile shows "Starting..." for a while: wait, then ask again.
  sleep 30
  adb shell am broadcast -a com.google.android.wearable.app.DEBUG_SYSUI     --es operation show-tile --ei index 0
  shot 05-tile 15
  echo "tile log:"; adb logcat -d | grep -E "MixesTile|TileService|TileRenderer|ProtoTiles" | tail -n 15 || true
else
  case "$form" in
    tv) app=uk.gcartee.encore.tv.debug; apk=app-tv-debug.apk; tests=app-tv-debug-androidTest.apk ;;
    *) app=uk.gcartee.encore.debug; apk=app-phone-debug.apk; tests=app-phone-debug-androidTest.apk ;;
  esac
  install "$apk"
  install "$tests"
  adb shell pm grant "$app" android.permission.POST_NOTIFICATIONS || true
  # Not Android's "Viewing full screen" card over Sleep mode.
  adb shell settings put secure immersive_mode_confirmations confirmed || true
  report="${RUNNER_TEMP:-/tmp}/instrument-showcase.txt"
  adb shell am instrument -w -r -e class uk.gcartee.encore.app.ShowcaseTest -e showcase 1 \
    "$app.test/androidx.test.runner.AndroidJUnitRunner" > "$report" || true
  for f in $(adb shell 'ls /data/local/tmp/encore-shot-demo-*.png 2>/dev/null' | tr -d '\r'); do
    adb pull "$f" "$out/$form-$(basename "$f" | sed 's/^encore-shot-demo-//')" > /dev/null
  done
  if ! grep -q '^OK (1 test)' "$report"; then
    grep -E -A 15 'stack=|FAILURES|INSTRUMENTATION' "$report" | head -n 50 >&2
    echo "the showcase test failed" >&2
    exit 1
  fi
fi
ls -l "$out"
