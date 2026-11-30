# ADR windows-0002: Sign in and play on Windows and Linux

Date: 30 November 2026
Status: accepted

## Context
Stage D3 of `docs/plan-desktop.md`: connecting to the four kinds of media server, the library pages, the queue and Now Playing over the engine of ADR windows-0001, tokens kept by the system, media keys, and the window behaviour a desktop app is expected to have. The look follows the Android app and the design boards.

## Decision

### Playback (`flutter/lib/player`)
- One controller turns buttons into core calls and engine commands, and the engine's events into the core's playback reports (CORE-API "Playback reporting"). Progress is reported about once a second.
- The next song is given to the engine on the core's `Preload`, and replaced when the queue changes. When a song ends and the engine already plays that next ticket, it is taken over and only reported.
- A network failure tries the song's copy on another server (`stream_fallbacks`), then the same address once more, then skips. Three songs failing in a row stop playback; a failure while paused keeps the queue. A lost sound output pauses.
- Volume normalization is off by default and follows ADR android-0012's rule.

### Tokens, media keys: a new crate, `core/encore-desktop`
- **Tokens** go to Windows Credential Manager (one credential per key, this computer only; a token longer than a credential holds is split) or the Linux Secret Service over an encrypted session. They are never written to a file of the app's. With no secret store they are held in memory for the run, and the app says so.
- **Media controls** are System Media Transport Controls on Windows, found from the app's window, and MPRIS on Linux. They are given the song's names and a cover file on this computer, never a server's address.
- It is a crate of its own because Flutter needs both and the other platforms neither; the Dart bindings only forward to it.

### The core
- `trusted_certificate(url)`: the engine checks certificates itself and needs the one the person trusted.
- `fetch_image(url, headers)`: the core fetches covers, so a self-signed server's pictures load, requests are counted in "What this app connects to", and no image library or hashing package is needed in Dart. Only the open profile's servers are asked. The app keeps the files in its own folder.
- The Plex link calls were missing from the Dart bindings and are added.

### The window
- Size, place and maximized state are kept by the runners themselves (the registry on Windows, `~/.config/encore/window.ini` on Linux), with a smallest size of 420 by 600. No window package is added.
- Keyboard shortcuts are listed in the app (F1). Media keys are left to the system's controls, so one press is never handled twice.

### New libraries
All pinned, all in `core/Cargo.lock`, none added to the Dart app.

| Library | Licence | Why |
| --- | --- | --- |
| `zbus` 5.19.0 (Linux) | MIT | D-Bus in Rust, for MPRIS and the Secret Service, without libdbus |
| `secret-service` 5.2.0 (Linux) | MIT or Apache-2.0 | The Secret Service client with its encrypted session |
| `windows` 0.62.2, `windows-sys` 0.61.2 (Windows) | MIT or Apache-2.0 | Media controls and Credential Manager; both were already in the lock file |

### Tests
CI uses the real services: Credential Manager on Windows, a GNOME Keyring on a session bus on Linux, MPRIS read and driven by another program, and the built app run against the Jellyfin replay server, with screenshots. Widget tests use stand-ins.

## Alternatives considered
- `flutter_secure_storage`: on Windows it keeps an encrypted file rather than a credential, and on Linux it needs libsecret (LGPL).
- `keyring` and `souvlaki`: more layers than the few calls needed; souvlaki's MPRIS leaves out shuffle and repeat.
- `window_manager` for the window: two short native files do it.

## Consequences
- The window can't be raised from MPRIS, and a second copy of the app can be started.
- Windows names the app in its media overlay from an AppUserModelID, which the installer (stage D6) must set.
- Kept covers are not refreshed when a picture changes on the server.
- How it sounds, the real media keys, and a real Plex, Emby or Navidrome sign-in need a real computer and servers.
