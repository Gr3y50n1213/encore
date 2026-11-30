# ADR android-0012: Loudness normalization, the playback and lyrics settings, sharing a lyric, the Like button, and how the crossfade lines up

Date: 30 November 2026
Status: accepted (adds to ADR android-0011, and changes how its two players are lined up)

## Context
Plan section 8 asks for volume normalization from ReplayGain tags or loudness measured by the companion server. Boards 10 and 17 draw full-screen lyrics, sharing a lyric, and playback and lyrics settings that Android did not have. The media notification and Android Auto had no Like button. One CI test (the crossfade, API 28) failed now and then.

## Decision

### Loudness normalization
- The core's `Song.trackGainDb` and `Song.albumGainDb` are the only source. Jellyfin, OpenSubsonic servers and Plex fill them; music on the device has none. The core gives no companion-measured loudness, so none is used.
- The album's gain applies when the song before or after it in the queue runs into it (the crossfade's gapless rule); otherwise the song's own. A song with neither is left alone. Gains are held to -24 to +12 dB.
- The gain is added to the equalizer's preamp in the app's audio step, so a boosted song meets the same limiter and never clips. A new song's gain applies from its first sample.
- Off by default, so playback stays bit-exact until it is asked for. It never reaches a TV or Cast.

### Playback and lyrics settings
Kept per device, like the equalizer: loudness normalization, "Pause when headphones unplug" (on), "Resume after interruptions" (on; off turns a transient loss of audio focus into a pause). Gapless is always on and is shown as such. Settings > Lyrics: show lyrics by default, word-by-word highlighting, translation, romanization, text size, and "Find lyrics online" (moved here from Playback and quality; it stays on Privacy and data too).

### Lyrics view
- On an upright phone or tablet, the controls fade after 4 s with no touch while music plays; a tap that hits no line brings them back. Lines are only as wide as their words, so there is empty space to tap. They never fade under a screen reader.
- Holding a line starts picking, up to five. The picks are shared as words, or as a 1080 x 1350 card drawn on the device in the album's colors and sent from the export folder. Nothing is uploaded and nothing about the server is in either.

### The Like button
Two session commands (like, unlike) offered as one heart in the media button preferences, which the notification, the lock screen and Android Auto draw. It follows likes made anywhere in the app, on the watch, or synced.

### Lining the crossfade's players up
The failing runs showed the cause. A re-seek of the helper player costs a different time every attempt on a busy device (150 ms to 700 ms on CI's emulator). The old rule insisted on 25 ms until it ran out of tries, and sent the helper the last cost ahead. In both failed runs it was 45 ms and 33 ms off after one re-seek, threw that away, and ended 296 and 278 ms off, so there was no crossfade.
- The closeness asked for now widens: 25 ms at first, then 50, then 100, and 250 ms when tries or time run out (as before).
- The lead is the median of the costs seen, not the last one.

The test is unchanged. A device whose players really can't meet within 250 ms still has no crossfade, and the test still fails there.

## Consequences
- A join may now be up to 50 ms off (100 ms in a slow case) where a closer one might have been found. It sits inside a 40 ms ramp on a song that is fading out.
- The Like button, the share card, the faded controls, interruptions and loudness have to be seen and heard on real devices: the car, headphones, a phone call.
- "Turn Made for you mixes on or off" and "set the time they refresh" (board 17) need core calls that don't exist.
