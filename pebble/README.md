# Encore for Pebble

A watchapp that shows what Encore is playing on your phone: the artist, the title, and the lyric line being sung. Its buttons control the phone:

- **Up:** the previous song.
- **Select:** play or pause.
- **Down:** the next song.
- **Hold select:** like the song, or unlike it if you liked it already. The watch buzzes once, and a heart on the line under the title shows that the song is liked.

If you set a larger text size on the watch, Encore uses bigger letters too. Names in alphabets the watch's own fonts don't carry (Japanese or Greek, for example) need the matching language pack on the watch.

It runs on every Pebble: the original Pebble and Pebble Steel, Pebble Time, Time Steel, Time Round, Pebble 2, Time 2, and Core Devices' new Pebbles. The design is mock-up 50, screen 6, and the decisions are in `docs/adr/android-0009-pebble.md`.

## Install it

1. Get `encore-pebble-<version>.pbw` from the [Releases page](https://github.com/Gr3y50n1213/encore/releases/latest) (under **Assets**; no GitHub account needed), or `encore-pebble` from a run of the `pebble` workflow.
2. Open the .pbw on the phone with your Pebble app (Core Devices' Pebble app, or the original one). For example, tap it in your Files app and choose the Pebble app. The Pebble app installs it on the watch.
3. The first time, the Pebble app asks whether Encore may use **Legacy PebbleKit** to exchange messages with phone apps. Allow it, or the watch can't reach Encore.
4. Open Encore on the phone, then open Encore on the watch.

## How it works

The music plays on the phone; the watch is its remote. The watchapp and Encore talk through the Pebble app with AppMessages, PebbleKit's broadcasts on the phone. Encore adds no library for it.

- When the watchapp opens, it says hello. Encore then sends Now Playing whenever it changes, at most twice a second, while the watchapp answers.
- Encore sends the title, the artist, the line being sung (only for songs with synced lyrics), whether it is playing, and whether it is liked.
- With "Hide listening history while locked" on (the default), a song shows only while it plays. A paused or stopped song shows as "Encore" and the controls, and its title never leaves the phone. Covers, mixes and the next song are never sent.
- The buttons do what the Wear OS watch's buttons do.
- The watch's buttons work while Encore is running on the phone.

## Build it

CI builds it (`.github/workflows/pebble.yml`, through `tools/ci/build_pebble.sh`) with Core Devices' Pebble SDK, and takes pictures of every screen on every Pebble in the SDK's emulator (`tools/ci/pebble_shots.sh`: the same .pbw, sent invented music as the phone would send it; the `encore-pebble-pictures` artifact). To build it yourself, install the SDK (developer.repebble.com/sdk), then run `pebble build` in this folder. The .pbw lands in `build/`.

`tools/make_icons.py` draws the action bar's icons and the app's own icon in `resources/images/`.

## Not tried yet

Nobody has run this on a watch yet: the owner has no Pebble. The emulator shows the layout, but it has no phone, so the link to Encore and the buttons wait for a real watch (listed in the ADR).
