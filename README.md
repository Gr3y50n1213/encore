# Encore (working name)

Encore is a free, open-source music player for **your own music**. It plays from a music server that you (or someone at home) run, or from folders on an Android phone. It is not a streaming service: it comes with no music, no account and no subscription.

- Library, search, albums, artists, playlists and likes; downloads and offline play on Android, Windows and Linux.
- Word-by-word synced lyrics, when your music has them.
- Mixes that learn from your listening, on your own devices and server.
- A profile for each person, "Play on" to move music to another device or a TV, and a year-end recap.
- Nothing is sent to the project: no ads, no analytics, no crash reports ([PRIVACY.md](PRIVACY.md)).

Not every app has every feature: the TV, watch, web and desktop apps do less than the Android phone app ([what works where](docs/platforms.md)). "Encore" is a placeholder name.

## What you need

**Your music**, in one of these places:

| Where | Which apps can use it |
| --- | --- |
| Jellyfin | Android, Windows, Linux, web and TV browsers, Roku |
| Emby | Android, Windows, Linux, web and TV browsers |
| Navidrome and other OpenSubsonic servers | Android, Windows, Linux |
| Plex | Android, Windows, Linux |
| Folders on the phone itself | Android |

A Roku on its own signs in to Jellyfin only; with a phone it plays what the phone sends it. Watches follow the phone.

**The companion server** is a second, optional program from this project that runs beside your music server. You need it to share history, likes and mixes between devices, to move music from one of your devices to another, and for online lyrics. It never stores music.

## Download

