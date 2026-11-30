# ADR android-0011: The equalizer and crossfade run in the app's own audio step; crossfade uses a short-lived helper player

Date: 29 November 2026
Status: accepted

## Context
Plan section 8 asks for an optional crossfade of 1 to 12 seconds, "automatically turned off inside gapless albums", and decisions table row "Equalizer: 10-band". The owner asked for both on 29 November 2026, built in the app's existing look without waiting for mock-ups. The equalizer must be off by default, have a preamp, presets and Custom, never clip, sound the same on every device, apply changes at once without a gap, and be remembered per device. Crossfade must be off by default and must not break anything ADR android-0003 fixed: gapless playback, the play log, queue edits, pause, seek, skip, Repeat One, the sleep timer's fade, handoff, downloads, Android Auto, widgets, the notification and audio focus.

ExoPlayer has no crossfade. Media3 1.11 does give each audio processor the song (period) and position of the audio passing through (`AudioProcessor.StreamMetadata`), checked in the 1.11.1 classes: `DefaultAudioSink.setupAudioProcessors` flushes the processors with the period's uid, the timeline and the position each time a stream starts, and `MediaCodecAudioRenderer` passes the timeline and period to the sink.

## Decision

### One audio step for both
`EncoreAudioProcessor` is added to every player this device plays through (`DefaultAudioSink.Builder.setAudioProcessors`, through a `DefaultRenderersFactory` in PlaybackService). It takes 16-bit or float PCM. Other formats are not active for it and pass through untouched. Inside it, in order:
1. **The equalizer** (`Equalizer.kt`): ten peaking filters (RBJ cookbook, Q = 1.414, one octave) at 31 Hz to 16 kHz, from -12 to +12 dB, in doubles, transposed direct form II. A band closer than 0.45 of the sample rate to Nyquist is left out (16 kHz at 32 kHz). Presets plus Custom; moving a band makes Custom from the bands shown.
2. **No clipping, two ways.** Headroom: when the bands lift the curve above 0 dB anywhere (checked on a 240-point log grid), the whole curve comes down by that much, so the bands alone never make the loudest point louder. A positive preamp, or a sum the grid missed, meets a peak limiter: instant attack, 80 ms release, linked across channels, ceiling -0.2 dBFS. No sample can leave above the ceiling.
3. **Changes at once, no gap, no click.** The processor is always active for PCM, so switching the equalizer on or off never reconfigures (or flushes) the audio path. A new curve takes over from the old one with a 30 ms crossfade between them, and keeps the filters' memory where the bands are the same. It is heard after the audio already buffered, about a quarter of a second.
4. **Off or flat is bit-exact.** When the equalizer is off, or on with every band and the preamp at 0 dB, with no fade on the song and the limiter at rest, the bytes are copied as they are.
5. **The crossfade's curves**, by position in the song (below).

The settings belong to the device, not to a profile, because they describe its speakers and headphones (`AudioEffects`, preferences file `audio-effects`). No core change. Music on a TV or a Cast receiver never passes through this step. The Equalizer page says so when music is playing elsewhere (a TV, Cast, or another Encore device being controlled).

### Crossfade: compared
| Way | For | Against |
| --- | --- | --- |
| **Two players taking turns** (each song on the other player; the session's player swapped at each fade) | No join at all: each song plays whole on one player | The session's player changes at every song: the notification, the lock screen, the car and Bluetooth all see a new player (`MediaSession.setPlayer`, as for Cast, and Cast moves already flicker); two players asking for audio focus take it from each other, so focus has to be juggled; CorePlayback's one-player rules (ADR android-0003: the next song loaded behind, false ends, transcodes reopened from the cache) would each need doing twice; TV moves would have to know which one is current |
| **One player, mixing inside the audio processor** (hold back the end of A, mix it into the start of B) | One player, one session | The processor would have to swallow A's last seconds and give out less audio than it receives. ExoPlayer's position, end of song and next-song events are worked out from the audio sent out, so every position after a fade would be wrong by the fade's length (lyrics, the scrub bar, the play log, the sleep timer's end-of-song stop). Gapless joins with no flush give the processor no clean song boundary |
| **Media3's own helpers** (`CompositionPlayer` in media3-transformer; `GainProcessor` with fades) | Supported code | CompositionPlayer is a different player for editing compositions, not a music queue with a media session. GainProcessor only fades one player's own audio |
| **This device's player as it is, plus a short-lived helper for the old song's last seconds** (chosen) | The session, the queue, the play log, the notification, the car, widgets, audio focus and every ADR android-0003 rule stay exactly as they are: at the fade the song simply finishes early and the next one, already loaded, starts | The join between the two players' copies of A has to be inaudible (below). Uses a second decoder and audio track for a few seconds |

