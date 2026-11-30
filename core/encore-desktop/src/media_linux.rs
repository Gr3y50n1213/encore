//! MPRIS 2 (specifications.freedesktop.org/mpris-spec) on the session bus.

use std::collections::HashMap;
use std::time::Instant;

use zbus::object_server::{InterfaceRef, SignalEmitter};
use zbus::zvariant::{ObjectPath, OwnedValue, Value};
use zbus::{Connection, connection, interface};

use super::{CommandHandler, MediaCommand, MediaRepeat, MediaStatus, MediaTrack, PlayState};
use crate::DesktopError;

const PATH: &str = "/org/mpris/MediaPlayer2";
const NAME: &str = "org.mpris.MediaPlayer2.encore";
const NO_TRACK: &str = "/org/mpris/MediaPlayer2/TrackList/NoTrack";

struct Root {
    app_name: String,
    tell: CommandHandler,
}

#[interface(name = "org.mpris.MediaPlayer2")]
impl Root {
    fn raise(&self) {
        (self.tell)(MediaCommand::Raise);
    }

    fn quit(&self) {
        (self.tell)(MediaCommand::Quit);
    }

    #[zbus(property)]
    fn can_quit(&self) -> bool {
        true
    }

    /// The app can't bring its own window forward yet.
    #[zbus(property)]
    fn can_raise(&self) -> bool {
        false
    }

    #[zbus(property)]
    fn has_track_list(&self) -> bool {
        false
    }

    #[zbus(property)]
    fn identity(&self) -> String {
        self.app_name.clone()
    }

    /// The desktop file's name, which the Linux bundle's installer gives (stage D6).
    #[zbus(property)]
    fn desktop_entry(&self) -> String {
        "encore".into()
    }

    #[zbus(property)]
    fn supported_uri_schemes(&self) -> Vec<String> {
        Vec::new()
    }

    #[zbus(property)]
    fn supported_mime_types(&self) -> Vec<String> {
        Vec::new()
    }
}

struct Player {
    tell: CommandHandler,
    track: Option<MediaTrack>,
    status: MediaStatus,
    /// When `status.position_ms` was true.
    at: Instant,
}

fn track_path(id: i64) -> String {
    format!("/uk/gcartee/encore/track/{}", id.max(0))
}

/// A `file:` address for a path, percent-encoded.
fn file_uri(path: &str) -> String {
    let mut out = String::from("file://");
    for b in path.bytes() {
        if b.is_ascii_alphanumeric() || b"/-_.~".contains(&b) {
            out.push(char::from(b));
        } else {
            out.push_str(&format!("%{b:02X}"));
        }
    }
    out
}

fn owned(value: Value<'_>) -> Option<OwnedValue> {
    value.try_to_owned().ok()
}

impl Player {
    fn position_us(&self) -> i64 {
        let mut ms = self.status.position_ms;
        if self.status.state == PlayState::Playing {
            ms = ms.saturating_add(i64::try_from(self.at.elapsed().as_millis()).unwrap_or(0));
        }
        if let Some(t) = &self.track
            && t.duration_ms > 0
        {
            ms = ms.min(t.duration_ms);
        }
        ms.max(0).saturating_mul(1000)
    }
}

#[interface(name = "org.mpris.MediaPlayer2.Player")]
impl Player {
    fn next(&self) {
        (self.tell)(MediaCommand::Next);
    }

    fn previous(&self) {
        (self.tell)(MediaCommand::Previous);
    }

    fn pause(&self) {
        (self.tell)(MediaCommand::Pause);
    }

    fn play_pause(&self) {
        (self.tell)(MediaCommand::PlayPause);
    }

    fn stop(&self) {
        (self.tell)(MediaCommand::Stop);
    }

    fn play(&self) {
        (self.tell)(MediaCommand::Play);
    }

    /// Microseconds.
    fn seek(&self, offset: i64) {
        (self.tell)(MediaCommand::SeekBy(offset / 1000));
    }

    fn set_position(&self, track_id: ObjectPath<'_>, position: i64) {
        // A position for a song that has gone is ignored, as the specification says.
        let current = self.track.as_ref().map(|t| track_path(t.id));
        if current.as_deref() == Some(track_id.as_str()) && position >= 0 {
            (self.tell)(MediaCommand::SeekTo(position / 1000));
        }
    }

