<!-- Copy to docs/releases/<tag>.md before tagging (release.yml fails without it), write
     the top two sections, replace <version>, drop what a release doesn't change and
     delete this comment. -->
One or two sentences: what this release is.

## What's new

- ...

## Downloads

- **Android:** `encore-<version>.apk` (phones and tablets), `encore-tv-<version>.apk`, `encore-wear-<version>.apk`.
- **Windows:** `encore-desktop-<version>-windows-x64-setup.exe` (installer) or `encore-desktop-<version>-windows-x64.zip` (portable).
- **Linux:** `encore-desktop-<version>-linux-x64.tar.gz` or `encore-desktop-<version>-linux-x86_64.AppImage`.
- **The companion server** (optional): the `encore-server-<version>-...` files, or `ghcr.io/gr3y50n1213/encore-server:<version>`.

Check a download: its SHA-256 is in `SHA256SUMS`.

## Installing on Windows

Windows may say **"Windows protected your PC"** when you open the installer or the app. That is because they are not code-signed (a paid certificate this project doesn't have yet), not because something was found in them. Download only from this page, check the SHA-256 if you like, then choose **More info** and **Run anyway**. The installer needs no administrator password.

Linux and everything else about installing: `docs/windows-linux/INSTALL.md`.

## Privacy and security

No analytics, no crash reporting, no ads, no account with the project. Listening history stays on your devices and your own companion server. The full statement is `PRIVACY.md`. Report a security problem privately: see `SECURITY.md`.
