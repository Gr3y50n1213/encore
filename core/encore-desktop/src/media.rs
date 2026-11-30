//! The system's media controls. The app tells them what is playing; they tell the
//! app which key or button was pressed.

use std::sync::Arc;

use crate::DesktopError;

#[cfg(target_os = "linux")]
#[path = "media_linux.rs"]
mod system;
#[cfg(target_os = "windows")]
#[path = "media_windows.rs"]
mod system;
#[cfg(not(any(target_os = "linux", target_os = "windows")))]
mod system {
    use super::{CommandHandler, MediaStatus, MediaTrack};
    use crate::DesktopError;

    #[derive(Debug)]
    pub(super) struct Controls;

    impl Controls {
        pub(super) fn start(_: &str, _: CommandHandler) -> Result<Self, DesktopError> {
            Err(DesktopError::Unavailable(
                "This system has no media controls the app uses".into(),
            ))
        }

        pub(super) fn set_track(&self, _: Option<&MediaTrack>) -> Result<(), DesktopError> {
            Ok(())
        }

        pub(super) fn set_status(&self, _: &MediaStatus) -> Result<(), DesktopError> {
            Ok(())
        }

        pub(super) fn seeked(&self, _: i64) -> Result<(), DesktopError> {
            Ok(())
        }

        pub(super) fn address(&self) -> String {
            String::new()
        }
    }
}

/// The song to show.
#[derive(Debug, Clone, Default, PartialEq, Eq)]
pub struct MediaTrack {
    /// The queue entry's `uid`: it names the track to MPRIS.
    pub id: i64,
    pub title: String,
    pub artist: String,
    pub album: String,
    /// A picture file on this computer. Never a server's address: other programs read
    /// what is told here.
    pub art_path: Option<String>,
    pub duration_ms: i64,
}

#[derive(Debug, Clone, Copy, Default, PartialEq, Eq)]
pub enum PlayState {
    #[default]
    Stopped,
    Playing,
    Paused,
}

#[derive(Debug, Clone, Copy, Default, PartialEq, Eq)]
pub enum MediaRepeat {
    #[default]
    Off,
    All,
    One,
}

/// How the player stands. Send it when anything but the passing of time changes it,
/// and now and then while playing.
#[derive(Debug, Clone, Default, PartialEq)]
pub struct MediaStatus {
    pub state: PlayState,
    pub position_ms: i64,
    pub can_next: bool,
    pub can_previous: bool,
    pub shuffle: bool,
    pub repeat: MediaRepeat,
    /// 0 to 1.
    pub volume: f64,
}

/// A media key or a system control.
#[derive(Debug, Clone, Copy, PartialEq)]
pub enum MediaCommand {
    Play,
    Pause,
    PlayPause,
    Stop,
    Next,
    Previous,
    /// To this position in the song.
    SeekTo(i64),
    /// This far from where it is (negative: back).
    SeekBy(i64),
    SetShuffle(bool),
    SetRepeat(MediaRepeat),
    SetVolume(f64),
    /// Bring the app's window forward.
    Raise,
    Quit,
}

pub(crate) type CommandHandler = Arc<dyn Fn(MediaCommand) + Send + Sync>;

/// One per app, for as long as it runs. Dropping it takes the app off the system's
/// controls.
#[derive(Debug)]
pub struct MediaControls {
    system: system::Controls,
}

impl MediaControls {
    /// `app_name` is the name the system shows. On Windows the app's window must exist.
    /// `on_command` is called from the system's threads.
    pub fn start(
        app_name: &str,
        on_command: impl Fn(MediaCommand) + Send + Sync + 'static,
    ) -> Result<Self, DesktopError> {
        Ok(Self {
            system: system::Controls::start(app_name, Arc::new(on_command))?,
        })
    }

    /// The song being played, or `None` when there is none.
    pub fn set_track(&self, track: Option<&MediaTrack>) -> Result<(), DesktopError> {
        self.system.set_track(track)
    }

    pub fn set_status(&self, status: &MediaStatus) -> Result<(), DesktopError> {
        self.system.set_status(status)
    }

    /// The position jumped (a seek).
    pub fn seeked(&self, position_ms: i64) -> Result<(), DesktopError> {
        self.system.seeked(position_ms)
    }

    /// Where the system finds the app: the MPRIS bus name, or "SMTC".
    pub fn address(&self) -> String {
        self.system.address()
    }
}
