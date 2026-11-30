//! What the account screens ask for (boards 14, 18 and 19): a server's own name and its
//! health, a profile's picture, signing out a profile that isn't open, whether listening
//! syncs to the companion, and what the app has connected to.

use std::path::{Path, PathBuf};

use encore_store::Store;

use super::{
    EncoreCore, Inner, Profile, checked_profile_id, downloads_file_url, lock, now_ms, sync_loop,
};
use crate::api::types::*;
use crate::playlog::ListeningMode;

/// The longest server name, in characters.
const MAX_SERVER_NAME: usize = 60;
/// The largest picture taken for a profile.
const MAX_AVATAR_BYTES: u64 = 5 * 1024 * 1024;
/// A profile's own picture, in its folder.
const AVATAR_PREFIX: &str = "avatar-";

fn not_allowed(reason: &str) -> EncoreError {
    EncoreError::NotAllowed {
        reason: reason.to_owned(),
    }
}

/// The picture's file type, from its first bytes.
fn picture_kind(bytes: &[u8]) -> Option<&'static str> {
    if bytes.starts_with(b"\x89PNG\r\n\x1a\n") {
        Some("png")
    } else if bytes.starts_with(&[0xff, 0xd8, 0xff]) {
        Some("jpg")
    } else if bytes.len() > 12 && bytes.starts_with(b"RIFF") && &bytes[8..12] == b"WEBP" {
        Some("webp")
    } else {
        None
    }
}

/// The pictures kept in a profile's folder.
fn avatars_in(dir: &Path) -> Vec<PathBuf> {
    std::fs::read_dir(dir)
        .map(|entries| {
            entries
                .filter_map(|e| e.ok())
                .filter(|e| {
                    e.file_name()
                        .to_str()
                        .is_some_and(|n| n.starts_with(AVATAR_PREFIX))
                })
                .map(|e| e.path())
                .collect()
        })
        .unwrap_or_default()
}

impl Inner {
    /// The address of a profile's own picture, when one was chosen.
    pub(super) fn own_avatar(&self, profile_id: &str) -> Option<String> {
        let mut found = avatars_in(&self.profiles_dir().join(profile_id));
        found.sort();
        found.pop().map(|p| downloads_file_url(&p))
    }

    /// Whether listening history goes to the companion.
    pub(super) fn syncs_listening(&self, p: &Profile) -> Result<bool, EncoreError> {
        Ok(lock(&p.store)?.syncs_listening()?)
    }
}

#[cfg_attr(feature = "uniffi", uniffi::export)]
impl EncoreCore {
    /// Give a server the listener's own name (board 18, Rename), at most 60 characters;
    /// null or empty brings back the server's. Kept through new sign-ins.
    pub fn rename_server(&self, source_id: i64, name: Option<String>) -> Result<(), EncoreError> {
        let name = name
            .map(|n| n.split_whitespace().collect::<Vec<_>>().join(" "))
            .filter(|n| !n.is_empty());
        if name
            .as_ref()
            .is_some_and(|n| n.chars().count() > MAX_SERVER_NAME)
        {
            return Err(not_allowed("A server name is at most 60 characters"));
        }
        let p = self.inner.profile()?;
        {
            let store = lock(&p.store)?;
            store.source(source_id)?;
            store.set_server_name(source_id, name.as_deref())?;
        }
        self.inner.widgets_soon();
        Ok(())
    }

    /// Ask one server now whether it answers and still takes the sign-in (board 18,
    /// "TAP retries"). The answer also updates `server_problems`. Async.
    pub async fn check_server(&self, source_id: i64) -> Result<ServerHealth, EncoreError> {
        let inner = self.inner.clone();
        self.spawn(async move {
            let p = inner.profile()?;
            lock(&p.store)?.source(source_id)?;
            let client = lock(&p.sources)?.get(&source_id).cloned();
            let failed: Option<EncoreError> = match client {
                None => Some(EncoreError::SessionExpired {
                    reason: "Sign in to this server again".into(),
                }),
                Some(source) => match source.check().await {
                    Ok(()) => None,
                    Err(e) => {
                        let e = EncoreError::from(e);
                        inner.server_failed(&p, source_id, &e)?;
                        Some(e)
                    }
                },
            };
            if failed.is_none() {
                lock(&p.server_problems)?.remove(&source_id);
            }
            inner.widgets_soon();
            Ok(ServerHealth {
                source_id,
                ok: failed.is_none(),
                kind: failed.as_ref().map(EncoreError::kind),
                reason: failed.as_ref().map(EncoreError::message),
                checked_utc_ms: now_ms(),
            })
        })
        .await
    }

    /// Board 19's "Sync listening to my server" for the open profile.
    pub fn sync_listening(&self) -> Result<bool, EncoreError> {
        let p = self.inner.profile()?;
        self.inner.syncs_listening(&p)
    }

    /// Off: plays, lyric taps, "more like this", Not interested and Reset suggestions
    /// made from now on stay on this device, for good (turning it on again doesn't send
    /// them), and the companion isn't asked for mixes, a ranker or a recap: this device
    /// makes them. Likes, playlists, the queue's handoff and Clear listening history
    /// still sync. `NotAllowed` in Guest.
    pub fn set_sync_listening(&self, on: bool) -> Result<(), EncoreError> {
        let p = self.inner.profile()?;
        if lock(&p.playback)?.log.mode() == ListeningMode::Guest {
            return Err(not_allowed("Nothing is saved in Guest mode"));
        }
        lock(&p.store)?.set_syncs_listening(on, now_ms())?;
        self.sync_soon();
        Ok(())
    }

