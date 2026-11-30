# ADR windows-0006: The desktop leftovers and a real companion server in CI

Date: 30 November 2026
Status: accepted

## Context
Stages D1 to D6 left gaps (ADR windows-0005, "Consequences"; the end of `docs/plan-desktop.md`). The Android app is the reference for behaviour.

## Decision

### A real companion server in CI
`flutter.yml` builds this commit's `server/` on both runners and starts it on the Jellyfin replay (`tools/ci/companion.sh`). The app test connects the app on screen and a second copy of the app's own logic with no window, and walks through sync, the live link, Continue, "Play on", control only, a restart, signing the other computer out and disconnecting.

### Licence texts of the Rust crates
The build writes them into the app's data folder (`tools/desktop/rust_licences.py`, run by CMake), from the crates' own files: the normal dependencies of `encore-dart` for the system being built. The licence page reads that file. Generated at each build rather than committed, so it can't drift from the lock file. A crate that ships no licence file gets the standard text of a licence it declares, and the build fails when there is none. The Android app and the companion server list their dependencies but do not carry the texts.

### Offline
Offline is "no default route, and no route to a media server of the profile", asked of the system's routing table by connecting a UDP socket, which sends nothing (`encore-desktop`, `network_reachable`). It replaces the list of network adapters, which virtual ones (VirtualBox, Hyper-V, WSL, Docker) kept non-empty. `core.yml` checks it in a network namespace with a virtual adapter. A server given by name is looked up by the system's resolver only when there is no default route. A VPN or virtual adapter that installs its own default route still reads as online, as does a network whose router has no internet.

### Downloads, sharing, pictures, search, seasons
- The free space of the disk with the app's folder goes to `run_downloads` (`GetDiskFreeSpaceExW`, `statvfs`).
- Offline, a new download says "Download when you're back online".
- Share copies the Android app's plain words to the clipboard: a computer has no share sheet without another package.
- The Download line is what the earlier notes called "Keep offline"; it is on songs, albums, playlists and mixes.
- A profile picture is chosen by typing the file's path (as Restore does), cut to its middle square, at most 512 px (`set_profile_avatar`).
- Settings search filters the pages and the settings on them by name.
- Southern-hemisphere seasons follow the computer's region or time zone, as on Android.
- The narrow player bar has "Play on".

### The recap
Cards with a series draw it as bars (minutes by month, the listening clock by hour, discovery, obsession week, the mood arc). Song cards play 12 s of their song on an engine of their own, with the Sound button remembered on this computer; music that was playing pauses and comes back.

### New libraries
None. `libc` (MIT or Apache-2.0), already in the lock file, is now a direct dependency of `encore-desktop` on Linux.

## Not built
- The recap's four design packs (the app still names only `editorial`), Android's other chart shapes, and the monthly recap's own look.
- Windows Hello: it needs a window-bound system prompt and a setting of its own.
- A file chooser, and cropping a picture by hand.
- "Sign in to a server" from the companion's pending-delete row.
