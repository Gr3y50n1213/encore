//! Which of a server's music libraries this profile includes (board 21, "Choose what to
//! include"; board 18, "library folders to include"). The server's list is read when
//! asked; the choice is saved with the source as what is left out, so a library added on
//! the server later is included. The next sync mirrors the choice.

use std::collections::HashSet;

use encore_sources::MediaSource;

use super::{EncoreCore, lock};
use crate::api::types::*;

#[cfg_attr(feature = "uniffi", uniffi::export)]
impl EncoreCore {
    /// The server's music libraries, each with whether this profile includes it. Empty
    /// for a source with nothing to choose between (the device's own music). Async.
    pub async fn media_libraries(&self, source_id: i64) -> Result<Vec<MediaLibrary>, EncoreError> {
        let inner = self.inner.clone();
        self.spawn(async move {
            let p = inner.profile()?;
            let source = inner.source(&p, source_id)?;
            let found = source.libraries().await?;
            let store = lock(&p.store)?;
            let ids: Vec<String> = found.iter().map(|l| l.id.clone()).collect();
            store.set_known_libraries(source_id, &ids)?;
            let excluded = store.excluded_libraries(source_id)?;
            Ok(found
                .into_iter()
                .map(|l| MediaLibrary {
                    included: !excluded.contains(&l.id),
                    song_count: l.song_count.map(|n| u32::try_from(n).unwrap_or(u32::MAX)),
                    id: l.id,
                    name: l.name,
                })
                .collect())
        })
        .await
    }

    /// Include exactly these libraries of a server, from the list `media_libraries` gave
    /// last. The next `sync_library` mirrors only them and removes the rest from this
    /// device (history stays); nothing changes on the server.
    pub fn set_included_libraries(
        &self,
        source_id: i64,
        ids: Vec<String>,
    ) -> Result<(), EncoreError> {
        let p = self.inner.profile()?;
        let store = lock(&p.store)?;
        let known = store.known_libraries(source_id)?;
        if known.is_empty() {
            return Err(EncoreError::NotFound {
                reason: "List this server's libraries first".into(),
            });
        }
        let chosen: HashSet<&str> = ids.iter().map(String::as_str).collect();
        if chosen.is_empty() {
            return Err(EncoreError::NotAllowed {
                reason: "Choose at least one library".into(),
            });
        }
        if !chosen.iter().all(|c| known.iter().any(|k| k == c)) {
            return Err(EncoreError::NotFound {
                reason: "That library isn't on this server any more".into(),
            });
        }
        let excluded: Vec<String> = known
            .into_iter()
            .filter(|k| !chosen.contains(k.as_str()))
            .collect();
        store.set_excluded_libraries(source_id, &excluded)?;
        Ok(())
    }
}
