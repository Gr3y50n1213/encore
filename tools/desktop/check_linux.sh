#!/usr/bin/env bash
# CI only, under dbus-run-session and xvfb-run: the packages work. Installs the tar.gz
# into a home folder of its own, starts the installed app, uninstalls and checks that the
# data stayed; then starts the AppImage. Needs xdotool and desktop-file-validate.
#   check_linux.sh <folder with the two files> <scratch folder>
set -euo pipefail
root="$(cd "$(dirname "$0")/../.." && pwd)"
mkdir -p "$2"
out="$(cd "$1" && pwd)"
work="$(cd "$2" && pwd)"
version="$("$root/tools/desktop/version.sh")"

export HOME="$work/a home"
unset XDG_DATA_HOME XDG_CONFIG_HOME
rm -rf "$HOME" "$work/unpacked"
mkdir -p "$HOME" "$work/unpacked"

shown() { xdotool search --onlyvisible --name '^Encore$' >/dev/null 2>&1; }

# Starts a command in its own process group, waits for its window and a few seconds
# more, then ends it.
run_app() {
  setsid "$@" > "$work/app.log" 2>&1 &
  pid=$!
  for _ in $(seq 60); do
    if shown; then break; fi
    kill -0 "$pid" 2>/dev/null || { cat "$work/app.log"; echo "the app ended" >&2; return 1; }
    sleep 0.5
  done
  shown || { cat "$work/app.log"; echo "the app showed no window" >&2; return 1; }
  sleep 6
  kill -0 "$pid" || { cat "$work/app.log"; echo "the app ended" >&2; return 1; }
  kill -- "-$pid"
  for _ in $(seq 40); do
    shown || break
    sleep 0.5
  done
  echo "started and ended: $1"
}

tar -xzf "$out/encore-desktop-$version-linux-x64.tar.gz" -C "$work/unpacked"
"$work/unpacked/encore/install.sh"
rm -rf "$work/unpacked"
entry="$HOME/.local/share/applications/encore.desktop"
desktop-file-validate "$entry"
test -f "$HOME/.local/share/icons/hicolor/256x256/apps/encore.png"
run_app "$HOME/.local/bin/encore"
test -d "$HOME/.local/share/encore"
echo ci > "$HOME/.local/share/encore/kept-by-uninstall"
"$HOME/.local/opt/encore/uninstall.sh"
for gone in "$entry" "$HOME/.local/opt/encore" "$HOME/.local/bin/encore" \
  "$HOME/.local/share/icons/hicolor/256x256/apps/encore.png"; do
  if [ -e "$gone" ] || [ -L "$gone" ]; then echo "$gone is still there" >&2; exit 1; fi
done
test -f "$HOME/.local/share/encore/kept-by-uninstall"

image="$out/encore-desktop-$version-linux-x86_64.AppImage"
chmod +x "$image"
run_app "$image" --appimage-extract-and-run
echo "tar.gz installed, run and removed (data kept); AppImage run."
