//! Everything under `api` is what flutter_rust_bridge exposes to Dart.
//! Each function forwards to `encore-core` (and `audio` to `encore-audio`, the
//! desktop player), so Dart, Swift and Kotlin get the
//! same behaviour from the same code.

pub mod audio;
pub mod core;
pub mod desktop;
pub mod hello;