    /// Every address contacted in the last 7 days, with counts, most contacted first
    /// (board 19, "What this app connects to"): the open profile's, and those contacted
    /// with no profile open. Scheme, host and port only.
    pub fn connections(&self) -> Result<Vec<ContactedAddress>, EncoreError> {
        let profile = self.current_profile().unwrap_or_default();
        Ok(self
            .inner
            .contacts
            .list(&profile)?
            .into_iter()
            .map(|r| ContactedAddress {
                address: r.address,
                count: r.count,
                last_utc_ms: r.last_utc_ms,
            })
            .collect())
    }

    /// Count a request the platform made itself (a stream, a cover, a request to a TV),
    /// so `connections` lists it. Only the scheme, host and port are kept; anything that
    /// isn't a network address is ignored.
    pub fn record_connection(&self, url: String) {
        if let Ok(url) = url::Url::parse(&url) {
            self.inner.contacts.note(&url);
        }
    }

    /// Give a profile its own picture (board 14, "change the avatar"): the path of a PNG,
    /// JPEG or WebP file the platform already cropped, at most 5 MB, which is copied;
    /// null goes back to the media server's user image (or the initials). This device's
    /// only. `profiles()` then gives its `file:` address as `avatar_url`.
    pub fn set_profile_avatar(
        &self,
        profile_id: String,
        image_path: Option<String>,
    ) -> Result<(), EncoreError> {
        checked_profile_id(&profile_id)?;
        if !self.inner.store_path(&profile_id).exists() {
            return Err(EncoreError::NotFound {
                reason: "That profile isn't on this device".into(),
            });
        }
        let dir = self.inner.profiles_dir().join(&profile_id);
        let storage = |e: std::io::Error| EncoreError::Storage {
            reason: format!("couldn't keep the picture ({e})"),
        };
        let before = avatars_in(&dir);
        if let Some(path) = image_path {
            let size = std::fs::metadata(&path).map_err(storage)?.len();
            if size > MAX_AVATAR_BYTES {
                return Err(not_allowed("A picture is at most 5 MB"));
            }
            let bytes = std::fs::read(&path).map_err(storage)?;
            let Some(kind) = picture_kind(&bytes) else {
                return Err(not_allowed("A picture is a PNG, JPEG or WebP image"));
            };
            // The time in the name, so an image loader never shows the old one.
            let name = format!("{AVATAR_PREFIX}{:015}.{kind}", now_ms());
            std::fs::write(dir.join(&name), bytes).map_err(storage)?;
            for old in before {
                if old.file_name().and_then(|n| n.to_str()) != Some(name.as_str()) {
                    let _ = std::fs::remove_file(old);
                }
            }
        } else {
            for old in before {
                std::fs::remove_file(old).map_err(storage)?;
            }
        }
        Ok(())
    }

    /// Sign a profile out on this device (board 14, "Sign out"), open or not: each
    /// media-server sign-in the app hands over is ended on its server, and with the
    /// companion's token (`source_id` 0) this device is signed out there. The profile and
    /// its data stay, and it reads "Sign in again"; delete its keychain entries. True
    /// when every server handed a token was told; false when one couldn't be reached
    /// (its sign-in may still stand there). An open profile is closed first. Async.
    pub async fn sign_out_profile(
        &self,
        profile_id: String,
        tokens: Vec<SourceToken>,
    ) -> Result<bool, EncoreError> {
        checked_profile_id(&profile_id)?;
        let inner = self.inner.clone();
        self.spawn(async move {
            let path = inner.store_path(&profile_id);
            if !path.exists() {
                return Err(EncoreError::NotFound {
                    reason: "That profile isn't on this device".into(),
                });
            }
            let open = inner.profile().is_ok_and(|p| p.id == profile_id);
            if open {
                inner.close_profile()?;
            }
            let (records, companion_url, companion_device) = {
                let store = Store::open(&path)?;
                (
                    store.sources()?,
                    store.setting(sync_loop::URL_KEY)?,
                    store.setting(sync_loop::DEVICE_KEY)?,
                )
            };
            // Contacts made for it are counted as its own.
            inner.contacts.set_profile(&profile_id);
            let mut told = true;
            for t in &tokens {
                if t.source_id == 0 {
                    let (Some(url), Some(device)) = (
                        companion_url.as_deref().filter(|u| !u.is_empty()),
                        companion_device.as_deref().filter(|d| !d.is_empty()),
                    ) else {
                        continue;
                    };
                    let ended = async {
                        let base = url::Url::parse(url).ok()?;
                        let client =
                            crate::companion::Client::new(base, inner.transport_for(None).ok()?);
                        let fresh = client.refresh(&t.token).await.ok()?;
                        client.revoke(&fresh.access, device).await.ok()
                    }
                    .await;
                    told &= ended.is_some();
                    continue;
                }
                let Some(record) = records.iter().find(|r| r.id == t.source_id) else {
                    continue;
                };
                let ended = match inner.source_from(record, &t.token) {
                    Ok(source) => source.sign_out().await.is_ok(),
                    Err(_) => false,
                };
                told &= ended;
            }
            inner.contacts.set_profile("");
            let store = Store::open(&path)?;
            store.set_setting(super::profiles::SESSION_ENDED_KEY, "1")?;
            if tokens.iter().any(|t| t.source_id == 0) {
                // The companion sync row reads "Connect again".
                store.set_setting(sync_loop::DEVICE_KEY, "")?;
            }
            Ok(told)
        })
        .await
    }
}
