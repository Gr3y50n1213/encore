//! The desktop audio engine for Windows and Linux (Symphonia to decode, cpal to output).
//!
//! Plan sections 2 and 8; stage D2 of docs/plan-desktop.md; docs/adr/windows-0001. The Windows
//! and Linux track owns this crate (docs/ROADMAP.md, the track table).
//!
//! The core owns the queue and the play log. This engine plays what the app hands it (the
//! address and headers from `stream_for`, or a file) and says what happened:
//!
//! - [`Engine::load`] plays a song; [`Engine::set_next`] gets the following one ready, and the
//!   engine moves on to it without a gap.
//! - [`Engine::seek`], [`Engine::pause`], [`Engine::set_volume`]; ReplayGain per [`Item`].
//! - [`Engine::set_equalizer`]: the 10-band equalizer; [`Item::crossfade_ms`]: a crossfade
//!   into the next song (docs/adr/windows-0010).
//! - [`Event`]s say when a song is ready, started, how far it is, when it ended or failed.
//!
//! Inside: a decoder thread reads and decodes into a ring buffer, the sound device takes from
//! the ring, and a third thread watches how far it has got and sends the events.
//!
//! Nothing here logs or prints an address, a header or a file path.

#![forbid(unsafe_code)]

mod decode;
mod engine;
mod eq;
mod error;
mod gain;
mod http;
mod output;
mod pipe;
mod remix;
mod resample;
mod ring;
mod source;
#[cfg(any(target_os = "windows", target_os = "linux"))]
mod system;
mod worker;

pub use engine::{Engine, EngineConfig, Event, OutputKind, Status};
pub use eq::{EQ_BANDS, EQ_CENTERS_HZ, EQ_MAX_DB, EQ_MIN_DB, EqSettings};
pub use error::{FailKind, Failure};
pub use output::{ManualOutput, OutputFormat};
pub use source::{Item, Source};

/// The containers the engine plays as they are, for `set_playback_capabilities`.
///
/// No `opus`: the decoder has none. An Opus stream in an `ogg` file fails with
/// [`FailKind::Unsupported`]; ask the server for an AAC transcode then.
pub const DIRECT_PLAY_CONTAINERS: [&str; 7] = ["flac", "mp3", "m4a", "aac", "alac", "ogg", "wav"];
