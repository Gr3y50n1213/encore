# Plan: the Windows and Linux app

The owner said, on 27 November 2026, to start this after Play on a TV and the watch apps. The track's own plan is `docs/windows-linux/PLAN-WINDOWS-LINUX.md`. Its libraries were approved with the plan:

- Symphonia and cpal for audio;
- Riverpod and go_router for Flutter;
- Inter and Material Symbols;
- flutter_rust_bridge for the bindings.

The look is the Android app's Material 3 Expressive, drawn by the Encore theme in Flutter, with no glass. It follows the same design boards and approved mock-ups as Android.

As everywhere in this run, every build and test happens in CI: on Windows and Linux runners. The owner sees the Windows build on their PC once it is ready.

## Stages

- [x] **D1. Foundations (Phase 1).**
  - The Flutter project in `flutter/` for Windows and Linux.
  - The core built for both by flutter_rust_bridge.
  - The first screen's text comes from the core.
  - CI (`flutter.yml`) builds, analyses and tests on Windows and Linux runners, and uploads the Windows build and a Linux bundle.
- [x] **D2. The audio engine** (`core/encore-audio`):
  - Symphonia decodes, cpal plays;
  - gapless from one song to the next;
  - seek, volume and the ReplayGain the core gives;
  - events for position, end and errors.

  It takes what `stream_for` gives: a URL with headers, or a downloaded or local file. It is exposed to Dart through `encore-dart`, and tested in CI on both systems with generated tones.
- [x] **D3. Sign in and play (Phase 2):**
  - Connect (all four media servers, as on Android);
  - Home, Library, album and artist pages, Search;
  - the queue, the mini player and Now Playing;
  - media keys with SMTC on Windows and MPRIS on Linux.
- [x] **D4. Lyrics and the rest of the Android screens (Phase 3):**
  - synced lyrics, Sleep mode, playlists, likes;
  - resizable layouts in the four size classes;
  - drag and drop.
- [ ] **D5. Profiles, sync, mixes, handoff, downloads, the recap (Phases 4 to 11):** each on the core calls Android already uses.
- [x] **D6. Release:** a Windows installer and a Linux bundle on the GitHub release, built in `release.yml` (docs/adr/windows-0004, docs/windows-linux/INSTALL.md).

D1 to D4 are built and pass CI (docs/adr/windows-0001 to windows-0003). Notes for D5:

- What menus and drops do is in `flutter/lib/library/actions.dart`; the menus are in `ui/menus.dart` (`songActions` and its siblings). Download, Share and "Keep offline" lines go there, and mixes get a `mixActions` beside them ("Not in this mix" is an extra of `SongPlace`; set `chosenByApp` so "Why this song" shows). "Save mix as playlist" is not built.
- Settings gets: volume normalization (now in Now Playing's menu), Find lyrics online (`set_online_lyrics`; "Search again" already shows when it is ready), Removed from library (`removed_from_library` and `restore_to_library`), the Not interested list, and a Sleep timer row that opens `showSleepTimer`.
- The player runs the sleep timer. A handoff ends it in the core; the player only has to follow `SleepTimerChanged`, which it does. `RemoteChange` already refreshes likes and playlists. Queue actions while another device is controlled must go through `remote_command` instead (`LibraryActions`).
- Guest: the core refuses likes and playlist edits and the toast says why; nothing dims ahead of time except in Add to playlist.
- Offline marks, and refusing songs that can't play, come with downloads.
- A volume normalization change applies from the next song.
- The window can't raise itself (MPRIS `CanRaise` is false), and a second copy of the app can be started.
- Switching profiles, Guest, PINs, Settings, downloads, sync with the companion server and handoff are D5.
- For D6: a `.desktop` file named `encore` (MPRIS `DesktopEntry`), and on Windows an AppUserModelID on the installer's shortcut so the media overlay shows the app's name and icon.

## Only the owner can do

- Run the Windows build on their PC and say how it feels.
- Linux: there is no Linux machine at home. The Linux build is checked in CI only, unless the owner has a Linux computer or VM to try.