    fn open_uri(&self, _uri: String) {}

    #[zbus(signal)]
    async fn seeked(emitter: &SignalEmitter<'_>, position: i64) -> zbus::Result<()>;

    #[zbus(property)]
    fn playback_status(&self) -> String {
        match self.status.state {
            PlayState::Playing => "Playing",
            PlayState::Paused => "Paused",
            PlayState::Stopped => "Stopped",
        }
        .into()
    }

    #[zbus(property)]
    fn loop_status(&self) -> String {
        match self.status.repeat {
            MediaRepeat::Off => "None",
            MediaRepeat::All => "Playlist",
            MediaRepeat::One => "Track",
        }
        .into()
    }

    #[zbus(property)]
    fn set_loop_status(&mut self, value: String) {
        let repeat = match value.as_str() {
            "Playlist" => MediaRepeat::All,
            "Track" => MediaRepeat::One,
            _ => MediaRepeat::Off,
        };
        (self.tell)(MediaCommand::SetRepeat(repeat));
    }

    #[zbus(property)]
    fn rate(&self) -> f64 {
        1.0
    }

    #[zbus(property)]
    fn set_rate(&mut self, _value: f64) {}

    #[zbus(property)]
    fn minimum_rate(&self) -> f64 {
        1.0
    }

    #[zbus(property)]
    fn maximum_rate(&self) -> f64 {
        1.0
    }

    #[zbus(property)]
    fn shuffle(&self) -> bool {
        self.status.shuffle
    }

    #[zbus(property)]
    fn set_shuffle(&mut self, value: bool) {
        (self.tell)(MediaCommand::SetShuffle(value));
    }

    #[zbus(property)]
    fn metadata(&self) -> HashMap<String, OwnedValue> {
        let mut out = HashMap::new();
        let mut put = |key: &str, value: Value<'_>| {
            if let Some(v) = owned(value) {
                out.insert(key.to_owned(), v);
            }
        };
        let Some(t) = &self.track else {
            if let Ok(path) = ObjectPath::try_from(NO_TRACK) {
                put("mpris:trackid", Value::from(path));
            }
            return out;
        };
        if let Ok(path) = ObjectPath::try_from(track_path(t.id)) {
            put("mpris:trackid", Value::from(path));
        }
        put(
            "mpris:length",
            Value::from(t.duration_ms.saturating_mul(1000)),
        );
        put("xesam:title", Value::from(t.title.as_str()));
        put("xesam:artist", Value::from(vec![t.artist.clone()]));
        put("xesam:album", Value::from(t.album.as_str()));
        if let Some(path) = &t.art_path {
            put("mpris:artUrl", Value::from(file_uri(path)));
        }
        out
    }

    #[zbus(property)]
    fn volume(&self) -> f64 {
        self.status.volume
    }

    #[zbus(property)]
    fn set_volume(&mut self, value: f64) {
        (self.tell)(MediaCommand::SetVolume(value.clamp(0.0, 1.0)));
    }

    #[zbus(property(emits_changed_signal = "false"))]
    fn position(&self) -> i64 {
        self.position_us()
    }

    #[zbus(property)]
    fn can_go_next(&self) -> bool {
        self.status.can_next
    }

    #[zbus(property)]
    fn can_go_previous(&self) -> bool {
        self.status.can_previous
    }

    #[zbus(property)]
    fn can_play(&self) -> bool {
        self.track.is_some()
    }

    #[zbus(property)]
    fn can_pause(&self) -> bool {
        self.track.is_some()
    }

    #[zbus(property)]
    fn can_seek(&self) -> bool {
        self.track.is_some()
    }

    #[zbus(property(emits_changed_signal = "const"))]
    fn can_control(&self) -> bool {
        true
    }
}

pub(super) struct Controls {
    // Fields drop in this order: the interface and the connection while the runtime
    // that drives them still runs.
    player: InterfaceRef<Player>,
    _connection: Connection,
    name: String,
    runtime: tokio::runtime::Runtime,
}