Everything is on the **[Releases page](https://github.com/Gr3y50n1213/encore/releases/latest)**. A "release" is a published version; the page lists its files under **Assets** (click the word if the list is closed). Click a file to download it. You do **not** need a GitHub account. The "Source code" files are not the app.

| Your device | File (version 1.2.0) | How to install |
| --- | --- | --- |
| Android phone or tablet (Android 9 or later) | `encore-1.2.0.apk` | [Android](docs/install/android.md) |
| Android TV, Google TV, Android projector (Android 9 or later) | `encore-tv-1.2.0.apk` | [Android TV](docs/install/android-tv.md) |
| Wear OS watch (Wear OS 3 or later), with the phone app | `encore-wear-1.2.0.apk` | [Wear OS](docs/install/wear-os.md) |
| Pebble watch, with the phone app | `encore-pebble-1.2.0.pbw` | [Pebble](pebble/README.md#install-it) |
| Roku | `encore-roku-1.2.0.zip` | [Roku](roku/README.md#install-it-on-your-roku-once) |
| Web browser | `encore-web-1.2.0.zip` (needs a web server or the companion server) | [Web](web/README.md#in-a-browser) |
| LG TV (webOS) | `encore-webos-1.2.0.ipk` | [LG](web/README.md#on-an-lg-tv) |
| Samsung TV (Tizen) | `encore-tizen-1.2.0-ci-signed.wgt` (a real TV needs your own signature) | [Samsung](web/README.md#on-a-samsung-tv) |
| Windows 10 or later, Intel or AMD, 64-bit | `encore-desktop-1.2.0-windows-x64-setup.exe` (installer) or `encore-desktop-1.2.0-windows-x64.zip` (portable) | [Windows](docs/windows-linux/INSTALL.md#windows) |
| Windows on ARM (for example Snapdragon) | `encore-desktop-1.2.0-windows-arm64-setup.exe` (installer) or `encore-desktop-1.2.0-windows-arm64.zip` (portable) | [Windows](docs/windows-linux/INSTALL.md#windows) |
| Linux, 64-bit Intel or AMD | `encore-desktop-1.2.0-linux-x64.tar.gz` or `encore-desktop-1.2.0-linux-x86_64.AppImage` | [Linux](docs/windows-linux/INSTALL.md#linux) |
| Companion server (optional) | `encore-server-1.2.0-windows-x64.zip`, `encore-server-1.2.0-linux-x64.tar.gz`, `encore-server-1.2.0-linux-arm64.tar.gz`, `encore-server-1.2.0-macos-arm64.tar.gz`, or the Docker image `ghcr.io/gr3y50n1213/encore-server:1.2.0` | [Companion server](docs/server/INSTALL.md) |

There are **no iPhone, iPad, Mac or Apple TV apps** yet ([roadmap](docs/ROADMAP.md)). Encore is not in any app store. You install it from these files, or, for the Android phone, tablet and TV apps, from the project's own [F-Droid source](https://gr3y50n1213.github.io/encore/) so the F-Droid app can keep them up to date.

**Not tried on real hardware yet** includes the LG and Samsung TV apps (no such TV was available), the Pebble watchapp, Google Cast, the Wear OS app, foldable layouts, the Linux app and the Windows on ARM app. The full list is in [the release notes](docs/releases/v1.2.0.md#not-yet-tried).

**Checking a download (optional):** `SHA256SUMS`, on the same page, lists a fingerprint for every file. On Windows run `Get-FileHash <file>` in PowerShell; on Linux `sha256sum <file>`; on macOS `shasum -a 256 <file>`. The result should match the file's line (capital letters don't matter).

## Quick start (Android and Jellyfin)

1. Make sure your music server works in its own app or web page, and note its address (for example `http://192.168.1.x:8096`). Plain `http://` is accepted on your home network only; away from home it must be `https://`.
2. [Install the Android app](docs/install/android.md).
3. Open Encore, enter the address and sign in. No server yet? Choose **Try a demo library**.
4. Optional: [set up the companion server](docs/server/INSTALL.md), then connect each device to it.

Already on 1.0.0? Read [Upgrading from 1.0.0](docs/install/upgrading.md) **first**.

## Help and documents

| For | Where |
| --- | --- |
| Install guides | [docs/install/](docs/install/README.md) |
| All documents | [docs/](docs/README.md) |
| What changed | [CHANGELOG.md](CHANGELOG.md), [release notes](docs/releases/v1.2.0.md) |
| Report a problem or suggest something | [Issues](https://github.com/Gr3y50n1213/encore/issues/new/choose) (an "issue" is a public post on the project's to-do list; posting needs a free GitHub account) |
| Privacy | [PRIVACY.md](PRIVACY.md) |
| Security, and reporting a vulnerability privately | [SECURITY.md](SECURITY.md) |
| Publishing in app stores (not done yet) | [docs/publishing/](docs/publishing/README.md) |
| Contributing and building | [CONTRIBUTING.md](CONTRIBUTING.md) |

## How it fits together

- **The core** (`core/`, Rust) holds what the Android, Windows and Linux apps share: the media-server clients and offline library, search, the queue and play log, lyrics, album colours, playlists, profiles, sync, smart picks, handoff and the recap. Kotlin calls it through UniFFI, Dart through flutter_rust_bridge ([API](docs/core/CORE-API.md)). It is also built and tested for Apple platforms.
- **The apps:** Jetpack Compose and Media3 on Android (`android/`), Flutter on Windows and Linux (`flutter/`), TypeScript for web, webOS and Tizen (`web/`), BrightScript on Roku (`roku/`), C on Pebble (`pebble/`). The web and Roku apps don't use the core.
- **The companion server** (`server/`, Rust) keeps profiles and sync, builds daily mixes and carries handoff.

## Licence

- The core, the apps, the tools and the docs: **MPL-2.0** ([LICENSE](LICENSE)).
- The companion server (`server/`): **AGPL-3.0** ([server/LICENSE](server/LICENSE)).
- Third-party licences: [core](core/THIRD_PARTY_LICENSES.md), [Android](android/THIRD_PARTY_LICENSES.md), [Windows and Linux](flutter/THIRD_PARTY_LICENSES.md). The server's downloads and Docker image carry their own `THIRD_PARTY_LICENSES.txt`.

Encore is not affiliated with Jellyfin, Emby, Navidrome, Plex or any device maker named here.
