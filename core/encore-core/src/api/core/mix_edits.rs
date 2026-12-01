//! What can happen to one mix (PLAN-PRODUCT 7.1; ADR core-0029): the listener renames it or
//! asks for other songs, and after three early skips in a row inside it the app quietly swaps
//! what is left of it in the queue.
//!
//! A name and a refreshed song list are kept beside the day's set, because the set is replaced
//! whole (by a rebuild here, or by the companion server's copy) and would lose them. A name
//! stays with the mix's ID; refreshed songs stay with the set they were made for. Regenerate
//! starts over. They are this device's, except on a pinned mix, whose copy syncs with the
//! pin (ADR core-0036).

use std::collections::{BTreeMap, HashSet};

use encore_recs as recs;
use encore_store::{IN_PROGRESS, Store};
use serde::{Deserialize, Serialize};

use super::recs::{MIX_SET_KEY, MOOD_MIXES_KEY, PINNED_KEY, params};
use super::{EncoreCore, Inner, lock, now_ms};
use crate::api::types::*;
use crate::queue::{ChosenBy as QueueChosen, NewItem, StartedFrom as QueueFrom};
use crate::tokens::tokens;

const EDITS_KEY: &str = "mixEdits";
const MAX_TITLE_CHARS: usize = 60;
/// Three early skips in a row inside a mix swap the rest of it.
const SKIPS_TO_SWAP: usize = 3;
/// Plays read to find the run.
const RECENT_READ: u32 = 40;
/// The skips count as in a row only this close together.
const SKIP_RUN_MS: i64 = 30 * 60_000;

#[derive(Debug, Clone, Default, Serialize, Deserialize)]
#[serde(rename_all = "camelCase", default)]
pub(super) struct MixEdit {
    /// The listener's name for it, and the one it had before.
    title: Option<String>,
    original: Option<String>,
    /// Refreshed songs, with the set (or, for a mood's mix, the day) they belong to.
    songs: Option<(i64, Vec<recs::Pick>, String)>,
}

fn edits_of(store: &Store) -> BTreeMap<String, MixEdit> {
    Inner::stored(store, EDITS_KEY).unwrap_or_default()
}

/// Put the kept names and refreshed songs on mixes made again. `stamp` says which set (or
/// day) these are.
pub(super) fn apply_edits(store: &Store, stamp: i64, mixes: &mut [recs::Mix]) {
    let edits = edits_of(store);
    for m in mixes {
        let Some(e) = edits.get(&m.id) else { continue };
        if let Some(title) = &e.title {
            m.title.clone_from(title);
        }
        if let Some((of, songs, subtitle)) = &e.songs
            && *of == stamp
        {
            m.songs.clone_from(songs);
            m.subtitle.clone_from(subtitle);
        }
    }
}

/// Regenerate starts over: every kept name and song list goes (a pinned mix keeps its own).
pub(super) fn forget_edits(store: &Store) -> Result<(), EncoreError> {
    Ok(store.set_recs_state(EDITS_KEY, None)?)
}

/// Change every kept copy of a mix: today's set, the pins and the moods.
fn change_copies(
    store: &Store,
    mix_id: &str,
    change: impl Fn(&mut recs::Mix),
) -> Result<(), EncoreError> {
    for key in [PINNED_KEY, MOOD_MIXES_KEY] {
        if let Some(mut list) = Inner::stored::<Vec<recs::Mix>>(store, key) {
            list.iter_mut().filter(|m| m.id == mix_id).for_each(&change);
            Inner::store_json(store, key, &list)?;
        }
    }
    if let Some(mut set) = Inner::stored::<recs::MixSet>(store, MIX_SET_KEY) {
        set.mixes
            .iter_mut()
            .filter(|m| m.id == mix_id)
            .for_each(&change);
        Inner::store_json(store, MIX_SET_KEY, &set)?;
    }
    Ok(())
}

fn gone() -> EncoreError {
    EncoreError::NotFound {
        reason: "That mix is no longer here".into(),
    }
}

