# ADR windows-0004: Profiles, sync, mixes, downloads, Play on and the recap

Date: 30 November 2026
Status: accepted

## Context
Stage D5 of `docs/plan-desktop.md`: Settings, profiles, the companion server, mixes, downloads and offline, handoff and the recap, each on the core calls the Android app uses.

## Decision

### The core
- Six API 17 calls were missing from the Dart bridge and are added: `mix_settings`, `set_mix_settings`, `recap_enabled`, `set_recap_enabled`, `delete_past_recaps` and `recap_kept_years`. Nothing in the core itself changed.

### Profiles and sign-ins
- A locked profile opens only with its PIN; Windows Hello is not asked. When the last profile can't open by itself, the app starts on the profile picker.
- Keychain entries are deleted when a profile is removed, signed out or deleted. A delete the companion server hasn't heard of keeps its one entry and is finished at the next launch.

### Downloads and offline
- The job runs while the window is open: after Download, on `DownloadsChanged` and at each network check (every 20 s). No background service.
- Offline is "this computer has no network interface but the loopback one", read with `dart:io`. No library, and no request to any address. A network without a way to the server therefore counts as online; the core then reports the server as unreachable.
- Free space isn't asked (`run_downloads` takes 0); the storage limit still holds. The network is always reported as Wi-Fi, and the player's rolling cache keys are not reported (the desktop player keeps no cache).

### Saved files
- Export, backup and the recap picture are written to `Documents/Encore` and `Pictures/Encore` (`XDG_DOCUMENTS_DIR` and `XDG_PICTURES_DIR` when set), and the message says where. Restore asks for the backup's path. No file chooser, so no new package.

### The recap
- One generic card draws every beat of the document, coloured from its palette; the app names `editorial` as the only pack it draws. Song snippets, charts and the four design packs of the Android app are not drawn.
- "Share picture" saves a PNG of the card. Nothing is uploaded.

### New libraries
None.

## Alternatives considered
- `file_selector` for save and open dialogs (BSD-3-Clause): worth adding with the owner's word; the fixed folders do the job until then.
- `connectivity_plus` for the network state: it adds platform packages for what one `dart:io` call answers here.

## Consequences
- Not built: the profile picture (it needs a chooser and cropping), Windows Hello, "Sign in to a server" from the companion's pending-delete row, "Keep offline", searching Settings, southern-hemisphere seasons, the monthly recap's own look.
- If a computer has virtual network adapters, it may never read as offline.
- Handoff, remote control and syncing need a companion server and a second device, so CI only checks them against the stand-in core.
