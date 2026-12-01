#!/usr/bin/env bash
# Packs the Linux app that `flutter build linux --release` made: a tar.gz with install.sh,
# and an AppImage. CI only: it downloads appimagetool and the AppImage runtime, both
# pinned by version and SHA-256.
#   package_linux.sh <folder for the two files> <scratch folder>
set -euo pipefail
root="$(cd "$(dirname "$0")/../.." && pwd)"
mkdir -p "$1" "$2"
out="$(cd "$1" && pwd)"
work="$(cd "$2" && pwd)"
version="$("$root/tools/desktop/version.sh")"
bundle="$root/flutter/build/linux/x64/release/bundle"
packaging="$root/flutter/linux/packaging"
test -x "$bundle/encore"
test -f "$bundle/lib/libencore_dart.so"
test -f "$bundle/data/encore.png"

# What both files hold: the app and the licences.
rm -rf "$work/encore" "$work/AppDir"
cp -a "$bundle" "$work/encore"
cp "$root/LICENSE" "$work/encore/LICENSE"
cp "$root/flutter/THIRD_PARTY_LICENSES.md" "$work/encore/THIRD-PARTY-LICENSES.md"
cp "$root/core/THIRD_PARTY_LICENSES.md" "$work/encore/THIRD-PARTY-LICENSES-CORE.md"

mkdir -p "$work/AppDir/usr/lib" "$work/AppDir/usr/share/applications"
cp -a "$work/encore" "$work/AppDir/usr/lib/encore"
cp -a "$packaging/icons" "$work/AppDir/usr/share/icons"
cp "$packaging/encore.desktop" "$work/AppDir/usr/share/applications/"
cp "$packaging/encore.desktop" "$work/AppDir/"
cp "$packaging/icons/hicolor/256x256/apps/encore.png" "$work/AppDir/encore.png"
cp "$packaging/icons/hicolor/256x256/apps/encore.png" "$work/AppDir/.DirIcon"
install -m 755 "$packaging/AppRun" "$work/AppDir/AppRun"

# The tar.gz also carries what install.sh needs.
cp -a "$packaging/icons" "$work/encore/icons"
cp "$packaging/encore.desktop" "$work/encore/"
install -m 755 "$packaging/install.sh" "$packaging/uninstall.sh" "$work/encore/"
tar -czf "$out/encore-desktop-$version-linux-x64.tar.gz" --owner=0 --group=0 -C "$work" encore

# appimagetool 1.9.1 and type2-runtime 20251108 (github.com/AppImage).
fetch() {
  curl -fsSL --retry 5 --retry-all-errors -o "$work/$1" "$2"
  echo "$3  $work/$1" | sha256sum -c -
}
fetch appimagetool \
  https://github.com/AppImage/appimagetool/releases/download/1.9.1/appimagetool-x86_64.AppImage \
  ed4ce84f0d9caff66f50bcca6ff6f35aae54ce8135408b3fa33abfc3cb384eb0
fetch runtime \
  https://github.com/AppImage/type2-runtime/releases/download/20251108/runtime-x86_64 \
  2fca8b443c92510f1483a883f60061ad09b46b978b2631c807cd873a47ec260d
chmod +x "$work/appimagetool"
# Unpacked to run, as the runner has no FUSE 2.
if ! ARCH=x86_64 "$work/appimagetool" --appimage-extract-and-run --no-appstream \
  --runtime-file "$work/runtime" "$work/AppDir" \
  "$out/encore-desktop-$version-linux-x86_64.AppImage" > "$work/appimagetool.log" 2>&1; then
  tail -n 30 "$work/appimagetool.log"
  exit 1
fi
ls -l "$out"
