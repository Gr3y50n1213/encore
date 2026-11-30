#!/usr/bin/env bash
# Screenshots of the Pebble watchapp in the SDK's emulator (QEMU), into out/pebble-shots/.
# pebble.yml runs it after build_pebble.sh, which installs the tools. The app is built
# again with ENCORE_DEMO (pebble/wscript): invented Now Playing, since the emulator has no
# phone. That build is only photographed, never uploaded.
set -euo pipefail

export PATH="$HOME/.local/bin:$PATH"
root="$(cd "$(dirname "$0")/../.." && pwd)"
out="$root/out/pebble-shots"
mkdir -p "$out"

# What the emulator (QEMU with an SDL window) needs; Xvfb gives it a screen.
sudo apt-get update -qq
sudo apt-get install -y -qq xvfb libsdl2-2.0-0 libfdt1 libpixman-1-0 libglib2.0-0 zlib1g > /dev/null

cd "$root/pebble"
pebble clean > /dev/null
ENCORE_DEMO=1 pebble build > /dev/null

export DISPLAY=:99
Xvfb :99 -screen 0 1024x768x24 > /dev/null 2>&1 &
xvfb=$!
trap 'pebble kill > /dev/null 2>&1 || true; kill "$xvfb" 2>/dev/null || true' EXIT
sleep 2

failed=0
shot() { # platform name
  timeout 90 pebble screenshot --emulator "$1" --no-open "$out/$1-$2.png" > /dev/null
}
# Round (chalk), colour (basalt), the Time 2 (emery) and black and white (diorite).
for platform in basalt chalk emery diorite; do
  echo "== $platform"
  # The first install boots the emulator, which can outlast the tool's own patience.
  ok=0
  for _ in 1 2 3; do
    if timeout 180 pebble install --emulator "$platform" build/pebble.pbw; then ok=1; break; fi
    sleep 5
  done
  if [ "$ok" = 1 ]; then
    sleep 8
    shot "$platform" 01-playing || failed=1
    timeout 30 pebble emu-button click select --emulator "$platform" || true
    sleep 3
    shot "$platform" 02-paused || failed=1
  else
    failed=1
  fi
  pebble kill > /dev/null 2>&1 || true
done
ls -l "$out"
exit "$failed"
