#!/usr/bin/env bash
# Screenshots of every screen of the Pebble watchapp in the SDK's emulator (QEMU), on every
# Pebble it builds for, into out/pebble-shots/. pebble.yml runs it after build_pebble.sh,
# which installs the tools and builds the .pbw. The very .pbw that ships is installed, and
# each state is sent to it as the phone sends it, with `pebble send-app-message` (the keys
# of pebble/package.json), with invented music. No phone and no Encore take part.
set -euo pipefail

export PATH="$HOME/.local/bin:$PATH"
root="$(cd "$(dirname "$0")/../.." && pwd)"
out="$root/out/pebble-shots"
mkdir -p "$out"

# What the emulator (QEMU with an SDL window) needs; Xvfb gives it a screen.
sudo apt-get update -qq
sudo apt-get install -y -qq xvfb libsdl2-2.0-0 libfdt1 libpixman-1-0 libglib2.0-0 zlib1g > /dev/null

cd "$root/pebble"
uuid="$(python3 -I -B -c 'import json, sys; print(json.load(open(sys.argv[1]))["pebble"]["uuid"])' package.json)"

export DISPLAY=:99
Xvfb :99 -screen 0 1024x768x24 > /dev/null 2>&1 &
xvfb=$!
trap 'pebble kill > /dev/null 2>&1 || true; kill "$xvfb" 2>/dev/null || true' EXIT
sleep 2

failed=0
fail() {
  echo "failed: $1" >&2
  failed=1
}

shot() { # platform name
  timeout 90 pebble screenshot --emulator "$1" --no-open "$out/$1-$2.png" > /dev/null || fail "$1 $2"
}

# What the phone sends (PebbleProtocol.kt): the whole state each time.
send() { # platform title artist lyric playing liked private
  local try
  for try in 1 2 3; do
    if timeout 90 pebble send-app-message --emulator "$1" --app-uuid "$uuid" \
      --string "1=$2" "2=$3" "3=$4" --uint "4=$5" "5=$6" "6=$7" > /dev/null; then
      sleep 2
      return 0
    fi
    sleep 5
  done
  fail "a message to $1"
}

# The first install boots the emulator, which can outlast the tool's own patience.
install() { # platform
  local try
  for try in 1 2 3; do
    if timeout 180 pebble install --emulator "$1" build/pebble.pbw; then
      sleep 8
      return 0
    fi
    sleep 5
  done
  return 1
}

title="Low Water"
artist="The Tin Lanterns"
line="We fold the map and let it lie"
long_title="The Long Way Home Past the Harbour Lights (Extended Evening Mix)"
long_artist="The Tin Lanterns and the Quiet Orchestra of Small Places"
long_line="We fold the map and let it lie beside the road that leads us home again tonight"

# Every platform package.json names: black and white (aplite, diorite, flint), colour
# (basalt, the Time 2 emery) and round (chalk, gabbro).
for p in basalt diorite aplite flint chalk emery gabbro; do
  echo "== $p"
  if ! install "$p"; then
    fail "installing on $p"
    pebble kill > /dev/null 2>&1 || true
    continue
  fi
  # Before the phone answers.
  shot "$p" 01-waiting
  send "$p" "$title" "$artist" "$line" 1 1 0
  shot "$p" 02-playing-liked
  send "$p" "$title" "$artist" "$line" 0 1 0
  shot "$p" 03-paused
  send "$p" "Kite String" "$artist" "" 1 0 0
  shot "$p" 04-no-lyric
  # Holding select likes the song: the heart comes at once.
  timeout 30 pebble emu-button click select --duration 1000 --emulator "$p" || fail "$p hold"
  sleep 2
  shot "$p" 05-held-select
  send "$p" "$long_title" "$long_artist" "$long_line" 1 1 0
  shot "$p" 06-long-names
  # Accented Latin letters, then scripts the Pebble's own fonts may not carry.
  send "$p" "Þingvellir í Maí" "Ñandú y los Faroles" "Où va l'été, über Fjörd und Weiß?" 1 0 0
  shot "$p" 07-accents
  send "$p" "静かな港で" "Тихая гавань" "Ξημέρωμα στο λιμάνι" 1 0 0
  shot "$p" 08-other-scripts
  # "Hide listening history while locked", with nothing playing.
  send "$p" "" "" "" 0 0 1
  shot "$p" 09-private
  # Nothing queued on the phone.
  send "$p" "" "" "" 0 0 0
  shot "$p" 10-nothing-playing
  # The watch's list of apps, with Encore's icon: back to the watch face, then into the
  # list. (The first Pebble's old firmware doesn't get there with these buttons.)
  if [ "$p" != aplite ]; then
    for button in back back select; do
      timeout 30 pebble emu-button click "$button" --emulator "$p" || true
      sleep 3
    done
    shot "$p" 11-app-list
  fi
  # The watch's own text size, one step up (Settings, Display; not on the first Pebbles).
  size=""
  case "$p" in
    basalt | diorite | flint | chalk) size=large; usual=medium ;;
    emery) size=x-large; usual=large ;;
  esac
  if [ -n "$size" ]; then
    if timeout 30 pebble emu-set-content-size --emulator "$p" "$size" && install "$p"; then
      send "$p" "$title" "$artist" "$line" 1 1 0
      shot "$p" large-01-playing
      send "$p" "$long_title" "$long_artist" "$long_line" 1 1 0
      shot "$p" large-02-long-names
      timeout 30 pebble emu-set-content-size --emulator "$p" "$usual" || true
    else
      echo "no $size text on $p" >&2
    fi
  fi
  pebble kill > /dev/null 2>&1 || true
done
ls -l "$out"
exit "$failed"
