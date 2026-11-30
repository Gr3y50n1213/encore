//! Hide explicit songs, per profile (ADR core-0026; plan section 6, "kid profiles with an
//! explicit-content filter"; section 21, "hidden explicit songs when set").
//!
//! Layers, so a song marked explicit never shows or plays while the filter is on:
//! - the store leaves marked songs out of every list it gives (browse, search, the
//!   lyrics in search, playlists, liked songs, genres, albums and artists with nothing
//!   left, the smart-picks catalog, most played);
//! - the queue holds the marked set: they leave it at once and nothing can add them
//!   again (play, Play next, Up Next, Autoplay, radio, Smart shuffle, a handoff, a
//!   taken-over TV queue, a controller's commands);
//! - single-song calls refuse them (`stream_for`, `song`, `lyrics`, `download`), so a
//!   path nobody thought of still can't play one;
//! - smart picks, the widget snapshot, Home's shelves, the recap and the song list sent
//!   to the companion server leave them out.
//!
//! The setting is kept in the device registry, beside the PIN, not in the profile's
//! database, so restoring an older backup can't turn it off. Turning it off needs the
//! profile's PIN when it has one.

use std::collections::HashSet;

use encore_store::Store;

use super::{EncoreCore, Inner, Profile, lock, now_ms};
use crate::api::types::*;

fn key(profile_id: &str) -> String {
    format!("hideExplicit/{profile_id}")
}

/// What a person reads when a hidden song is asked for.
pub(super) fn hidden_error() -> EncoreError {
    EncoreError::NotAllowed {
        reason: "Hidden: this profile hides explicit songs".into(),
    }
}

/// Whether the store hides this song now.
pub(super) fn is_hidden(store: &Store, song_id: i64) -> bool {
    store.hides_explicit() && store.track(song_id).is_ok_and(|t| t.explicit)
}

impl Inner {
    /// Whether this profile hides explicit songs on this device.
    pub(super) fn hides_explicit(&self, profile_id: &str) -> Result<bool, EncoreError> {
        Ok(lock(&self.registry)?.state(&key(profile_id))?.as_deref() == Some("1"))
    }

    /// Forget the setting (the profile left this device).
    pub(super) fn forget_explicit_setting(&self, profile_id: &str) {
        if let Ok(r) = lock(&self.registry) {
            let _ = r.set_state(&key(profile_id), None);
        }
    }

    /// Put the setting in force for the open profile: the store's lists, and the queue,
    /// which loses any marked song at once. Called when a profile opens, when the
    /// setting changes, and after every sync (new marks). A marked song that was playing
    /// is closed as ended by the system and the next one becomes current.
    pub(super) fn apply_explicit(&self, p: &Profile) -> Result<(), EncoreError> {
        let hide = self.hides_explicit(&p.id)?;
        let marked = {
            let store = lock(&p.store)?;
            store.set_hide_explicit(hide);
            if hide {
                store.explicit_track_ids()?
            } else {
                HashSet::new()
            }
        };
        // The current song leaving: its play closes first.
        let current_hidden = {
            let pb = lock(&p.playback)?;
            pb.queue
                .current()
                .is_some_and(|c| marked.contains(&c.track_id))
        };
        if current_hidden {
            let mut pb = lock(&p.playback)?;
            let store = lock(&p.store)?;
            let listened = pb.last_listened_ms;
            pb.log.finish(
                &store,
                listened,
                crate::playlog::EndReason::EndedBySystem,
                now_ms(),
            )?;
            pb.playing_uid = None;
            pb.last_listened_ms = 0;
            pb.preloaded_for = None;
        }
        let changed = lock(&p.playback)?.queue.set_hidden(marked);
        if changed {
            self.with_queue(|_, _| {})?;
        }
        // The widget snapshot and the smart-picks model follow.
        self.widgets_soon();
        if let Ok(mut r) = lock(&p.recs) {
            *r = None;
        }
        Ok(())
    }

