//! What the library screens ask for (boards 06, 13 and 35; PLAN-UX "Artist"): Remove from
//! Library, an artist's top songs and similar artists, and Smart shuffle of what is up
//! next.

use encore_recs as recs;
use encore_store::{EventRecord, RemovedRow};

use super::recs::params;
use super::{EncoreCore, Inner, Profile, lock, now_ms};
use crate::api::types::*;
use crate::playlog::ListeningMode;
use crate::queue::{ChosenBy as QueueChosen, NewItem, StartedFrom as QueueFrom};

impl Inner {
    /// Keep these decisions here and in the event log, then follow them everywhere.
    fn set_removed(
        &self,
        p: &Profile,
        songs: Vec<(String, String, String, Option<String>)>,
        removed: bool,
    ) -> Result<u32, EncoreError> {
        if lock(&p.playback)?.log.mode() == ListeningMode::Guest {
            return Err(EncoreError::NotAllowed {
                reason: "Nothing is saved in Guest mode".into(),
            });
        }
        if songs.is_empty() {
            return Ok(0);
        }
        let now = now_ms();
        let hlc = lock(&p.edits_clock)?.tick(now).to_string();
        let payload = serde_json::json!({
            "removed": removed,
            "songs": songs.iter().map(|(key, title, artist, album)| serde_json::json!({
                "key": key, "title": title, "artist": artist, "album": album,
            })).collect::<Vec<_>>(),
        });
        let count = songs.len() as u32;
        {
            let store = lock(&p.store)?;
            store.in_transaction(|s| {
                for (song_key, title, artist, album) in &songs {
                    s.put_removed(&RemovedRow {
                        song_key: song_key.clone(),
                        title: title.clone(),
                        artist: artist.clone(),
                        album: album.clone(),
                        removed,
                        at_utc_ms: now,
                        hlc: hlc.clone(),
                        device_id: self.config.device_id.clone(),
                    })?;
                }
                s.refresh_removed()?;
                s.insert_event(&EventRecord {
                    id: crate::edits::new_id(),
                    device_id: self.config.device_id.clone(),
                    hlc: hlc.clone(),
                    kind: "libraryRemove".into(),
                    payload: payload.to_string(),
                    created_utc_ms: now,
                })
            })?;
        }
        *lock(&p.recs)? = None;
        // Downloaded albums, playlists and mixes follow the library.
        let _ = self.reconcile_downloads(p, None);
        self.widgets_soon();
        Ok(count)
    }
}

#[cfg_attr(feature = "uniffi", uniffi::export)]
impl EncoreCore {
    /// Remove from Library (after the confirm sheet): these songs leave this profile's
    /// lists, search, smart picks and widgets on every device of the profile. Nothing on
    /// the media server changes. For an album, hand over its songs. Returns how many went.
    /// `NotAllowed` in Guest.
    pub fn remove_from_library(&self, song_ids: Vec<i64>) -> Result<u32, EncoreError> {
        let p = self.inner.profile()?;
        let songs = {
            let store = lock(&p.store)?;
            let mut out: Vec<(String, String, String, Option<String>)> = Vec::new();
            for id in song_ids {
                let t = store.track(id)?;
                if !out.iter().any(|s| s.0 == t.song_key) {
                    out.push((t.song_key, t.title, t.artist, t.album_title));
                }
            }
            out
        };
        let n = self.inner.set_removed(&p, songs, true)?;
        self.send_soon();
        Ok(n)
    }

    /// The songs this profile removed, the latest first.
    pub fn removed_from_library(&self) -> Result<Vec<RemovedSong>, EncoreError> {
        let p = self.inner.profile()?;
        Ok(lock(&p.store)?
            .removed_songs()?
            .into_iter()
            .map(|r| RemovedSong {
                song_key: r.song_key,
                title: r.title,
                artist: r.artist,
                album: r.album,
                removed_utc_ms: r.at_utc_ms,
            })
            .collect())
    }

