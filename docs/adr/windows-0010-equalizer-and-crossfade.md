# ADR windows-0010: The equalizer and crossfade in the desktop engine

Date: 3 December 2026
Status: accepted (not yet heard on a computer: see Consequences)

## Context
The owner asked for the Android app's equalizer and crossfade (ADR android-0011) on Windows and Linux. The desktop sound engine (`core/encore-audio`, ADR windows-0001) was built for gapless play and had neither. They must behave as on Android: the same 10 bands, presets, range and preamp, off by default and untouched when off; crossfade off by default, 1 to 12 s, with the same rules and sentences; gapless play, the play log, skip, pause, seek and device changes unharmed.

## Decision

### The equalizer runs in the device callback
`eq.rs` is Android's `Equalizer.kt` in Rust: ten peaking filters (RBJ cookbook, one octave, 31 Hz to 16 kHz) in doubles, a band closer than 0.45 of the sample rate to half of it left out, headroom so the bands alone never raise the loudest point, a peak limiter (instant attack, 80 ms release, -0.2 dBFS) for a positive preamp, and a 30 ms hand-over between the old curve and a new one. It runs in `Sink::render`, after the ring and before the volume, so a change is heard within one device buffer rather than after the ring's three seconds.

Nothing in the callback waits or allocates. `Engine::set_equalizer` works out the filters for the output's rate and publishes them through `EqSlot`, a sequence lock of plain atomics; the callback copies them into memory sized when the output format was set. A design for another rate is ignored until the engine publishes one for the new rate (it does so on every device change). Off, or on and flat, with no hand-over under way and the limiter at rest, the callback leaves the samples alone, bit for bit.

### Crossfade is made by the decoder, in the ring
Android needs a second, short-lived player because ExoPlayer's position comes from the audio it sends out. Here the decoder thread writes the ring and the timeline names each song's stretch of it, so one engine can overlap two songs itself:
- `set_next` takes `crossfade_ms` with the next song. From then, the end of the current song is held back from the ring (`held`, at most the fade's length; the ring is fed from it if it runs below half a second, which only shortens the fade).
- When the current song has been decoded to its end and the next one is open, what is held becomes the overlap: the next song's first samples are mixed with it, falling as cosine and rising as sine (equal power, as on Android), eased toward full scale above 0.95 if the sum is loud. The current song's stretch of the ring ends where the overlap begins, and the next song's starts there.
- Under a second to overlap, or the next song not open by the end: the held samples go on as they are and the join is the usual gapless one. With `crossfade_ms` 0 nothing is held at all, so gapless play is exactly as before.
- The `Ended` event comes as the next song starts to fade in, with `crossfade_ms` and with the overlap counted in `position_ms` and `listened_ms`, so the play log reads one ordinary finish, as Android reports `listened + fade`.
- Taking the next song back (`set_next` again, or `clear_next`) before the overlap is heard gives the first song its held end back. A seek, a new song, a stop or a device change during the fade ends it: the old song's end is dropped and the new one plays at full. A pause pauses both, and the fade carries on with Play (Android ends the fade on a pause, because its two players can't restart together; one engine can).

### The rules and the screens are the app's, as on Android
`crossfade_rules.dart` is `CrossfadeRules.kt` with the same checks and sentences: never between songs that follow each other on the same album, off with Repeat One, before the sleep timer stops, when the music plays elsewhere, shorter for short songs (including Android's 8 s limit, so both apps fade the same songs alike). The player asks them when it sets the next song (the core's `Preload`, 20 s before the end), sets the next song again when the answer changes, and keeps the "Last crossfade" sentence. The settings belong to the computer, in `preferences.json`, like the volume. Settings > Playback and lyrics has an Equalizer row (its own page: switch, curve, presets, ten bands, preamp, Reset to flat) and the crossfade switch, length, last crossfade and explanation, in Android's words.

## Alternatives considered
- **The equalizer before the ring (in the decoder):** no real-time constraints, but every change would be heard three seconds late.
- **A lock (or `try_lock`) to hand the filters over:** a missed lock would mean either silence or a late change; the atomics never miss.
- **Two engines taking turns, as Android's helper player:** two outputs, two clocks to line up, and the media controls and play log would have to follow two players. The ring already knows where each song is.
- **The rules in the Rust core:** behaviour belongs in the core (AGENTS), but Android keeps these rules in its app (ADR android-0011), the widget tests here cannot load the core, and two copies of the same short rules are easy to compare. Moving both apps' copies into the core later changes nothing above.

## Consequences
- The Dart-facing API gains `AudioPlayer.set_equalizer`, a `crossfade_ms` argument to `AudioPlayer.set_next` and `AudioEvent.crossfade_ms`; the bindings are regenerated by the core workflow.
- Holding a 12 s fade back keeps up to 12 s of decoded sound in memory (about 4.6 MB at 48 kHz stereo) and starts decoding that much earlier; a song set less than the fade plus the buffer before its end fades for less.
- Equalizer changes cost one atomic read per device buffer when nothing changed; with it on, ten filters per channel in doubles.
- The recap's snippets run on an engine of their own (ADR windows-0009) and are not equalized.
- Not heard yet: CI has no speakers. The engine's tests check the filters and the mix sample by sample; the owner should listen to a crossfade and a few presets on a real computer.
- To undo: revert the commits. Nothing stored changes but six keys in `preferences.json`, which an older app ignores.
