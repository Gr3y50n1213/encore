# ADR windows-0001: The Windows and Linux app's foundations and its audio engine

Date: 30 November 2026
Status: accepted

## Context
Stages D1 and D2 of `docs/plan-desktop.md` (plan sections 2, 8 and 9): a Flutter app over the core, and a Rust audio engine that plays what `stream_for` gives. The libraries approved with the plan: Symphonia, cpal, Riverpod, go_router, flutter_rust_bridge, Inter and Material Symbols.

## Decision

### The app (`flutter/`)
- Flutter 3.50.1. CI downloads the official release archive and checks its published SHA-256; no third-party setup action. Dependencies are exact versions with a committed `pubspec.lock`.
- The core is built by CMake as part of `flutter build` and `flutter run` (`flutter/encore_core.cmake`: Cargo's release build of `encore-dart`, installed into the bundle). No extra build tool (cargokit) is vendored. The Windows bundle carries the Visual C++ runtime.
- `integration_test` (part of the Flutter SDK) is a development dependency beyond the approved list: it starts the built app in CI and checks that the first screen shows the core's text and that the engine plays through the bundle.
- The window's native title is the one place the product name is typed, because it is set before the core loads (ADR core-0001 otherwise).

### The engine (`core/encore-audio`)
- Three threads: one decodes into a ring buffer (3 s), the sound device takes from it, one watches how far it got and sends events. Next songs are opened on a short-lived thread of their own. The device callback never waits; volume and pause are applied there.
- **Gapless:** the next song's samples follow the last one's in the same ring, with Symphonia trimming encoder delay and padding. When both have the same rate, the resampler runs on across the join.
- **Resampling** to the device's rate is a windowed-sinc filter written in the crate (no resampling library is approved).
- **ReplayGain** is a per-song factor, held to -24 to +12 dB as on Android, with a soft limit when boosting. Whether to use the album or track gain is the app's choice (ADR android-0012 has the rule).
- **Streams** are one `GET` with `Range`, read ahead, retried from the same byte, using the core's TLS settings (the system's verifier and a trusted fingerprint). Redirects are followed by the engine: the sign-in headers never go to another host, and HTTPS never becomes HTTP.
- **Tickets:** `load` and `set_next` return a number that every event carries, so a late event can't be taken for the new song.
- **Output:** cpal's default host and device, reopened when it goes away or changes format. A "silent" output keeps real time without a device, and an output driven by hand lets tests compare samples.
- `reqwest`, `tokio` and `url` are the core's own HTTP libraries, used again here.

## Alternatives considered
- GStreamer or libmpv: ruled out by the plan (section 2).
- A resampling crate (rubato): not approved; the filter here is small and tested against ideal tones.
- `encore-sources`' ranged reader for streams: it fetches whole blocks and holds a transcode back until it is complete, so playback would start late.

## Consequences
- **No Opus:** Symphonia 0.6 has no Opus decoder. The app asks for AAC transcodes and leaves `opus` out of the direct-play containers; an Opus file in an Ogg container fails as unsupported.
- AAC in MP4 plays with its encoder delay (a few tens of milliseconds of near silence), because the reader does not report it. MP3, Vorbis, FLAC, ALAC and WAV join exactly.
- A new next song set in the last quarter second before a join is too late for that join.
- On Linux the app needs the system's ALSA library (LGPL, linked dynamically, not shipped) and GTK 3.
- CI proves the samples, the events and that the app starts; how it sounds, device changes and sleep and wake need a real computer.