    /// Put removed songs back (their `song_key`s). Returns how many came back.
    pub fn restore_to_library(&self, song_keys: Vec<String>) -> Result<u32, EncoreError> {
        let p = self.inner.profile()?;
        let songs = lock(&p.store)?
            .removed_songs()?
            .into_iter()
            .filter(|r| song_keys.contains(&r.song_key))
            .map(|r| (r.song_key, r.title, r.artist, r.album))
            .collect();
        let n = self.inner.set_removed(&p, songs, false)?;
        self.send_soon();
        Ok(n)
    }

    /// An artist's top songs (their page): the most played here first, then the most
    /// played in other apps, then the newest, at most `limit`.
    pub fn artist_top_songs(&self, artist_id: i64, limit: u32) -> Result<Vec<Song>, EncoreError> {
        let p = self.inner.profile()?;
        Ok(lock(&p.store)?
            .artist_top_tracks(artist_id, limit)?
            .into_iter()
            .map(Song::from)
            .collect())
    }

    /// Similar artists in the library (their page), the closest first, at most `limit`:
    /// shared genres, and songs heard in the same sessions. Empty when nothing links any.
    pub fn similar_artists(
        &self,
        artist_id: i64,
        limit: u32,
    ) -> Result<Vec<ArtistSummary>, EncoreError> {
        let p = self.inner.profile()?;
        let (model, catalog, _) = self.inner.recs_model(&p)?;
        let store = lock(&p.store)?;
        let name = store.artist(artist_id)?.name;
        let mut out: Vec<ArtistSummary> = Vec::new();
        for other in recs::similar_artists(&model, &catalog, &name, limit as usize) {
            if let Some(a) = store.artist_named(&other)? {
                out.push(a.into());
            }
        }
        Ok(out)
    }

    /// Smart shuffle from the queue (board 35, hold Shuffle): only what is up next is
    /// reordered, with one suggestion after every 4 songs (`chosen_by` App, the spark
    /// mark); the song playing and the history stay. Shuffle reads on; turning it off
    /// restores the order and drops the suggestions. `NotAllowed` with nothing up next.
    pub fn smart_shuffle_up_next(&self) -> Result<QueueState, EncoreError> {
        let p = self.inner.profile()?;
        // Up Next without earlier suggestions: (uid, song).
        let upcoming: Vec<(u64, i64)> = lock(&p.playback)?
            .queue
            .view()
            .up_next
            .iter()
            .filter(|i| i.started_from != QueueFrom::SmartShuffle)
            .map(|i| (i.uid, i.track_id))
            .collect();
        if upcoming.is_empty() {
            return Err(EncoreError::NotAllowed {
                reason: "Nothing is up next".into(),
            });
        }
        let (model, catalog, ids) = self.inner.recs_model(&p)?;
        let keyed: Vec<(u64, String)> = {
            let store = lock(&p.store)?;
            upcoming
                .iter()
                .map(|&(uid, id)| (uid, Inner::key_of(&store, id).unwrap_or_default()))
                .collect()
        };
        let keys: Vec<String> = keyed.iter().map(|k| k.1.clone()).collect();
        let ctx = self.inner.context(&p, &model)?;
        let order = recs::smart_shuffle(&model, &catalog, &keys, &ctx, &params());
        let suggested: Vec<i64> = order
            .iter()
            .filter(|o| o.1)
            .filter_map(|o| ids.get(&o.0).copied())
            .collect();
        // Offline, only what can play is suggested.
        let can_play = self.inner.offline_songs(&p, &suggested).unwrap_or_default();
        let mut left = keyed;
        let places: Vec<Result<u64, NewItem>> = order
            .iter()
            .filter_map(|(key, is_suggestion)| {
                if *is_suggestion {
                    let id = *ids.get(key)?;
                    can_play.contains(&id).then(|| {
                        Err(NewItem {
                            track_id: id,
                            chosen_by: QueueChosen::App,
                            started_from: QueueFrom::SmartShuffle,
                            context_id: None,
                        })
                    })
                } else {
                    let at = left.iter().position(|l| &l.1 == key)?;
                    Some(Ok(left.remove(at).0))
                }
            })
            .collect();
        Ok(self
            .inner
            .with_queue(|pb, _| pb.queue.smart_reorder(places))?
            .1)
    }
}
