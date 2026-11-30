//! What only the Windows and Linux app asks of its system (stage D3 of
//! docs/plan-desktop.md, docs/adr/windows-0002):
//!
//! - [`SecretStore`]: sign-in tokens in Windows Credential Manager or the Linux
//!   Secret Service, never in a file of the app's own.
//! - [`MediaControls`]: what is playing, told to the system, and the media keys and
//!   system controls told back (SMTC on Windows, MPRIS on Linux).
//! - [`free_bytes`]: the room left for downloads.
//! - [`network_reachable`]: whether there is a network that leads anywhere.
//!
//! On any other system every call answers [`DesktopError::Unavailable`].
//!
//! No error message ever holds a secret or a server's address.

mod media;
mod network;
mod secrets;
mod space;

pub use media::{MediaCommand, MediaControls, MediaRepeat, MediaStatus, MediaTrack, PlayState};
pub use network::network_reachable;
pub use secrets::SecretStore;
pub use space::free_bytes;

/// Why the system could not do it. The sentence is safe to show and to log.
#[derive(Debug, Clone, PartialEq, Eq)]
pub enum DesktopError {
    /// The system has no such service here (no keyring, no session bus, no window).
    Unavailable(String),
    /// The service is there and said no.
    Failed(String),
}

impl std::fmt::Display for DesktopError {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        match self {
            DesktopError::Unavailable(why) | DesktopError::Failed(why) => f.write_str(why),
        }
    }
}

impl std::error::Error for DesktopError {}