#[cfg_attr(feature = "uniffi", uniffi::export)]
impl EncoreCore {
    /// Give a mix the listener's own name (up to 60 characters); an empty one brings back
    /// the name it had. The name is kept when the mix is pinned or saved as a playlist.
    pub fn rename_mix(&self, mix_id: String, title: String) -> Result<(), EncoreError> {
        let title = title.split_whitespace().collect::<Vec<_>>().join(" ");
        if title.chars().count() > MAX_TITLE_CHARS {
            return Err(EncoreError::NotAllowed {
                reason: "That name is too long: 60 characters at most".into(),
            });
        }
        let p = self.inner.profile()?;
        let pinned = {
            let store = lock(&p.store)?;
            let (mix, pinned, _) = self.inner.find_mix(&store, &mix_id).ok_or_else(gone)?;
            let mut edits = edits_of(&store);
            let edit = edits.entry(mix_id.clone()).or_default();
            let original = edit.original.clone().unwrap_or_else(|| mix.title.clone());
            let shown = if title.is_empty() {
                edit.title = None;
                edit.original = None;
                original
            } else {
                edit.title = Some(title.clone());
                edit.original = Some(original);
                title
            };
            Inner::store_json(&store, EDITS_KEY, &edits)?;
            change_copies(&store, &mix_id, |m| m.title.clone_from(&shown))?;
            pinned
        };
        if pinned {
            self.inner.share_pin(&p, &mix_id)?;
            self.send_soon();
        }
        self.inner.widgets_soon();
        Ok(())
    }

    /// Other songs for this one mix, in the same mood (Regenerate on a mix's page); the
    /// rest of the set stays. `NotAllowed` when the library has no other songs for it.
    pub fn refresh_mix(&self, mix_id: String) -> Result<MixPage, EncoreError> {
        if mix_id.starts_with("capsule-") {
            return Err(EncoreError::NotAllowed {
                reason: "A time capsule keeps what you played then".into(),
            });
        }
        let p = self.inner.profile()?;
        let (model, catalog, _) = self.inner.recs_model(&p)?;
        let day = self.inner.local_day(&p, now_ms());
        let pinned = {
            let store = lock(&p.store)?;
            let (mix, pinned, made) = self.inner.find_mix(&store, &mix_id).ok_or_else(gone)?;
            let current: Vec<String> = mix.songs.iter().map(|s| s.song_key.clone()).collect();
            let mut songs = recs::remix(
                &model,
                &catalog,
                &params(),
                &mix,
                &current,
                &[],
                current.len(),
            );
            if songs.is_empty() {
                return Err(EncoreError::NotAllowed {
                    reason: "There are no other songs for this mix yet".into(),
                });
            }
            // A small library: as many new ones as there are, then ones it had.
            for old in &mix.songs {
                if songs.len() >= current.len() {
                    break;
                }
                songs.push(old.clone());
            }
            let subtitle = recs::subtitle_of(&catalog, &songs);
            let stamp = if mix_id.starts_with("mood-") {
                day
            } else {
                made
            };
            let mut edits = edits_of(&store);
            edits.entry(mix_id.clone()).or_default().songs =
                Some((stamp, songs.clone(), subtitle.clone()));
            Inner::store_json(&store, EDITS_KEY, &edits)?;
            change_copies(&store, &mix_id, |m| {
                m.songs.clone_from(&songs);
                m.subtitle.clone_from(&subtitle);
            })?;
            pinned
        };
        // A downloaded mix is pinned: its downloads follow the new songs.
        if pinned {
            self.inner.share_pin(&p, &mix_id)?;
            self.send_soon();
            let _ = self.inner.reconcile_downloads(&p, None);
        }
        self.inner.widgets_soon();
        self.mix_page(&mix_id)
    }
}

