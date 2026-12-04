# Copied source: rustls-platform-verifier, Android part

`CertificateVerifier.kt` is copied unchanged from
https://github.com/rustls/rustls-platform-verifier at tag `v/0.7.1` (Android component 0.2.0),
under MIT OR Apache-2.0 (`LICENSE-MIT` here). `BuildConfig.kt` is ours.

The `phone` and `tv` builds use that project's ready-made library from its own Maven folder.
F-Droid builds everything from source, so the `foss` build compiles this copy instead.

When `core/Cargo.lock` moves `rustls-platform-verifier-android`, update `libs.versions.toml`
and this copy together.
