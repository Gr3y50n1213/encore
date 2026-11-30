//! Counting what the core contacts (board 19, "What this app connects to"): every request
//! goes through a transport that notes the address it goes to, never more of it than that.

use std::fmt;
use std::path::Path;
use std::sync::atomic::AtomicBool;
use std::sync::{Arc, Mutex};
use std::time::{SystemTime, UNIX_EPOCH};

use encore_sources::Transport;
use encore_sources::transport::{BoxFuture, Downloaded, Progress, Request, Response};
use encore_store::{ConnectionLog, ContactRow};

/// The address of a URL: scheme, host and port. None for anything that isn't a network
/// address (a file, a content URI).
pub(crate) fn address_of(url: &url::Url) -> Option<String> {
    matches!(url.scheme(), "http" | "https" | "ws" | "wss")
        .then(|| url.origin().ascii_serialization())
        .filter(|a| a != "null")
}

fn now_ms() -> i64 {
    SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .map(|d| d.as_millis() as i64)
        .unwrap_or(0)
}

/// The device's log, and whose contacts are being counted now.
#[derive(Debug)]
pub(crate) struct Contacts {
    log: ConnectionLog,
    profile: Mutex<String>,
}

impl Contacts {
    pub(crate) fn open(path: &Path) -> encore_store::Result<Contacts> {
        Ok(Contacts {
            log: ConnectionLog::open(path)?,
            profile: Mutex::new(String::new()),
        })
    }

    /// The profile that is open ("" for none).
    pub(crate) fn set_profile(&self, id: &str) {
        if let Ok(mut p) = self.profile.lock() {
            id.clone_into(&mut p);
        }
    }

    /// Count a contact. Never fails a request: a count that can't be written is lost.
    pub(crate) fn note(&self, url: &url::Url) {
        if let Some(address) = address_of(url) {
            let profile = self.profile.lock().map(|p| p.clone()).unwrap_or_default();
            let _ = self.log.record(&profile, &address, now_ms());
        }
    }

    pub(crate) fn list(&self, profile: &str) -> encore_store::Result<Vec<ContactRow>> {
        self.log.list(profile, now_ms())
    }

    pub(crate) fn forget(&self, profile: &str) {
        let _ = self.log.forget(profile);
    }
}

/// A transport that counts every request it passes on.
pub(crate) struct Counted {
    pub(crate) inner: Arc<dyn Transport>,
    pub(crate) contacts: Arc<Contacts>,
}

impl fmt::Debug for Counted {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        self.inner.fmt(f)
    }
}

impl Transport for Counted {
    fn send(&self, req: Request) -> BoxFuture<'_, encore_sources::Result<Response>> {
        self.contacts.note(&req.url);
        self.inner.send(req)
    }

    fn download<'a>(
        &'a self,
        req: Request,
        to: &'a Path,
        resume_from: u64,
        progress: Progress<'a>,
        cancel: &'a AtomicBool,
    ) -> BoxFuture<'a, encore_sources::Result<Downloaded>> {
        self.contacts.note(&req.url);
        self.inner.download(req, to, resume_from, progress, cancel)
    }
}
