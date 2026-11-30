//! Deleting a profile everywhere while its companion server can't be reached (board 19:
//! "Clear and delete queue locally and finish on the server when it returns, with a
//! visible 'Waiting to finish on server' row"; DECISIONS.md section 5, "Queued delete").
//!
//! The profile goes from this device at once, as when the server answers. What is left
//! is a row in the device registry: the server's address, the name for the row and the
//! keychain key the app keeps the companion token under (the token itself never reaches
//! the core's storage). The delete finishes on the server when:
//! - the app hands the kept token to `finish_profile_delete` (at launch, when the network
//!   comes back, on "Try again"); or
//! - the same account connects to that companion again from this device: the old data
//!   there is deleted first, then the profile starts afresh.
//!
//! A server that no longer takes this device's sign-in leaves the row "sign-in needed":
//! connect the account again, or delete it from another device or the server.

use std::sync::Arc;
use std::time::Duration;

use encore_store::PendingDeleteRecord;

use super::{EncoreCore, Inner, credential_key, lock, now_ms, sync_loop};
use crate::api::types::*;
use crate::companion::{Client, CompanionError, companion_url};

fn record_of(r: PendingDeleteRecord) -> PendingDelete {
    PendingDelete {
        state: if r.sign_in_needed {
            PendingDeleteState::SignInNeeded
        } else {
            PendingDeleteState::Waiting
        },
        profile_id: r.profile_id,
        display_name: r.display_name,
        server_url: r.server_url.trim_end_matches('/').to_owned(),
        credential_key: r.credential_key,
        queued_utc_ms: r.queued_utc_ms,
        last_try_utc_ms: r.last_try_utc_ms,
        reason: r.reason,
    }
}

/// The same companion address, however it was written.
fn same_server(a: &str, b: &str) -> bool {
    a.trim_end_matches('/') == b.trim_end_matches('/')
}

impl Inner {
    /// Board 19's delete for the open profile. With `queue`, a companion that can't be
    /// reached doesn't stop it: the server part waits (see the module).
    pub(super) async fn delete_everywhere(
        self: &Arc<Self>,
        profile_id: String,
        typed_name: String,
        queue: bool,
    ) -> Result<ProfileDeletion, EncoreError> {
        let p = self.profile()?;
        if p.id != profile_id {
            return Err(EncoreError::NotAllowed {
                reason: "Open the profile first, then delete it".into(),
            });
        }
        let name = lock(&p.store)?
            .sources()?
            .first()
            .map(|s| s.user_name.clone())
            .unwrap_or_else(|| profile_id.clone());
        if typed_name.trim() != name {
            return Err(EncoreError::NotAllowed {
                reason: format!("Type the profile's name, {name}, to delete it"),
            });
        }
        let session = lock(&p.companion)?.clone();
        let mut waiting = None;
        if let Some(s) = session {
            match sync_loop::signed(self, &s, |a| {
                let s = &s;
                async move { s.client.delete_profile(&a).await }
            })
            .await
            {
                // Signed out there already: nothing of this device left to delete.
                Ok(()) | Err(CompanionError::SignedOut(_)) => {}
                Err(CompanionError::Unreachable(reason)) if queue => {
                    let r = PendingDeleteRecord {
                        profile_id: profile_id.clone(),
                        display_name: name.clone(),
                        server_url: s.client.base().as_str().to_owned(),
                        credential_key: credential_key(&profile_id, 0),
                        queued_utc_ms: now_ms(),
                        last_try_utc_ms: Some(now_ms()),
                        reason: Some(reason),
                        sign_in_needed: false,
                    };
                    lock(&self.registry)?.add_pending_delete(&r)?;
                    waiting = Some(record_of(r));
                }
                Err(e) => return Err(sync_loop::into_error(e)),
            }
        }
        drop(p);
        let old = self.take_profile()?;
        if let Some(p) = old {
            for _ in 0..100 {
                if Arc::strong_count(&p) == 1 {
                    break;
                }
                tokio::time::sleep(Duration::from_millis(50)).await;
            }
        }
        let dir = self.profiles_dir().join(&profile_id);
        std::fs::remove_dir_all(&dir).map_err(|e| EncoreError::Storage {
            reason: format!("couldn't delete this device's copy ({e})"),
        })?;
        // Files only this profile held go too.
        let _ = self.collect_download_garbage();
        // Phase 9, WP2: and its widget snapshot.
        self.remove_widgets(&profile_id);
        self.contacts.forget(&profile_id);
        self.forget_explicit_setting(&profile_id);
        {
            let r = lock(&self.registry)?;
            r.remove(&profile_id)?;
            r.set_state(&format!("private/{profile_id}"), None)?;
        }
        // The companion token stays in the keychain while the server part waits.
        if waiting.is_none() {
            sync_loop::credential(self, String::new());
        }
        Ok(ProfileDeletion {
            finished: waiting.is_none(),
            waiting,
            token: None,
        })
    }

