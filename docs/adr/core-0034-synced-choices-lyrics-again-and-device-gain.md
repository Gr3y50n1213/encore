# ADR core-0034: Synced choices, lyrics again, and what device files say

Date: 30 November 2026
Status: accepted (finish run; CORE-API 17)

## Context
The Android recap had a Recap off switch on one device only, so the companion server went on building recaps. Clear listening history could not delete past recaps, nothing listed the years the server keeps, Made for you could not be turned off or given a refresh time (board 17), a song with "No lyrics" could not be looked up again, music on the device had no ReplayGain, and a WAV file's LIST/INFO tags never reached the library.

## Decision
- **Choices are events.** `profileChoice` (`name`: `recap` or `mixes`, `value`) syncs like every other event; the latest (clock, device) wins. The server reads them from the log when it needs them, so a server brought up to date later honours choices made earlier.
- **Delete past recaps** is a `recapDelete` event (`throughYear`: last year), a tombstone. Devices and the server drop the kept documents up to that year and refuse to build them, although the plays may still be there: otherwise "delete" would last until the next opening.
- **Recap off** hides and stops; it does not delete. Recaps kept before come back when it is turned on.
- **Made for you off** stops building and showing the daily set. Pinned mixes stay (the listener chose to keep them), as do moods and time capsules. No `MixState` was added, so no platform's switch changes; the app asks `mix_settings`. The server answers a TV with an empty list. (Since ADR core-0036, with the pinned mixes.)
- **Refresh hour** replaces the fixed 06:00 on the device, on the server and for the TV.
- **Lyrics again** skips the kept copy's age and the server's "has none" flag. The companion server skips a kept "none found" when asked with `again`; found answers still come from its cache, and the per-device rate limit applies.
- **Device files:** `REPLAYGAIN_TRACK_GAIN` and `REPLAYGAIN_ALBUM_GAIN` (-60 to 60 dB) become the song's gains. Symphonia 0.6.1's WAV reader parses LIST/INFO and then drops it, so the core reads those chunks itself (title, artist, album, date, genre, track), wherever they are in the file; other tags win. The device index numbers what a build reads, so older entries are read once more.

## Not done
- Opus `R128_*` gains (done since: ADR core-0035).
- The Dart bridge has no new calls; the desktop track adds the ones it shows.

## Unverified
- Not tried against a real companion server or LRCLIB.