impl Inner {
    /// Three early skips in a row inside the mix now playing: what is left of it in Up
    /// Next is swapped for other songs of its mood, away from what was skipped
    /// (PLAN-PRODUCT 7.1). Nothing is said; the queue just changes. Nothing happens while
    /// plays aren't recorded.
    pub(super) fn swap_skipped_mix(&self) -> Result<(), EncoreError> {
        let p = self.profile()?;
        let (mix_id, waiting, queued, swapped) = {
            let pb = lock(&p.playback)?;
            let v = pb.queue.view();
            let Some(current) = v.current else {
                return Ok(());
            };
            if current.started_from != QueueFrom::Mix {
                return Ok(());
            }
            let Some(mix_id) = current.context_id.clone() else {
                return Ok(());
            };
            let of_mix = |i: &&crate::queue::QueueItem| {
                i.started_from == QueueFrom::Mix && i.context_id.as_ref() == Some(&mix_id)
            };
            let waiting = v.up_next.iter().filter(of_mix).count();
            let queued: Vec<i64> = v
                .history
                .iter()
                .chain(v.current)
                .chain(v.up_next)
                .chain(v.autoplay)
                .map(|i| i.track_id)
                .collect();
            let swapped = pb
                .mix_swapped
                .as_ref()
                .filter(|s| s.0 == mix_id)
                .map(|s| s.1);
            (mix_id, waiting, queued, swapped)
        };
        if waiting == 0 {
            return Ok(());
        }
        let (mix, skipped, now_started, queued_keys) = {
            let store = lock(&p.store)?;
            // This device's latest plays, newest start first (other devices' synced
            // plays don't break a run here).
            let mut recent = store.recent_play_events(RECENT_READ)?;
            recent.retain(|e| e.device_id == self.config.device_id);
            recent.sort_by_key(|e| std::cmp::Reverse(e.started_utc_ms));
            let Some(open) = recent
                .first()
                .filter(|e| e.end_reason == IN_PROGRESS && e.context_id.as_ref() == Some(&mix_id))
            else {
                return Ok(());
            };
            let early = tokens().signal.early_skip_ms;
            let skipped: Vec<String> = recent
                .iter()
                .skip(1)
                .take_while(|e| {
                    e.context_id.as_ref() == Some(&mix_id)
                        && e.listened_ms < early
                        && matches!(
                            e.signal.as_deref(),
                            Some("skippedEarly" | "skippedUserPick")
                        )
                        && open.started_utc_ms - e.started_utc_ms <= SKIP_RUN_MS
                        && swapped.is_none_or(|at| e.started_utc_ms >= at)
                })
                .map(|e| e.song_key.clone())
                .collect();
            if skipped.len() < SKIPS_TO_SWAP {
                return Ok(());
            }
            let Some((mix, _, _)) = self.find_mix(&store, &mix_id) else {
                return Ok(());
            };
            let queued_keys: Vec<String> = queued
                .iter()
                .filter_map(|id| Self::key_of(&store, *id))
                .collect();
            (mix, skipped, open.started_utc_ms, queued_keys)
        };
        let (model, catalog, ids) = self.recs_model(&p)?;
        let avoid: HashSet<String> = mix
            .songs
            .iter()
            .map(|s| s.song_key.clone())
            .chain(queued_keys)
            .collect();
        let avoid: Vec<String> = avoid.into_iter().collect();
        let picks = recs::remix(&model, &catalog, &params(), &mix, &avoid, &skipped, waiting);
        let items: Vec<NewItem> = picks
            .iter()
            .filter_map(|s| ids.get(&s.song_key))
            .map(|&track_id| NewItem {
                track_id,
                chosen_by: QueueChosen::App,
                started_from: QueueFrom::Mix,
                context_id: Some(mix_id.clone()),
            })
            .collect();
        if items.is_empty() {
            return Ok(());
        }
        self.with_queue(|pb, _| {
            pb.mix_swapped = Some((mix_id.clone(), now_started));
            pb.queue.swap_context(&mix_id, QueueFrom::Mix, items);
        })?;
        Ok(())
    }
}
