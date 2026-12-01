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
- [x] **D5. Profiles, sync, mixes, handoff, downloads, the recap (Phases 4 to 11):** each on the core calls Android already uses (docs/adr/windows-0005 says what is left out).
- [x] **D6. Release:** a Windows installer and a Linux bundle on the GitHub release, built in `release.yml` (docs/adr/windows-0004, docs/windows-linux/INSTALL.md).

D1 to D6 are built and pass CI (docs/adr/windows-0001 to windows-0005). The polish after the owner's first use (docs/adr/windows-0008) built Windows Hello, the file chooser, a single running copy and the board's missing desktop pieces. On 1 December a check against the Android app added what the desktop still lacked: the Genres and Downloaded shelves, sorting by plays and skips, an artist's top songs and similar artists, the Downloaded search, sound analysis and moods (the model ships beside the app and runs while it is open), lyrics kept ahead of search, the lyrics choices (word by word, translation, romanization, size, shown by default), the Guest banner, holding Previous or Next to scan, the time left on the progress line, and messages that float above the player bar. The year recap was then redrawn as the seven music-first screens (docs/adr/windows-0009), which replace the design packs of D5 and windows-0008. What it still can't do is in `docs/platforms.md`.

Left over:

- A volume normalization change applies from the next song.
- MPRIS `CanRaise` is still false.
- What docs/adr/windows-0008 lists under "Not built".

## Only the owner can do

- Run the Windows build on their PC and say how it feels.
- Linux: there is no Linux machine at home. The Linux build is checked in CI only, unless the owner has a Linux computer or VM to try.
