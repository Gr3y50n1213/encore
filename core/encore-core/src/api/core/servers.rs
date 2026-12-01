//! Several media servers in one profile (plan section 4, board 18; ADR core-0031): adding
//! a server to the open profile, which copy of a song plays, and what failed in the last
//! sync. The merged listing itself is the store's (`encore-store`, `twins`).

use std::collections::HashMap;
use std::sync::Arc;

use encore_store::{Store, TrackRow};

use super::{EncoreCore, Inner, Profile, lock, now_ms};
use crate::api::types::*;
use crate::playlog::ListeningMode;
use crate::source_any::AnySource;

/// A copy that can be asked for a song, with its server's client.
pub(super) type Playable = (TrackRow, Arc<AnySource>);

/// Containers that keep every bit.
const LOSSLESS: &[&str] = &["flac", "alac", "wav", "aiff", "aif"];

impl Inner {
    /// The signed-in copies of a song, best first: a server that answered its last sync,
    /// then lossless, then the higher bitrate, then the copy the library lists. A song on
    /// one server gives that one, when it is signed in.
    pub(super) fn playable_copies(
        &self,
        p: &Profile,
        store: &Store,
        track: &TrackRow,
    ) -> Result<Vec<Playable>, EncoreError> {
        let copies = if store.merges_servers() {
            store.song_copies(track.id)?
        } else {
            Vec::new()
        };
        if copies.len() < 2 {
            return Ok(lock(&p.sources)?
                .get(&track.source_id)
                .map(|s| vec![(track.clone(), s.clone())])
                .unwrap_or_default());
        }
        let down: Vec<i64> = lock(&p.server_problems)?
            .values()
            .filter(|x| x.kind == ErrorKind::Unreachable)
            .map(|x| x.source_id)
            .collect();
        let sources = lock(&p.sources)?;
        let mut found: Vec<_> = copies
            .into_iter()
            .filter_map(|c| {
                let source = sources.get(&c.source_id)?.clone();
                let lossless = c
                    .container
                    .as_deref()
                    .is_some_and(|k| LOSSLESS.iter().any(|l| k.eq_ignore_ascii_case(l)));
                let rank = (
                    down.contains(&c.source_id),
                    !lossless,
                    std::cmp::Reverse(c.bitrate.unwrap_or(0)),
                    !c.listed,
                    c.track_id,
                );
                Some((rank, c.track_id, source))
            })
            .collect();
        found.sort_by_key(|f| f.0);
        found
            .into_iter()
            .map(|(_, id, source)| Ok((store.track(id)?, source)))
            .collect()
    }

    /// One server's sync failed: remember why. An ended sign-in drops that server's
    /// client while another is signed in; otherwise the profile asks to sign in again.
    pub(super) fn server_failed(
        &self,
        p: &Profile,
        source_id: i64,
        error: &EncoreError,
    ) -> Result<(), EncoreError> {
        lock(&p.server_problems)?.insert(
            source_id,
            ServerProblem {
                source_id,
                kind: error.kind(),
                reason: error.message(),
                at_utc_ms: now_ms(),
            },
        );
        if error.kind() == ErrorKind::SessionExpired {
            let others = {
                let mut sources = lock(&p.sources)?;
                let others = sources
                    .iter()
                    .any(|(id, s)| *id != source_id && s.local().is_none());
                if others {
                    sources.remove(&source_id);
                }
                others
            };
            if !others {
                lock(&p.store)?.set_setting(super::profiles::SESSION_ENDED_KEY, "1")?;
            }
        }
        Ok(())
    }

    /// The open profile, when a server may be added to it.
    pub(super) fn joinable_profile(&self) -> Result<Arc<Profile>, EncoreError> {
        let p = self.profile()?;
        if lock(&p.playback)?.log.mode() == ListeningMode::Guest {
            return Err(EncoreError::NotAllowed {
                reason: "Servers can't be added in Guest mode".into(),
            });
        }
        Ok(p)
    }

