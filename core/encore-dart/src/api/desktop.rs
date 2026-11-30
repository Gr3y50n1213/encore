//! What only the desktop app asks of its system (`core/encore-desktop`, stage D3):
//! tokens in the system's secret store, and the media keys. Like the rest of `api`,
//! it only forwards.

use std::sync::{Arc, Mutex};

use encore_desktop::{
    MediaCommand, MediaControls, MediaRepeat, MediaStatus, MediaTrack, PlayState,
};
use flutter_rust_bridge::frb;

use crate::frb_generated::StreamSink;
use crate::listener::{CommandListener, locked};

/// Sign-in tokens in Windows Credential Manager or the Linux Secret Service. Errors
/// are sentences safe to show and to log.
#[frb(opaque)]
pub struct SystemSecrets {
    inner: encore_desktop::SecretStore,
}

impl SystemSecrets {
    /// `service` names the app's entries apart from other programs'.
    #[frb(sync)]
    pub fn create(service: String) -> SystemSecrets {
        SystemSecrets {
            inner: encore_desktop::SecretStore::new(service),
        }
    }

    /// Keeps `secret` under `key`. An empty secret deletes the entry.
    pub fn store(&self, key: String, secret: String) -> Result<(), String> {
        self.inner.write(&key, &secret).map_err(|e| e.to_string())
    }

    /// Null when there is no entry.
    pub fn fetch(&self, key: String) -> Result<Option<String>, String> {
        self.inner.read(&key).map_err(|e| e.to_string())
    }

    pub fn erase(&self, key: String) -> Result<(), String> {
        self.inner.delete(&key).map_err(|e| e.to_string())
    }
}

/// The bytes free where `path` is (a folder that exists), for `run_downloads`; 0 when
/// the system doesn't say.
pub fn free_space(path: String) -> i64 {
    encore_desktop::free_bytes(&path).map_or(0, |bytes| i64::try_from(bytes).unwrap_or(i64::MAX))
}

/// Whether the system has a default route, or one to any of `servers`; nothing is
/// sent. False is "offline" (`set_connectivity`).
pub fn network_reachable(servers: Vec<String>) -> bool {
    encore_desktop::network_reachable(&servers)
}

#[derive(Debug)]
pub enum DesktopPlayState {
    Stopped,
    Playing,
    Paused,
}

#[derive(Debug)]
pub enum DesktopRepeat {
    Off,
    All,
    One,
}

/// The song to show in the system's media controls.
#[derive(Debug)]
pub struct DesktopTrack {
    pub id: i64,
    pub title: String,
    pub artist: String,
    pub album: String,
    /// A picture file on this computer, never a server's address.
    pub art_path: Option<String>,
    pub duration_ms: i64,
}

#[derive(Debug)]
pub struct DesktopStatus {
    pub state: DesktopPlayState,
    pub position_ms: i64,
    pub can_next: bool,
    pub can_previous: bool,
    pub shuffle: bool,
    pub repeat: DesktopRepeat,
    pub volume: f64,
}

#[derive(Debug)]
pub enum DesktopCommandKind {
    Play,
    Pause,
    PlayPause,
    Stop,
    Next,
    Previous,
    /// To `position_ms`.
    SeekTo,
    /// By `position_ms` (negative: back).
    SeekBy,
    /// `on`.
    SetShuffle,
    /// `repeat`.
    SetRepeat,
    /// `volume`.
    SetVolume,
    Raise,
    Quit,
}

/// A media key or system control. Which fields mean something depends on `kind`.
#[derive(Debug)]
pub struct DesktopMediaCommand {
    pub kind: DesktopCommandKind,
    pub position_ms: i64,
    pub on: bool,
    pub repeat: DesktopRepeat,
    pub volume: f64,
}

/// SMTC on Windows, MPRIS on Linux. One per app; `dispose` in Dart takes the app off
/// the system's controls.
#[frb(opaque)]
pub struct MediaSession {
    controls: MediaControls,
    listener: Arc<Mutex<CommandListener>>,
}