impl std::fmt::Debug for Controls {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        f.debug_struct("Controls")
            .field("name", &self.name)
            .finish_non_exhaustive()
    }
}

fn unavailable(error: impl std::fmt::Display) -> DesktopError {
    DesktopError::Unavailable(format!("The system's media controls can't start ({error})"))
}

async fn serve(name: &str, app_name: &str, tell: &CommandHandler) -> zbus::Result<Connection> {
    connection::Builder::session()?
        .name(name.to_owned())?
        .serve_at(
            PATH,
            Root {
                app_name: app_name.to_owned(),
                tell: tell.clone(),
            },
        )?
        .serve_at(
            PATH,
            Player {
                tell: tell.clone(),
                track: None,
                status: MediaStatus {
                    volume: 1.0,
                    ..MediaStatus::default()
                },
                at: Instant::now(),
            },
        )?
        .build()
        .await
}

impl Controls {
    pub(super) fn start(app_name: &str, tell: CommandHandler) -> Result<Self, DesktopError> {
        let runtime = tokio::runtime::Builder::new_multi_thread()
            .worker_threads(1)
            .enable_all()
            .build()
            .map_err(unavailable)?;
        let (connection, name, player) = runtime.block_on(async {
            let mut name = NAME.to_owned();
            let connection = match serve(&name, app_name, &tell).await {
                Ok(c) => c,
                // A second copy of the app: the specification's instance name.
                Err(_) => {
                    name = format!("{NAME}.instance{}", std::process::id());
                    serve(&name, app_name, &tell).await.map_err(unavailable)?
                }
            };
            let player = connection
                .object_server()
                .interface::<_, Player>(PATH)
                .await
                .map_err(unavailable)?;
            Ok::<_, DesktopError>((connection, name, player))
        })?;
        Ok(Self {
            player,
            _connection: connection,
            name,
            runtime,
        })
    }

    pub(super) fn set_track(&self, track: Option<&MediaTrack>) -> Result<(), DesktopError> {
        let result: zbus::Result<()> = self.runtime.block_on(async {
            let emitter = self.player.signal_emitter();
            let mut player = self.player.get_mut().await;
            if player.track.as_ref() == track {
                return Ok(());
            }
            player.track = track.cloned();
            player.metadata_changed(emitter).await?;
            player.can_play_changed(emitter).await?;
            player.can_pause_changed(emitter).await?;
            player.can_seek_changed(emitter).await
        });
        result.map_err(|e| DesktopError::Failed(e.to_string()))
    }

    pub(super) fn set_status(&self, status: &MediaStatus) -> Result<(), DesktopError> {
        let result: zbus::Result<()> = self.runtime.block_on(async {
            let emitter = self.player.signal_emitter();
            let mut player = self.player.get_mut().await;
            let old = std::mem::replace(&mut player.status, status.clone());
            player.at = Instant::now();
            if old.state != status.state {
                player.playback_status_changed(emitter).await?;
            }
            if old.repeat != status.repeat {
                player.loop_status_changed(emitter).await?;
            }
            if old.shuffle != status.shuffle {
                player.shuffle_changed(emitter).await?;
            }
            if (old.volume - status.volume).abs() > f64::EPSILON {
                player.volume_changed(emitter).await?;
            }
            if old.can_next != status.can_next {
                player.can_go_next_changed(emitter).await?;
            }
            if old.can_previous != status.can_previous {
                player.can_go_previous_changed(emitter).await?;
            }
            Ok(())
        });
        result.map_err(|e| DesktopError::Failed(e.to_string()))
    }

    pub(super) fn seeked(&self, position_ms: i64) -> Result<(), DesktopError> {
        let result: zbus::Result<()> = self.runtime.block_on(async {
            {
                let mut player = self.player.get_mut().await;
                player.status.position_ms = position_ms;
                player.at = Instant::now();
            }
            Player::seeked(
                self.player.signal_emitter(),
                position_ms.saturating_mul(1000),
            )
            .await
        });
        result.map_err(|e| DesktopError::Failed(e.to_string()))
    }

    pub(super) fn address(&self) -> String {
        self.name.clone()
    }
}
