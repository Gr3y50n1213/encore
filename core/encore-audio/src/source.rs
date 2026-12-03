//! What the engine plays: an item from the core's `stream_for`, and opening its bytes.

use std::fmt;
use std::path::PathBuf;
use std::sync::atomic::{AtomicBool, Ordering};
use std::sync::{Arc, Mutex};

use symphonia::core::io::MediaSource;

use crate::error::{FailKind, Failure};
use crate::http::HttpSource;

/// One song to play.
#[derive(Clone)]
pub struct Item {
    /// The app's name for it (the queue entry's `uid`); every event carries it.
    pub id: i64,
    pub source: Source,
    /// ReplayGain in dB (the song's `track_gain_db` or `album_gain_db`), applied while decoding.
    pub replay_gain_db: Option<f64>,
    /// Where to start, in milliseconds (0: the beginning).
    pub start_ms: i64,
    /// As a next song ([`crate::Engine::set_next`]): how long it fades in over the end of
    /// the song before, in milliseconds (0: a gapless join).
    pub crossfade_ms: i64,
}

impl Item {
    pub fn new(id: i64, source: Source) -> Item {
        Item {
            id,
            source,
            replay_gain_db: None,
            start_ms: 0,
            crossfade_ms: 0,
        }
    }
}

// Hand-written: the source can carry a token.
impl fmt::Debug for Item {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        f.debug_struct("Item")
            .field("id", &self.id)
            .field("source", &self.source)
            .field("replay_gain_db", &self.replay_gain_db)
            .field("start_ms", &self.start_ms)
            .field("crossfade_ms", &self.crossfade_ms)
            .finish()
    }
}

/// Where the bytes are.
#[derive(Clone)]
pub enum Source {
    /// An `http` or `https` address, read as it plays with `Range` requests, sending `headers`
    /// (the media server's sign-in) with each. `certificate_sha256`: a certificate the user
    /// chose to trust for that server, as in `trust_certificate`.
    Http {
        url: String,
        headers: Vec<(String, String)>,
        certificate_sha256: Option<String>,
    },
    /// A file on this computer (a download, or music on the device).
    File(PathBuf),
}

impl Source {
    /// What `stream_for` gives, as it is: an `http(s)` URL with its headers, a `file://` URL,
    /// or a plain path.
    pub fn from_address(address: &str, headers: Vec<(String, String)>) -> Source {
        let lower = address.trim_start().to_ascii_lowercase();
        if lower.starts_with("http://") || lower.starts_with("https://") {
            return Source::Http {
                url: address.trim().to_owned(),
                headers,
                certificate_sha256: None,
            };
        }
        if lower.starts_with("file:")
            && let Some(path) = url::Url::parse(address.trim())
                .ok()
                .and_then(|u| u.to_file_path().ok())
        {
            return Source::File(path);
        }
        Source::File(PathBuf::from(address))
    }
}

// Hand-written: no address, header value or path in any log (they can hold a token or a name).
impl fmt::Debug for Source {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        match self {
            Source::Http { headers, .. } => f
                .debug_struct("Http")
                .field(
                    "headers",
                    &headers.iter().map(|(k, _)| k.as_str()).collect::<Vec<_>>(),
                )
                .finish_non_exhaustive(),
            Source::File(_) => f.write_str("File"),
        }
    }
}

/// Shared by a reader and the engine, so the engine can stop a read that waits on the
/// network, and so the reader can say why it failed (the decoder only sees an I/O error).
#[derive(Debug, Default)]
pub(crate) struct ReaderCtl {
    cancelled: AtomicBool,
    /// The reader is waiting for bytes right now.
    waiting: AtomicBool,
    failure: Mutex<Option<Failure>>,
}

impl ReaderCtl {
    pub(crate) fn cancel(&self) {
        self.cancelled.store(true, Ordering::SeqCst);
    }

    pub(crate) fn is_cancelled(&self) -> bool {
        self.cancelled.load(Ordering::SeqCst)
    }

    pub(crate) fn set_waiting(&self, waiting: bool) {
        self.waiting.store(waiting, Ordering::SeqCst);
    }

    pub(crate) fn is_waiting(&self) -> bool {
        self.waiting.load(Ordering::SeqCst)
    }

    /// Keeps the first reason the reader gave up.
    pub(crate) fn fail(&self, failure: Failure) {
        if let Ok(mut f) = self.failure.lock() {
            f.get_or_insert(failure);
        }
    }

    pub(crate) fn failure(&self) -> Option<Failure> {
        self.failure.lock().ok().and_then(|f| f.clone())
    }
}

