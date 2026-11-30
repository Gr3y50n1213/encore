# ADR windows-0004: Release packaging for Windows and Linux

Date: 30 November 2026
Status: accepted

## Context
Stage D6 of `docs/plan-desktop.md`: the files a release gives Windows and Linux people. They are built in CI, from tools pinned by version and checksum. There is no code-signing certificate.

## Decision

- **Windows installer: Inno Setup 6.7.4** (`flutter/windows/installer/encore.iss`). Free, scriptable, per-user without administrator rights, and it can set the AppUserModelID on a shortcut. It is downloaded from its GitHub release and checked against its SHA-256.
  - The app and the Start menu shortcut both carry the ID `uk.gcartee.encore` (the Linux application ID), so the media controls show Encore's name and icon.
  - The app holds a mutex of the same name, so Setup and the uninstaller ask for it to be closed.
  - Uninstalling removes the app and asks nothing about data: `%APPDATA%\Encore` and the sign-ins stay until the person deletes them.
  - No winget entry and no MSIX yet (Phase 13 of the track's plan).
- **Linux: a `tar.gz` and an AppImage.** The tar.gz has `install.sh` and `uninstall.sh` for one person, a desktop entry named `encore` (what MPRIS names) and the icons. The AppImage is made by appimagetool 1.9.1 with type2-runtime 20251108, both checked. Both need the system's GTK 3 and ALSA, and glibc 2.39 or later, because they are built on Ubuntu 24.04. No Flatpak yet.
- **The icon** is drawn from the Android launcher drawables by `tools/desktop/icons.py`, which reuses `tools/roku/images.py`. The files it writes are committed.
- **The version** is set in `flutter/pubspec.yaml`. `release.yml` refuses a tag that doesn't match it.
- **One path for CI and release:** `.github/actions/desktop-setup` and `desktop-package`. `flutter.yml` runs them on every change: it installs, starts, updates and uninstalls on the runners. `release.yml` calls the same two.
- **Unsigned.** SmartScreen warns; `docs/windows-linux/INSTALL.md` says so in plain words and lists what signing would need.

## Consequences
- A new Inno Setup, appimagetool or runtime means changing the version and the SHA-256 together.
- appimagetool's and the runtime's releases can be replaced upstream; the checksum then stops the build.
