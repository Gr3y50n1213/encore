//! The desktop audio engine for Dart (`core/encore-audio`, stage D2 of
//! docs/plan-desktop.md). Like the rest of `api`, it only forwards.
//!
//! Play what `stream_for` gives, listen to `events`, and report to the core as every
//! player does (docs/core/CORE-API.md, "Playback reporting"). Every `load` and
//! `set_next` returns a ticket, and every event about a song carries it.

use std::sync::{Arc, Mutex};

use encore_audio::{Engine, EngineConfig, EqSettings, Event, FailKind, Item, OutputKind, Source};
use flutter_rust_bridge::frb;

use crate::api::core::StreamInfo;
use crate::frb_generated::StreamSink;
use crate::listener::{Listener, held};

/// Where the sound goes.
#[derive(Debug)]
pub enum AudioOutput {
    /// The computer's default sound output.
    System,
    /// No device: sound is taken at the clock's pace and thrown away (tests).
    Silent,
}

#[derive(Debug)]
pub enum AudioEventKind {
    /// The song opened (after `load` or `set_next`).
    Ready,
    /// Its sound started.
    Started,
    /// About twice a second while playing, and after a seek or a pause.
    Position,
    /// Playing but waiting for sound, or no longer (`buffering`).
    Buffering,
    /// Played to its end. A next song set in time is already playing.
    Ended,
    /// Can't be played, or stopped part way (`failure`, `message`).
    Failed,
    /// The next song can't be opened; the current one plays on.
    NextFailed,
    /// The sound output came or went (`available`, `message`).
    Output,
}

#[derive(Debug)]
pub enum AudioFailKind {
    Network,
    Unauthorized,
    NotFound,
    Certificate,
    Unsupported,
    File,
}

/// One event. Which fields mean something depends on `kind`; the rest are zero,
/// false or null. `message` is safe to show and to log.
#[derive(Debug)]
pub struct AudioEvent {
    pub kind: AudioEventKind,
    /// What `load` or `set_next` returned (0 for `Output`).
    pub ticket: i64,
    /// The id given to `load` or `set_next` (the queue entry's `uid`).
    pub id: i64,
    pub position_ms: i64,
    /// Sound actually played, for `playback_progress` and `playback_ended`.
    pub listened_ms: i64,
    /// `Ended`: how long the song's end overlapped the next song's start (a crossfade; 0: a
    /// gapless join). It is counted in `position_ms` and `listened_ms`.
    pub crossfade_ms: i64,
    pub duration_ms: Option<i64>,
    pub buffering: bool,
    pub available: bool,
    pub failure: Option<AudioFailKind>,
    pub message: Option<String>,
}

/// The song being heard (or opened), right now.
#[derive(Debug)]
pub struct AudioStatus {
    pub ticket: i64,
    pub id: i64,
    pub position_ms: i64,
    pub listened_ms: i64,
    pub duration_ms: Option<i64>,
    pub playing: bool,
    pub buffering: bool,
}

/// One per app. `dispose` in Dart stops the sound.
#[frb(opaque)]
pub struct AudioPlayer {
    engine: Engine,
    listener: Arc<Mutex<Listener>>,
}

/// What the engine plays as it is, for `set_playback_capabilities` (with
/// `TranscodeCodec.aac`).
#[frb(sync)]
pub fn audio_direct_play_containers() -> Vec<String> {
    encore_audio::DIRECT_PLAY_CONTAINERS
        .iter()
        .map(|c| (*c).to_owned())
        .collect()
}

fn item(
    id: i64,
    stream: StreamInfo,
    replay_gain_db: Option<f64>,
    start_ms: i64,
    certificate_sha256: Option<String>,
) -> Item {
    let headers = stream
        .headers
        .into_iter()
        .map(|h| (h.name, h.value))
        .collect();
    let mut source = Source::from_address(&stream.url, headers);
    if let Source::Http {
        certificate_sha256: pin,
        ..
    } = &mut source
    {
        *pin = certificate_sha256;
    }
    let mut item = Item::new(id, source);
    item.replay_gain_db = replay_gain_db;
    item.start_ms = start_ms;
    item
}

impl AudioPlayer {
    /// A missing sound output is not an error: it arrives as an `Output` event, and
    /// the engine keeps looking.
    #[frb(sync)]
    pub fn create(output: AudioOutput) -> Result<AudioPlayer, String> {
        let listener = Arc::new(Mutex::new(Listener::default()));
        let for_engine = Arc::clone(&listener);
        let output = match output {
            AudioOutput::System => OutputKind::System,
            AudioOutput::Silent => OutputKind::Silent(Default::default()),
        };
        let engine = Engine::new(EngineConfig::default(), output, move |event| {
            held(&for_engine).tell(to_dart(event));
        })
        .map_err(|e| format!("The audio engine can't start ({})", e.kind()))?;
        Ok(AudioPlayer { engine, listener })
    }

    /// One stream at a time: calling this again replaces the previous stream. Events
    /// from before the first call arrive on it.
    pub fn events(&self, sink: StreamSink<AudioEvent>) {
        let mut listener = held(&self.listener);
        listener.sink = Some(sink);
        for event in std::mem::take(&mut listener.waiting) {
            listener.tell(event);
        }
    }

    /// Close the events stream (it reports done).
    #[frb(sync)]
    pub fn stop_events(&self) {
        held(&self.listener).sink = None;
    }

