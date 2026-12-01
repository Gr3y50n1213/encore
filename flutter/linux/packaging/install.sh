#!/bin/sh
# Installs Encore for the person running this, with no administrator rights: the app in
# ~/.local/opt/encore, a menu entry, icons and an `encore` command in ~/.local/bin.
# Run it again from a newer download to update. Your data stays in
# ~/.local/share/encore and is never touched.
set -eu
here="$(cd "$(dirname "$0")" && pwd)"
data="${XDG_DATA_HOME:-$HOME/.local/share}"
app="$HOME/.local/opt/encore"
test -x "$here/encore" || { echo "run this from the unpacked Encore folder" >&2; exit 1; }
if [ "$here" != "$app" ]; then
  rm -rf "$app"
  mkdir -p "$app"
  cp -a "$here/." "$app/"
fi
mkdir -p "$data/applications" "$HOME/.local/bin"
# Quoted for the desktop entry, so a folder name with a space works.
sed "s|^Exec=.*|Exec=\"$app/encore\"|" "$app/encore.desktop" > "$data/applications/encore.desktop"
for icon in "$app"/icons/hicolor/*/apps/encore.png; do
  size="$(basename "$(dirname "$(dirname "$icon")")")"
  mkdir -p "$data/icons/hicolor/$size/apps"
  cp "$icon" "$data/icons/hicolor/$size/apps/encore.png"
done
ln -sfn "$app/encore" "$HOME/.local/bin/encore"
if command -v update-desktop-database >/dev/null 2>&1; then
  update-desktop-database -q "$data/applications" || true
fi
echo "Encore is installed: find it in your applications menu. To remove it: $app/uninstall.sh"
