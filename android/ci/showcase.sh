#!/usr/bin/env bash
# Screenshots of one form of Encore for the review, with invented data only, into
# showcase/. Run on a booted emulator by .github/workflows/android.yml:
#   bash android/ci/showcase.sh APK_DIR phone|tablet|tv|wear|wear-small
# phone, tablet and tv run ShowcaseTest on the demo library (ADR android-0015); tv uses
# the tv flavor's debug build. wear (a large round watch) and wear-small (a small one)
# install the watch's debug build, fill it through its debug-only DemoActivity
# (wear/src/debug) and photograph every screen of the app (also with reduced motion and
# with large text), the tile, and a preview of what the complication hands a watch face.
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

# --- The watch ---

# A picture, after $2 seconds (default 1).
wear_shot() {
  sleep "${2:-1}"
  adb exec-out screencap -p > "$out/$form-$1.png"
}

# 1 draws the app as it moves (the wave, a scrolling name); 0 is the watch's reduced motion.
motion() {
  local s
  for s in window_animation_scale transition_animation_scale animator_duration_scale; do
    adb shell settings put global "$s" "$1"
  done
}

text_size() {
  adb shell settings put system font_scale "$1"
  sleep 3
}

# A screen of the debug build's DemoActivity, in a fresh process.
scene() {
  adb shell input keyevent KEYCODE_WAKEUP
  adb shell am force-stop "$app"
  adb shell am start -W -n "$app/uk.gcartee.encore.wear.DemoActivity" --es scene "$1" > /dev/null
  sleep 4
}

# A swipe up or down the middle: from and to, as percentages of the height, and its time.
swipe() {
  adb shell input swipe $((w / 2)) $((h * $1 / 100)) $((w / 2)) $((h * $2 / 100)) "$3"
  sleep 1.5
}

# "x y", the middle of the first element with exactly this text (needs reduced motion, so
# that the screen goes idle).
middle_of() {
  adb shell uiautomator dump /sdcard/encore-ui.xml > /dev/null 2>&1 || true
  adb shell cat /sdcard/encore-ui.xml 2>/dev/null | tr '>' '\n' | grep -F "text=\"$1\"" | head -n 1 |
    grep -oE 'bounds="\[[0-9]+,[0-9]+\]\[[0-9]+,[0-9]+\]"' | grep -oE '[0-9]+' | paste -sd' ' - |
    awk '{ print int(($1 + $3) / 2), int(($2 + $4) / 2) }' || true
}

# Wear OS's debugging broadcasts for tiles.
surface() { # operation, tile service
  adb shell am broadcast -a com.google.android.wearable.app.DEBUG_SURFACE \
    --es operation "$1" --ecn component "$app/uk.gcartee.encore.wear.$2" || true
}

show_tile() {
  adb shell am broadcast -a com.google.android.wearable.app.DEBUG_SYSUI --es operation show-tile --ei index 0 || true
}

# Whether Encore's tile (its title) is what the screen shows.
tile_shows() {
  adb shell uiautomator dump /sdcard/encore-ui.xml > /dev/null 2>&1 || true
  local found
  found="$(adb shell cat /sdcard/encore-ui.xml 2>/dev/null | grep -c 'text="Encore"' || true)"
  [ "${found:-0}" != 0 ]
}

tile() { # scene, tile service, picture's name, seconds to wait: a tile added afresh
  scene "$1"
  adb shell input keyevent KEYCODE_HOME
  surface add-tile "$2"
  sleep 3
  show_tile
  # The emulator's first tile shows "Starting..." for a while: wait, then ask again.
  sleep "$4"
  # A change of text size can leave a system tile in front: ask until Encore's shows,
  # adding it once more half way.
  local try shown=no
  for try in 1 2 3 4; do
    show_tile
    sleep 8
    if tile_shows; then shown=yes; break; fi
    if [ "$try" = 2 ]; then
      adb shell input keyevent KEYCODE_HOME
      surface remove-tile "$2"
      sleep 2
      surface add-tile "$2"
      sleep 3
    fi
  done
  echo "tile $3: Encore's title seen: $shown (after $try)"
  wear_shot "$3"
  surface remove-tile "$2"
  adb shell input keyevent KEYCODE_HOME
  sleep 2
}

