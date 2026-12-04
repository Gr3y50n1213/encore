# ADR android-0021: a build without Google's libraries

4 December 2026. The owner asked for Encore on F-Droid.

## Decision

A third flavour of the `device` dimension, `foss`, beside `phone` and `tv`. It has the phone
app's ID and code, and none of Google's closed libraries.

- Code that needs them is in `android/app/src/google/kotlin` and `android/wearlink/gms`, added
  to every build except `foss`. `android/app/src/foss/kotlin` holds twins that do nothing:
  `WearBridge` (the Wear OS Data Layer) and `CastTvs` (Google Cast). `main` talks only to those
  two names.
- `src/foss/AndroidManifest.xml` removes the Cast and watch entries.
- The certificate verifier's Kotlin part is compiled from a copy of its source in `foss`,
  because its ready-made library comes from a Maven folder that F-Droid does not accept. The
  other builds keep the library.
- `make check-android` builds `foss` and fails if a Google library appears in it.

## What `foss` lacks

Playing on a Chromecast, and the Wear OS watch link. DLNA, Roku, moving music between the
profile's own devices, Android Auto and the Pebble watchapp work as before.

## Why a flavour, not a build property

F-Droid chooses a flavour by name and its scanner skips other flavours' dependencies. The
existing task names for `phone` and `tv` do not change.

## To keep in step

A new method on a bridge goes into both twins. A new `rustls-platform-verifier-android`
version needs the copied source updated too.