    /// Plays `stream` (or gets it ready, paused) in place of anything else, from
    /// `start_ms`. `replay_gain_db` is the song's track or album gain, or null.
    /// `certificate_sha256`: a certificate the user chose to trust for that server.
    #[frb(sync)]
    pub fn load(
        &self,
        id: i64,
        stream: StreamInfo,
        replay_gain_db: Option<f64>,
        start_ms: i64,
        certificate_sha256: Option<String>,
        play: bool,
    ) -> i64 {
        let item = item(id, stream, replay_gain_db, start_ms, certificate_sha256);
        self.engine.load(item, play) as i64
    }

    /// The song to follow without a gap (on the core's `Preload` event). Replaces an
    /// earlier next song. Ignored when nothing is loaded. `crossfade_ms` above 0: it fades
    /// in over the end of the current song for that long, at most 12 s (ADR windows-0010);
    /// the join is gapless when less than a second can overlap.
    #[frb(sync)]
    pub fn set_next(
        &self,
        id: i64,
        stream: StreamInfo,
        replay_gain_db: Option<f64>,
        certificate_sha256: Option<String>,
        crossfade_ms: i64,
    ) -> i64 {
        let mut item = item(id, stream, replay_gain_db, 0, certificate_sha256);
        item.crossfade_ms = crossfade_ms.max(0);
        // A song given always gets a ticket.
        self.engine.set_next(Some(item)).map_or(0, |t| t as i64)
    }

    #[frb(sync)]
    pub fn clear_next(&self) {
        self.engine.set_next(None);
    }

    #[frb(sync)]
    pub fn play(&self) {
        self.engine.play();
    }

    #[frb(sync)]
    pub fn pause(&self) {
        self.engine.pause();
    }

    #[frb(sync)]
    pub fn seek(&self, position_ms: i64) {
        self.engine.seek(position_ms);
    }

    /// The volume control's position, 0 to 1.
    #[frb(sync)]
    pub fn set_volume(&self, level: f64) {
        self.engine.set_volume(level as f32);
    }

    /// The 10-band equalizer (31 Hz to 16 kHz), heard at once: `gains_db` are the ten
    /// bands and `preamp_db` the preamp, each -12 to +12 dB. Off, or on and flat, the
    /// sound is untouched. Missing bands count as 0 dB.
    #[frb(sync)]
    pub fn set_equalizer(&self, enabled: bool, gains_db: Vec<f64>, preamp_db: f64) {
        let mut settings = EqSettings {
            enabled,
            preamp_db,
            ..EqSettings::default()
        };
        for (band, db) in settings.gains_db.iter_mut().zip(gains_db) {
            *band = db;
        }
        self.engine.set_equalizer(settings);
    }

    /// Stops and forgets both songs.
    #[frb(sync)]
    pub fn stop(&self) {
        self.engine.stop();
    }

    /// Null when nothing is loaded.
    #[frb(sync)]
    pub fn status(&self) -> Option<AudioStatus> {
        self.engine.status().map(|s| AudioStatus {
            ticket: s.ticket as i64,
            id: s.id,
            position_ms: s.position_ms,
            listened_ms: s.listened_ms,
            duration_ms: s.duration_ms,
            playing: s.playing,
            buffering: s.buffering,
        })
    }
}

fn kind_of(kind: FailKind) -> AudioFailKind {
    match kind {
        FailKind::Network => AudioFailKind::Network,
        FailKind::Unauthorized => AudioFailKind::Unauthorized,
        FailKind::NotFound => AudioFailKind::NotFound,
        FailKind::Certificate => AudioFailKind::Certificate,
        FailKind::Unsupported => AudioFailKind::Unsupported,
        FailKind::File => AudioFailKind::File,
    }
}

fn to_dart(event: Event) -> AudioEvent {
    let mut out = AudioEvent {
        kind: AudioEventKind::Output,
        ticket: 0,
        id: 0,
        position_ms: 0,
        listened_ms: 0,
        crossfade_ms: 0,
        duration_ms: None,
        buffering: false,
        available: false,
        failure: None,
        message: None,
    };
    let (kind, ticket, id) = match event {
        Event::Ready {
            ticket,
            id,
            duration_ms,
        } => {
            out.duration_ms = duration_ms;
            (AudioEventKind::Ready, ticket, id)
        }
        Event::Started { ticket, id } => (AudioEventKind::Started, ticket, id),
        Event::Position {
            ticket,
            id,
            position_ms,
            listened_ms,
            duration_ms,
        } => {
            out.position_ms = position_ms;
            out.listened_ms = listened_ms;
            out.duration_ms = duration_ms;
            (AudioEventKind::Position, ticket, id)
        }
        Event::Buffering {
            ticket,
            id,
            buffering,
        } => {
            out.buffering = buffering;
            (AudioEventKind::Buffering, ticket, id)
        }
        Event::Ended {
            ticket,
            id,
            position_ms,
            listened_ms,
            crossfade_ms,
        } => {
            out.position_ms = position_ms;
            out.listened_ms = listened_ms;
            out.crossfade_ms = crossfade_ms;
            (AudioEventKind::Ended, ticket, id)
        }
        Event::Failed {
            ticket,
            id,
            failure,
            position_ms,
            listened_ms,
        } => {
            out.failure = Some(kind_of(failure.kind));
            out.message = Some(failure.message);
            out.position_ms = position_ms;
            out.listened_ms = listened_ms;
            (AudioEventKind::Failed, ticket, id)
        }
        Event::NextFailed {
            ticket,
            id,
            failure,
        } => {
            out.failure = Some(kind_of(failure.kind));
            out.message = Some(failure.message);
            (AudioEventKind::NextFailed, ticket, id)
        }
        Event::Output { available, message } => {
            out.available = available;
            out.message = message;
            (AudioEventKind::Output, 0, 0)
        }
    };
    out.kind = kind;
    out.ticket = ticket as i64;
    out.id = id;
    out
}
