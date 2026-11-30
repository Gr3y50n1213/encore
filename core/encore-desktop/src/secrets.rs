//! Sign-in tokens in the system's own store.

use crate::DesktopError;

#[cfg(target_os = "linux")]
#[path = "secrets_linux.rs"]
mod system;
#[cfg(target_os = "windows")]
#[path = "secrets_windows.rs"]
mod system;
#[cfg(not(any(target_os = "linux", target_os = "windows")))]
mod system {
    use crate::DesktopError;

    fn none() -> DesktopError {
        DesktopError::Unavailable("This system has no secret store the app uses".into())
    }

    pub(super) fn write(_: &str, _: &str, _: &str) -> Result<(), DesktopError> {
        Err(none())
    }

    pub(super) fn read(_: &str, _: &str) -> Result<Option<String>, DesktopError> {
        Err(none())
    }

    pub(super) fn delete(_: &str, _: &str) -> Result<(), DesktopError> {
        Err(none())
    }
}

/// The app's entries in the system's secret store. `service` keeps them apart from
/// every other program's (and tests apart from the app's); `key` is the core's
/// `credential_key`.
#[derive(Debug, Clone)]
pub struct SecretStore {
    service: String,
}

impl SecretStore {
    pub fn new(service: impl Into<String>) -> Self {
        Self {
            service: service.into(),
        }
    }

    /// Keeps `secret` under `key`, in place of what was there. An empty secret
    /// deletes the entry.
    pub fn write(&self, key: &str, secret: &str) -> Result<(), DesktopError> {
        check(key)?;
        if secret.is_empty() {
            return system::delete(&self.service, key);
        }
        system::write(&self.service, key, secret)
    }

    /// `None` when there is no entry.
    pub fn read(&self, key: &str) -> Result<Option<String>, DesktopError> {
        check(key)?;
        system::read(&self.service, key)
    }

    /// Deleting what isn't there is not an error.
    pub fn delete(&self, key: &str) -> Result<(), DesktopError> {
        check(key)?;
        system::delete(&self.service, key)
    }
}

/// `#` numbers the parts of a long secret on Windows, so a key may not hold it.
fn check(key: &str) -> Result<(), DesktopError> {
    if key.is_empty() || key.contains(['#', '\0']) {
        return Err(DesktopError::Failed("That isn't a credential key".into()));
    }
    Ok(())
}