impl MediaSession {
    /// On Windows the app's window must exist. An error says why there are no media
    /// controls here; the app plays on without them.
    pub fn start(app_name: String) -> Result<MediaSession, String> {
        let listener = Arc::new(Mutex::new(CommandListener::default()));
        let for_system = Arc::clone(&listener);
        let controls = MediaControls::start(&app_name, move |command| {
            locked(&for_system).tell(to_dart(command));
        })
        .map_err(|e| e.to_string())?;
        Ok(MediaSession { controls, listener })
    }

    /// One stream at a time: calling this again replaces the previous stream.
    pub fn commands(&self, sink: StreamSink<DesktopMediaCommand>) {
        let mut listener = locked(&self.listener);
        listener.sink = Some(sink);
        for command in std::mem::take(&mut listener.waiting) {
            listener.tell(command);
        }
    }

    /// Close the commands stream (it reports done).
    #[frb(sync)]
    pub fn stop_commands(&self) {
        locked(&self.listener).sink = None;
    }

    /// The song being played, or null when there is none.
    pub fn set_track(&self, track: Option<DesktopTrack>) -> Result<(), String> {
        let track = track.map(|t| MediaTrack {
            id: t.id,
            title: t.title,
            artist: t.artist,
            album: t.album,
            art_path: t.art_path,
            duration_ms: t.duration_ms,
        });
        self.controls
            .set_track(track.as_ref())
            .map_err(|e| e.to_string())
    }

    pub fn set_status(&self, status: DesktopStatus) -> Result<(), String> {
        self.controls
            .set_status(&MediaStatus {
                state: match status.state {
                    DesktopPlayState::Stopped => PlayState::Stopped,
                    DesktopPlayState::Playing => PlayState::Playing,
                    DesktopPlayState::Paused => PlayState::Paused,
                },
                position_ms: status.position_ms,
                can_next: status.can_next,
                can_previous: status.can_previous,
                shuffle: status.shuffle,
                repeat: match status.repeat {
                    DesktopRepeat::Off => MediaRepeat::Off,
                    DesktopRepeat::All => MediaRepeat::All,
                    DesktopRepeat::One => MediaRepeat::One,
                },
                volume: status.volume,
            })
            .map_err(|e| e.to_string())
    }

    /// The position jumped (a seek).
    pub fn seeked(&self, position_ms: i64) -> Result<(), String> {
        self.controls.seeked(position_ms).map_err(|e| e.to_string())
    }

    /// The MPRIS bus name, or "SMTC".
    #[frb(sync)]
    pub fn address(&self) -> String {
        self.controls.address()
    }
}

fn to_dart(command: MediaCommand) -> DesktopMediaCommand {
    let mut out = DesktopMediaCommand {
        kind: DesktopCommandKind::Play,
        position_ms: 0,
        on: false,
        repeat: DesktopRepeat::Off,
        volume: 0.0,
    };
    out.kind = match command {
        MediaCommand::Play => DesktopCommandKind::Play,
        MediaCommand::Pause => DesktopCommandKind::Pause,
        MediaCommand::PlayPause => DesktopCommandKind::PlayPause,
        MediaCommand::Stop => DesktopCommandKind::Stop,
        MediaCommand::Next => DesktopCommandKind::Next,
        MediaCommand::Previous => DesktopCommandKind::Previous,
        MediaCommand::SeekTo(ms) => {
            out.position_ms = ms;
            DesktopCommandKind::SeekTo
        }
        MediaCommand::SeekBy(ms) => {
            out.position_ms = ms;
            DesktopCommandKind::SeekBy
        }
        MediaCommand::SetShuffle(on) => {
            out.on = on;
            DesktopCommandKind::SetShuffle
        }
        MediaCommand::SetRepeat(repeat) => {
            out.repeat = match repeat {
                MediaRepeat::Off => DesktopRepeat::Off,
                MediaRepeat::All => DesktopRepeat::All,
                MediaRepeat::One => DesktopRepeat::One,
            };
            DesktopCommandKind::SetRepeat
        }
        MediaCommand::SetVolume(volume) => {
            out.volume = volume;
            DesktopCommandKind::SetVolume
        }
        MediaCommand::Raise => DesktopCommandKind::Raise,
        MediaCommand::Quit => DesktopCommandKind::Quit,
    };
    out
}