    /// A waiting delete for this profile and companion address, if any.
    pub(super) fn pending_delete_for(
        &self,
        profile_id: &str,
        url: &str,
    ) -> Result<Option<PendingDeleteRecord>, EncoreError> {
        Ok(lock(&self.registry)?
            .pending_deletes()?
            .into_iter()
            .find(|d| d.profile_id == profile_id && same_server(&d.server_url, url)))
    }
}

#[cfg_attr(feature = "uniffi", uniffi::export)]
impl EncoreCore {
    /// Board 19's "Delete profile and its data" that also works while the companion
    /// server is away: as `delete_profile_everywhere`, but when the companion can't be
    /// reached the profile still goes from this device and the server part waits
    /// (`ProfileDeletion.waiting`, the "Waiting to finish on server" row). Then delete
    /// every keychain entry of the profile except `waiting.credential_key` (the
    /// companion token, needed to finish); with `finished`, delete them all. Async.
    pub async fn delete_profile_everywhere_or_queue(
        &self,
        profile_id: String,
        typed_name: String,
    ) -> Result<ProfileDeletion, EncoreError> {
        super::checked_profile_id(&profile_id)?;
        let inner = self.inner.clone();
        self.spawn(async move { inner.delete_everywhere(profile_id, typed_name, true).await })
            .await
    }

    /// The deletes waiting to finish on a companion server, oldest first: show each as
    /// "Waiting to finish on server" (with `reason` and Try again), or with
    /// `SignInNeeded` as "Connect <name> again to finish". Synchronous.
    pub fn pending_profile_deletes(&self) -> Result<Vec<PendingDelete>, EncoreError> {
        Ok(lock(&self.inner.registry)?
            .pending_deletes()?
            .into_iter()
            .map(record_of)
            .collect())
    }

    /// Try to finish a waiting delete with the companion token kept under its
    /// `credential_key`: call it at launch, when the network comes back, and on Try
    /// again. `finished`: done on the server; delete that keychain entry. Otherwise the
    /// row stays (`waiting`, with the reason); when `token` is set, store it under the
    /// key in place of the old one first (the old one no longer works). `NotFound` when
    /// no delete waits for that profile. Async.
    pub async fn finish_profile_delete(
        &self,
        profile_id: String,
        companion_token: String,
    ) -> Result<ProfileDeletion, EncoreError> {
        let inner = self.inner.clone();
        self.spawn(async move {
            let rec = lock(&inner.registry)?
                .pending_deletes()?
                .into_iter()
                .find(|d| d.profile_id == profile_id)
                .ok_or_else(|| EncoreError::NotFound {
                    reason: "No delete is waiting for that profile".into(),
                })?;
            let base = companion_url(&rec.server_url)
                .map_err(|reason| EncoreError::InvalidAddress { reason })?;
            let client = Client::new(base, inner.transport_for(None)?);
            let mut token = None;
            let outcome = async {
                let t = client.refresh(&companion_token).await?;
                token = Some(t.refresh.clone());
                client.delete_profile(&t.access).await
            }
            .await;
            let mut rec = rec;
            rec.last_try_utc_ms = Some(now_ms());
            let reg = lock(&inner.registry)?;
            match outcome {
                Ok(()) => {
                    reg.remove_pending_delete(&profile_id)?;
                    Ok(ProfileDeletion {
                        finished: true,
                        waiting: None,
                        token: None,
                    })
                }
                Err(e) => {
                    rec.sign_in_needed = matches!(e, CompanionError::SignedOut(_));
                    rec.reason = Some(if rec.sign_in_needed {
                        format!(
                            "The companion server no longer takes this device's sign-in \
                             ({}). Connect {} to it again to finish, or delete the profile \
                             from another device.",
                            e.reason(),
                            rec.display_name
                        )
                    } else {
                        e.reason().to_owned()
                    });
                    reg.add_pending_delete(&rec)?;
                    Ok(ProfileDeletion {
                        finished: false,
                        waiting: Some(record_of(rec)),
                        token,
                    })
                }
            }
        })
        .await
    }

    /// Stop waiting to delete this profile on its companion server: its data stays there
    /// (say so before calling). Then delete the companion keychain entry.
    pub fn cancel_profile_delete(&self, profile_id: String) -> Result<(), EncoreError> {
        if lock(&self.inner.registry)?.remove_pending_delete(&profile_id)? {
            Ok(())
        } else {
            Err(EncoreError::NotFound {
                reason: "No delete is waiting for that profile".into(),
            })
        }
    }
}