    /// The open profile's signed-in server clients, to keep them through a reopening.
    pub(super) fn clients_of(&self, profile_id: &str) -> HashMap<i64, Arc<AnySource>> {
        self.profile()
            .ok()
            .filter(|p| p.id == profile_id)
            .and_then(|p| lock(&p.sources).ok().map(|s| s.clone()))
            .unwrap_or_default()
    }
}

#[cfg_attr(feature = "uniffi", uniffi::export)]
impl EncoreCore {
    /// Add another media server to the open profile (board 18, "Add"): Jellyfin, Emby or
    /// an OpenSubsonic server, with a user name and password. The library merges them.
    /// Keep the returned token under its `credential_key`, with the profile's others, and
    /// call `sync_library`. A server the profile already has gets a new sign-in. Ask
    /// `check_address` first, as when signing in. `NotAllowed` in Guest. Async.
    pub async fn add_server(
        &self,
        base_url: String,
        username: String,
        password: String,
    ) -> Result<SignedIn, EncoreError> {
        let inner = self.inner.clone();
        self.spawn(async move {
            inner.joinable_profile()?;
            match inner.client_for(&base_url).await {
                Ok((client, info)) => {
                    let session = client.sign_in(&username, &password).await?;
                    inner.complete_sign_in(client, info, session, true)
                }
                Err(jellyfin_error) => {
                    let Ok((client, info)) = inner.subsonic_for(&base_url).await else {
                        return Err(jellyfin_error);
                    };
                    let creds = client.sign_in(&username, &password).await?;
                    inner.complete_subsonic_sign_in(client, info, creds, true)
                }
            }
        })
        .await
    }

    /// `quick_connect_wait`, adding the Jellyfin server to the open profile instead of
    /// opening its own (start with `quick_connect_start`). Async.
    pub async fn add_server_quick_connect_wait(&self) -> Result<SignedIn, EncoreError> {
        self.inner.joinable_profile()?;
        self.quick_connect_sign_in(true).await
    }

    /// `plex_sign_in`, adding the Plex server to the open profile (after `plex_link_start`
    /// and `plex_link_wait`). Async.
    pub async fn add_server_plex(&self, server_id: String) -> Result<SignedIn, EncoreError> {
        self.inner.joinable_profile()?;
        self.plex_server_sign_in(server_id, true).await
    }

    /// What failed in the last sync, by server (empty when all went well): the server
    /// rows' red dots, with the reason in words (board 18, item 3).
    pub fn server_problems(&self) -> Result<Vec<ServerProblem>, EncoreError> {
        let p = self.inner.profile()?;
        let mut all: Vec<ServerProblem> = lock(&p.server_problems)?.values().cloned().collect();
        all.sort_by_key(|x| x.source_id);
        Ok(all)
    }

    /// The listed songs nothing can stream now, because every server that has them
    /// didn't answer (unreachable, certificate not trusted, sign-in ended) or is signed
    /// out: lists dim them (board 18, item 3). Downloaded ones still play, which the
    /// caller knows from `download_marks`. The device's own files are never listed.
    pub fn songs_out_of_reach(&self) -> Result<Vec<i64>, EncoreError> {
        let p = self.inner.profile()?;
        let failed: Vec<i64> = lock(&p.server_problems)?
            .values()
            .filter(|x| {
                matches!(
                    x.kind,
                    ErrorKind::Unreachable
                        | ErrorKind::CertificateUntrusted
                        | ErrorKind::SessionExpired
                )
            })
            .map(|x| x.source_id)
            .collect();
        let signed_in: Vec<i64> = lock(&p.sources)?.keys().copied().collect();
        let store = lock(&p.store)?;
        let down: Vec<i64> = store
            .sources()?
            .into_iter()
            .filter(|s| s.kind != "local")
            .map(|s| s.id)
            .filter(|id| failed.contains(id) || !signed_in.contains(id))
            .collect();
        Ok(store.songs_only_on(&down)?)
    }
}