    /// A tap on one song of a list: refused when that song is hidden.
    pub(super) fn refuse_hidden(&self, p: &Profile, song_id: i64) -> Result<(), EncoreError> {
        if is_hidden(&*lock(&p.store)?, song_id) {
            return Err(hidden_error());
        }
        Ok(())
    }

    /// Songs to add: refused only when every one of them is hidden (the queue drops the
    /// hidden ones itself).
    pub(super) fn refuse_all_hidden(
        &self,
        p: &Profile,
        song_ids: &[i64],
    ) -> Result<(), EncoreError> {
        let store = lock(&p.store)?;
        if !song_ids.is_empty() && song_ids.iter().all(|id| is_hidden(&store, *id)) {
            return Err(hidden_error());
        }
        Ok(())
    }
}

#[cfg_attr(feature = "uniffi", uniffi::export)]
impl EncoreCore {
    /// The open profile's "Hide explicit songs" setting (Settings, and the kid-profile
    /// switch), with which of its sources can mark a song explicit at all: only
    /// OpenSubsonic servers (Navidrome and others) and the device's own files do;
    /// Jellyfin, Emby and Plex have no explicit mark for songs, so nothing from them is
    /// hidden, and `note` says so for each.
    pub fn explicit_filter(&self) -> Result<ExplicitFilter, EncoreError> {
        let p = self.inner.profile()?;
        let hide = self.inner.hides_explicit(&p.id)?;
        let pin_needed_to_turn_off = lock(&self.inner.registry)?.pin(&p.id)?.is_some();
        let store = lock(&p.store)?;
        let counts = store.explicit_counts()?;
        let marked_songs = store.explicit_track_ids()?.len() as u32;
        let sources = store
            .sources()?
            .into_iter()
            .map(|s| {
                let kind = encore_sources::SourceKind::parse(&s.kind);
                let can_mark = kind.is_some_and(encore_sources::marks_explicit);
                ExplicitSource {
                    source_id: s.id,
                    note: (!can_mark).then(|| {
                        format!(
                            "{} has no explicit mark for songs, so none of its songs are hidden \
                             (unless the same song is on a source that marks it).",
                            s.name
                        )
                    }),
                    marked_songs: counts.get(&s.id).copied().unwrap_or(0),
                    name: s.name,
                    kind: s.kind,
                    can_mark,
                }
            })
            .collect();
        Ok(ExplicitFilter {
            hide_explicit: hide,
            pin_needed_to_turn_off,
            marked_songs,
            sources,
        })
    }

    /// Turn "Hide explicit songs" on or off for the open profile on this device. On takes
    /// effect at once everywhere (lists, the queue, smart picks, widgets). Off needs the
    /// profile's PIN when it has one (`pin`; a wrong one counts towards the lock-out as
    /// `unlock_profile` does): `NotAllowed` otherwise. Guest can't change it.
    pub fn set_hide_explicit(
        &self,
        hide: bool,
        pin: Option<String>,
    ) -> Result<ExplicitFilter, EncoreError> {
        let p = self.inner.profile()?;
        if lock(&p.playback)?.log.mode() == crate::playlog::ListeningMode::Guest {
            return Err(EncoreError::NotAllowed {
                reason: "Settings can't be changed in Guest mode".into(),
            });
        }
        if !hide && self.inner.hides_explicit(&p.id)? {
            let has_pin = lock(&self.inner.registry)?.pin(&p.id)?.is_some();
            if has_pin {
                let Some(pin) = pin.filter(|x| !x.is_empty()) else {
                    return Err(EncoreError::NotAllowed {
                        reason: "Enter this profile's PIN to show explicit songs".into(),
                    });
                };
                // The PIN check and its lock-out are unlock_profile's; the unlock it
                // leaves is taken back, unless one was waiting already.
                let waiting = lock(&self.inner.unlocked)?.contains(&p.id);
                self.unlock_profile(p.id.clone(), Some(pin))?;
                if !waiting {
                    lock(&self.inner.unlocked)?.remove(&p.id);
                }
            }
        }
        lock(&self.inner.registry)?.set_state(&key(&p.id), hide.then_some("1"))?;
        self.inner.apply_explicit(&p)?;
        self.explicit_filter()
    }
}