watch_pictures() {
  install wear-debug.apk
  adb shell svc power stayon true || true
  adb shell settings put system screen_off_timeout 600000 || true
  size="$(adb shell wm size | grep -oE '[0-9]+x[0-9]+' | tail -n 1)"
  w="${size%x*}"
  h="${size#*x}"

  # A just-booted watch emulator shows "Starting..." for a long while, and may drop the
  # first start: wait until the demo song is on screen, asking again now and then.
  motion 0
  scene now
  seen=0
  for attempt in $(seq 1 36); do
    sleep 5
    adb shell uiautomator dump /sdcard/encore-ui.xml > /dev/null 2>&1 || true
    if adb shell cat /sdcard/encore-ui.xml 2>/dev/null | grep -q 'Low Water'; then seen=1; break; fi
    if [ $((attempt % 6)) = 0 ]; then scene now; fi
  done
  if [ "$seen" != 1 ]; then
    echo "the watch app never showed the demo song" >&2
    exit 1
  fi
  adb logcat -c || true

  # Now Playing, moving.
  motion 1
  scene now; wear_shot 01-now-playing
  scene paused; wear_shot 02-paused
  scene long; wear_shot 03-long-names-moving
  scene locked; wear_shot 07-locked
  swipe 80 15 150; wear_shot 15-more-locked
  scene volume; wear_shot 08-volume 2
  scene notice; wear_shot 09-sentence-from-phone 2
  # Swipe up: Like, Up next, Play on, keeping songs, the mixes.
  scene now
  swipe 80 15 150; wear_shot 10-more
  swipe 75 30 600; wear_shot 11-more-up-next
  swipe 75 30 600; wear_shot 12-more-keep
  swipe 75 30 600; wear_shot 13-more-on-this-watch
  swipe 80 15 200; swipe 80 15 200; wear_shot 14-more-mixes
  # Reduced motion: names end in "..." and the ring stays flat.
  motion 0
  scene long; wear_shot 04-long-names
  scene intl; wear_shot 05-other-scripts
  scene rtl; wear_shot 06-right-to-left

  motion 1
  scene empty-bare; wear_shot 16-open-on-phone
  scene never-kept; wear_shot 17-open-on-phone-with-kept-songs
  scene empty; wear_shot 18-nothing-playing
  swipe 80 25 400; wear_shot 19-nothing-playing-mixes
  scene playon; wear_shot 20-play-on
  swipe 75 30 600; wear_shot 21-play-on-more
  swipe 80 15 200; swipe 80 15 200; wear_shot 22-play-on-end
  scene playon-search; wear_shot 23-play-on-looking
  scene playon-locked; wear_shot 24-play-on-locked

  # The songs kept on the watch.
  motion 0
  scene kept; wear_shot 25-kept
  swipe 75 30 600; wear_shot 26-kept-more
  swipe 80 15 200; swipe 80 15 200; wear_shot 27-kept-end
  scene kept
  read -r x y <<< "$(middle_of 'Low Water')" || true
  adb shell input tap "${x:-$((w / 2))}" "${y:-$((h * 55 / 100))}"
  wear_shot 28-kept-headphones 2
  scene kept
  read -r x y <<< "$(middle_of 'Low Water')" || true
  x="${x:-$((w / 2))}"
  y="${y:-$((h * 55 / 100))}"
  adb shell input swipe "$x" "$y" "$x" "$y" 900
  wear_shot 29-kept-remove-one 2
  scene kept-empty; wear_shot 30-kept-empty
  scene kept-locked; wear_shot 31-kept-locked
  motion 1
  scene player; wear_shot 32-kept-player
  scene player-paused; wear_shot 33-kept-player-paused
  scene player-locked; wear_shot 34-kept-player-locked
  scene complication; wear_shot 35-complication-preview

  # The same with the watch's largest text.
  text_size 1.24
  scene now; wear_shot large-01-now-playing
  scene locked; wear_shot large-02-locked
  scene now
  swipe 80 15 150; wear_shot large-03-more
  swipe 75 30 600; swipe 75 30 600; wear_shot large-04-more-keep
  scene empty-bare; wear_shot large-05-open-on-phone
  scene playon; wear_shot large-06-play-on
  scene kept; wear_shot large-07-kept
  scene player; wear_shot large-08-kept-player
  motion 0
  scene long; wear_shot large-09-long-names
  motion 1
  text_size 1.0

  # The tile: with mixes, with none, locked, and with large text.
  tile now MixesTileService 36-tile 30
  tile tile-empty MixesTileService 37-tile-empty 10
  tile now LockedTileService 38-tile-locked 10
  text_size 1.24
  tile now MixesTileService large-10-tile 10
  text_size 1.0
  echo "tile log:"
  adb logcat -d | grep -E "MixesTile|TileService|TileRenderer|ProtoTiles" | tail -n 15 || true
  crashes="$(adb logcat -d | grep -A 3 'FATAL EXCEPTION' | grep -c "Process: $app" || true)"
  if [ "${crashes:-0}" != 0 ]; then
    echo "the watch app crashed while its pictures were taken" >&2
    exit 1
  fi
}

# --- The run ---

if [[ "$form" == wear* ]]; then
  app=uk.gcartee.encore.debug
  watch_pictures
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