/// What helps the decoder find the format.
#[derive(Debug, Default, Clone)]
pub(crate) struct FormatHint {
    pub(crate) extension: Option<String>,
    pub(crate) mime: Option<String>,
}

/// Opens the item's bytes for the decoder.
pub(crate) fn open(
    source: &Source,
    ctl: &Arc<ReaderCtl>,
) -> Result<(Box<dyn MediaSource>, FormatHint), Failure> {
    match source {
        Source::File(path) => {
            let file = std::fs::File::open(path).map_err(|e| {
                // Never the path: it can name a person.
                Failure::new(
                    FailKind::File,
                    match e.kind() {
                        std::io::ErrorKind::NotFound => "The file isn't there any more".to_owned(),
                        std::io::ErrorKind::PermissionDenied => {
                            "Encore isn't allowed to read the file".to_owned()
                        }
                        kind => format!("The file can't be read ({kind})"),
                    },
                )
            })?;
            let hint = FormatHint {
                extension: path
                    .extension()
                    .and_then(|e| e.to_str())
                    .map(str::to_ascii_lowercase),
                mime: None,
            };
            Ok((Box::new(file), hint))
        }
        Source::Http {
            url,
            headers,
            certificate_sha256,
        } => {
            let (reader, mime) =
                HttpSource::open(url, headers, certificate_sha256.as_deref(), Arc::clone(ctl))?;
            let hint = FormatHint {
                extension: extension_of_url(url).or_else(|| {
                    mime.as_deref()
                        .and_then(extension_of_mime)
                        .map(str::to_owned)
                }),
                mime,
            };
            Ok((Box::new(reader), hint))
        }
    }
}

/// The extension at the end of the URL's path, when it has a short one.
fn extension_of_url(address: &str) -> Option<String> {
    let parsed = url::Url::parse(address).ok()?;
    let last = parsed.path_segments()?.next_back()?;
    let (_, ext) = last.rsplit_once('.')?;
    (!ext.is_empty() && ext.len() <= 4 && ext.chars().all(|c| c.is_ascii_alphanumeric()))
        .then(|| ext.to_ascii_lowercase())
}

/// The usual extension for an audio content type.
fn extension_of_mime(mime: &str) -> Option<&'static str> {
    let base = mime.split(';').next()?.trim().to_ascii_lowercase();
    Some(match base.as_str() {
        "audio/mpeg" | "audio/mp3" => "mp3",
        "audio/flac" | "audio/x-flac" => "flac",
        "audio/mp4" | "audio/aac" | "audio/x-m4a" | "audio/m4a" => "m4a",
        "audio/ogg" | "application/ogg" | "audio/vorbis" => "ogg",
        "audio/wav" | "audio/x-wav" | "audio/wave" | "audio/vnd.wave" => "wav",
        _ => return None,
    })
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn addresses_from_stream_for() {
        assert!(matches!(
            Source::from_address("https://music.example.org/Audio/1/stream", vec![]),
            Source::Http { .. }
        ));
        assert!(matches!(
            Source::from_address("HTTP://media.example.org:8096/a.flac", vec![]),
            Source::Http { .. }
        ));
        assert!(matches!(
            Source::from_address("/music/a.flac", vec![]),
            Source::File(_)
        ));
        let file_url = if cfg!(windows) {
            "file:///C:/Music/a%20b.flac"
        } else {
            "file:///music/a%20b.flac"
        };
        match Source::from_address(file_url, vec![]) {
            Source::File(p) => assert!(p.to_string_lossy().ends_with("a b.flac"), "{p:?}"),
            other => panic!("{other:?}"),
        }
    }

    #[test]
    fn nothing_secret_is_printed() {
        let s = Source::from_address(
            "https://music.example.org/stream?api_key=SECRET",
            vec![("X-Emby-Token".into(), "SECRET".into())],
        );
        let printed = format!("{:?}", Item::new(1, s));
        assert!(!printed.contains("SECRET"), "{printed}");
        assert!(printed.contains("X-Emby-Token"), "{printed}");
    }

    #[test]
    fn hints_from_the_address_and_the_content_type() {
        assert_eq!(
            extension_of_url("https://h/Audio/1/stream.FLAC?x=1").as_deref(),
            Some("flac")
        );
        assert_eq!(extension_of_url("https://h/Audio/1/universal"), None);
        assert_eq!(extension_of_mime("audio/mpeg; charset=x"), Some("mp3"));
        assert_eq!(extension_of_mime("text/html"), None);
    }
}
