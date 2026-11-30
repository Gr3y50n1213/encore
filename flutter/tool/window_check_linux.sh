#!/usr/bin/env bash
# CI only, under xvfb-run: the release app remembers its window. Starts it with a
# window manager, sizes it, closes it as the close button does, starts it again and
# reads the size. Needs openbox, wmctrl and xdotool.
set -euo pipefail
app="$1"
export XDG_CONFIG_HOME XDG_DATA_HOME
XDG_CONFIG_HOME="$(mktemp -d)"
XDG_DATA_HOME="$(mktemp -d)"
openbox >/dev/null 2>&1 &
manager=$!
trap 'kill "$manager" 2>/dev/null || true' EXIT
sleep 2

start() {
  "$app" >/dev/null 2>&1 &
  pid=$!
  for _ in $(seq 60); do
    window="$(xdotool search --onlyvisible --pid "$pid" 2>/dev/null | head -n 1 || true)"
    if [ -n "$window" ]; then sleep 3; return 0; fi
    kill -0 "$pid" || { echo "the app ended"; return 1; }
    sleep 0.5
  done
  echo "the app showed no window"
  return 1
}

stop() {
  wmctrl -i -c "$window"
  for _ in $(seq 40); do
    kill -0 "$pid" 2>/dev/null || return 0
    sleep 0.5
  done
  kill "$pid"
  echo "the app did not close"
  return 1
}

start
xdotool windowsize "$window" 900 640
sleep 2
stop
cat "$XDG_CONFIG_HOME/encore/window.ini"
start
size="$(xdotool getwindowgeometry --shell "$window" | grep -E '^(WIDTH|HEIGHT)=' | tr '\n' ' ')"
stop
echo "Second start: $size"
[ "$size" = "WIDTH=900 HEIGHT=640 " ]
