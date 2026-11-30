# Finish run (owner, 29 November 2026)

The owner asked for every remaining feature to be built, on the server, the app and every platform that isn't Apple's, before the next report. Their answers:

- **Installs:** phones may be updated when idle; ask before touching the TV.
- **Companion server:** may be updated when needed: back up first, when nobody is listening, roll back if its check fails.
- **Release:** publish on GitHub Releases when everything passes. GitHub only: no winget, Flathub or Google Play.
- **New screens:** no waiting for mock-ups in this run; follow the design boards and the Android look.
- **Extras:** equalizer (10-band), online lyrics (LRCLIB, off by default, through the companion), an explicit-song filter for kids' profiles, and crossfade (already planned). Not ListenBrainz or Last.fm.
- **More platforms:** LG webOS, Samsung Tizen and a web browser player. No LG or Samsung TV to test on.
- **Cast:** no Encore receiver page; Google's standard screen stays.
- **Testing:** the Windows app may be run on the owner's PC; the watch is tested in CI only.
- **Order:** finish the phone, TV and server first, then Windows and Linux, then web, LG and Samsung.

Builds and tests run in CI. Work lands on the branch `finish` and is merged into main in steps, each with a restore tag. Tick each step as it lands.

## F1. Phone, TV, watch and server

- [ ] Online lyrics through the companion (core and server, then the Android setting).
- [ ] Explicit-song filter (core, then the Android setting).
- [ ] Equalizer (Android).
- [ ] Crossfade (Android).
- [ ] Recap leftovers: the server job and archive, the synced card position, song snippets, sound in the mood arc.
- [ ] Profile delete queued while the companion is away.
- [ ] Gaps found by the audit (listed below once it is in).
- [ ] The companion on the owner's PC brought up to date.
- [x] Dependabot alerts in the TV simulator's tools (b09f01b; check the roku run).

## F2. Windows and Linux

Stages D1 to D6 of `plan-desktop.md`.

## F3. Web player, LG webOS and Samsung Tizen

One web code base with a browser layout and the shared TV look. Plan to be written when F2 is under way.

## F4. Release

Version, changelog, docs, `release.yml` for every download, the GitHub release, and the owner's devices.

## Only the owner can do

- Say when the TV may be updated.
- Approve the Windows app's sign-in (Jellyfin Quick Connect).
- Try on real hardware what CI can't: the watch, the car, headphones, the projector.
