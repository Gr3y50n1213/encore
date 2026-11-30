//! Why a song could not be played.

use std::fmt;

/// The kind of failure, so the app can choose what to do next.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum FailKind {
    /// The server could not be reached or stopped sending: try again, or another copy
    /// (`stream_fallbacks`).
    Network,
    /// The server refused the sign-in.
    Unauthorized,
    /// The server no longer has the song.
    NotFound,
    /// The server's certificate isn't trusted.
    Certificate,
    /// The audio is of a kind this engine can't play, or it is damaged.
    Unsupported,
    /// A file on this computer can't be read.
    File,
}

/// A failure with a sentence for the person. It never holds an address, a header, a token or a
/// path.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct Failure {
    pub kind: FailKind,
    pub message: String,
}

impl Failure {
    pub fn new(kind: FailKind, message: impl Into<String>) -> Failure {
        Failure {
            kind,
            message: message.into(),
        }
    }

    pub(crate) fn unsupported() -> Failure {
        Failure::new(FailKind::Unsupported, "This audio can't be played")
    }

    pub(crate) fn network(message: impl Into<String>) -> Failure {
        Failure::new(FailKind::Network, message)
    }
}

impl fmt::Display for Failure {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        f.write_str(&self.message)
    }
}

impl std::error::Error for Failure {}
