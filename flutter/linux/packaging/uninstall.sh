#!/bin/sh
# Removes what install.sh put in place. Your data (~/.local/share/encore) stays; delete
# that folder yourself if you want it gone.
set -eu
data="${XDG_DATA_HOME:-$HOME/.local/share}"
app="$HOME/.local/opt/encore"
rm -f "$data/applications/encore.desktop" "$data"/icons/hicolor/*/apps/encore.png
if [ -L "$HOME/.local/bin/encore" ]; then rm -f "$HOME/.local/bin/encore"; fi
rm -rf "$app"
if command -v update-desktop-database >/dev/null 2>&1; then
  update-desktop-database -q "$data/applications" || true
fi
echo "Encore is removed. Your data is still in $data/encore."