### Crossfade: how it works (`CrossfadeRules`, `Crossfader`)
- **When.** On, on this device's own player, not on Repeat One, with a next song. Not between two songs that follow each other on the same album (the next track, or the first track of the next disc; the same album with unknown track numbers counts as in order). The library can't say which albums are gapless, and live albums, classical works and DJ mixes are albums played in order, so this is read as "inside gapless albums". Shuffle and playlists still crossfade. Not when the sleep timer stops after this song, is fading, or ends within the song's remainder plus the fade plus 15 s. The fade is the chosen length, at most half the next song, and leaves 8 s of the current song for the helper's lead. Under 1 s: none.
- **Readable without asking the server again.** The helper reads the song only from the device: a download, or the rolling cache with the song whole (a transcode through its `#whole` address, ADR android-0003). Otherwise there is no crossfade this time, because on a capped quality a new request is a new transcode on the server.
- **The join.** 7 s before the fade the helper is made (no audio focus, never the session's player), opened 5 s before the fade, at volume 0. 5 s before, it starts. Its position is compared with this player's (the median of five readings 30 ms apart), and it is re-seeked by the measured lag (up to three times) until the two are within 25 ms. The players then commit, the helper first, through two gates the audio threads also check. Each processor swaps the same music over a 40 ms equal-gain ramp at the same point (the helper's point shifted by the measured difference, so they meet in time). If the audio reaches the ramp before the commit, that player rules the join out and the song ends as without crossfade. The deadline is 1.9 s before the join, because the audio runs up to about a second ahead of what is heard. 80 ms after the join this player is silent on the old song and moves to the next one, already loaded. It reports the old song `Finished` with what is still to be heard counted (`listened + fade`), so the play log reads an ordinary finish, never a skip. The next song rises from silence (equal power, sine), and the old one falls on the helper (cosine). Then the helper is released.
- **Anything else ends it.** A pause (a button, a call, unplugging, the sleep timer), a seek, a skip or any other change of song, an error, a handoff, a move to a TV, or the service stopping all do the same: the helper fades out over 200 ms and is released, and this player's gain returns to full over 100 ms. A failure leaves that song to end by itself, gaplessly, as with crossfade off.
- **Audio focus.** Only this device's player holds focus. A pause from focus loss ends the crossfade. Ducking during the fade is expected from the system, which ducks the app's players on Android 8 and later, the helper included; not yet heard on a device.

## Considered
- **Android's `audiofx.Equalizer`**: rejected. Its bands, ranges and sound differ by maker and model, some devices have none, and it follows an audio session rather than the app's own audio path.
- **Pausing the crossfade with the music and carrying on after**: rejected for now. The two players' tracks restart with different delays, and "a pause ends the fade, the next song at full" is easier to predict.
- **A linear (equal-gain) crossfade between songs**: it can't add up above full scale, but it dips about 3 dB in the middle. Equal power is used. Two loud songs can, rarely, sum above full scale during the overlap (the system mixer then limits).

## Consequences
- With crossfade off nothing changes: no helper, no curves, and with the equalizer off the audio is bit-exact.
- A crossfade costs a second decoder and audio track for up to 19 s, reading from the device only.
- No crossfade for a capped-quality song that isn't yet whole in the rolling cache, or with the rolling cache set to Off and no download.
- The join's quality depends on the two players' positions. CI's emulators run with no audio device, so it has to be heard on real phones (the checklist in the review).
- ReplayGain is not applied on Android yet. When it is, it belongs in this step before the equalizer, and it changes nothing above.
- Debug builds log the crossfade's decisions (`Crossfade`); CI keeps them in `device-check/logcat-playback.txt`.
