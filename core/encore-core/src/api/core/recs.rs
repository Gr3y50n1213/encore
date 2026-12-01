//! Smart picks in the core (plan section 21; boards 15, 23, 37, 38;
//! docs/adr/core-0012): autoplay, radio, Smart shuffle, Why this song, feedback,
//! Not interested, the mixes and the Home shelves, the stats page, Reset and
//! Clear. The engine is `encore-recs`; this module feeds it from the profile's
//! store and turns its picks into songs.
//!
//! The model is rebuilt only when its inputs changed (a fingerprint of the play
//! log, likes, feedback, Not interested, the library and the epoch) or every 10
//! minutes for the time of day; picks read it, so the next-song decision is a
//! read, not a build.

use std::collections::HashMap;
use std::sync::Arc;

use encore_recs as recs;
use encore_store::{EventRecord, FeedbackRow, NotInterestedRow, Store};

use super::{EncoreCore, Inner, Profile, lock, now_ms};
use crate::api::types::*;
use crate::queue::{ChosenBy as QueueChosen, NewItem, StartedFrom as QueueFrom};

const MODEL_MAX_AGE_MS: i64 = 10 * 60_000;
const SESSION_GAP_MS: i64 = 30 * 60_000;
pub(super) const MIX_SET_KEY: &str = encore_store::MIX_SET_KEY;
pub(super) const PINNED_KEY: &str = encore_store::PINNED_MIXES_KEY;
const HIDDEN_KEY: &str = encore_store::HIDDEN_MIXES_KEY;
const TITLES_KEY: &str = "recentTitles";
const ADVENTURE_KEY: &str = "recs.adventurousness";
/// The mood mixes opened (Browse by mood), kept so pins, downloads and widgets find them.
pub(super) const MOOD_MIXES_KEY: &str = "moodMixes";
/// The learned ranker and what it was trained from (`recs::learn::Trained`; docs/adr/core-0020).
const RANKER_KEY: &str = "trainedRanker";

/// The model, the catalog it was built on, and song key to track ID.
pub(crate) type Built = (
    Arc<recs::Model>,
    Arc<recs::Catalog>,
    Arc<HashMap<String, i64>>,
);

/// The built model and what it was built from.
pub(crate) struct RecsCache {
    fingerprint: String,
    built_utc_ms: i64,
    learning: bool,
    model: Arc<recs::Model>,
    catalog: Arc<recs::Catalog>,
    /// Song key to a track row (the first with that key).
    ids: Arc<HashMap<String, i64>>,
}

impl std::fmt::Debug for RecsCache {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        f.debug_struct("RecsCache")
            .field("built_utc_ms", &self.built_utc_ms)
            .finish_non_exhaustive()
    }
}

pub(crate) fn params() -> recs::Params {
    recs::Params::default()
}

fn reason_of(r: &str) -> recs::NotInterestedReason {
    match r {
        "heardTooMuch" => recs::NotInterestedReason::HeardTooMuch,
        "wrongMoment" => recs::NotInterestedReason::WrongMoment,
        _ => recs::NotInterestedReason::NotMyTaste,
    }
}

fn reason_name(r: NotInterestedReason) -> &'static str {
    match r {
        NotInterestedReason::NotMyTaste => "notMyTaste",
        NotInterestedReason::HeardTooMuch => "heardTooMuch",
        NotInterestedReason::WrongMoment => "wrongMoment",
    }
}

fn api_reason(r: &str) -> NotInterestedReason {
    match r {
        "heardTooMuch" => NotInterestedReason::HeardTooMuch,
        "wrongMoment" => NotInterestedReason::WrongMoment,
        _ => NotInterestedReason::NotMyTaste,
    }
}

fn time_of_day(b: u8) -> TimeOfDay {
    match b {
        0 => TimeOfDay::Night,
        1 => TimeOfDay::Morning,
        2 => TimeOfDay::Afternoon,
        _ => TimeOfDay::Evening,
    }
}

fn mix_kind(s: recs::MixSlot) -> MixKind {
    match s {
        recs::MixSlot::Strongest => MixKind::Strongest,
        recs::MixSlot::Second => MixKind::Second,
        recs::MixSlot::TimeOfDay => MixKind::TimeOfDay,
        recs::MixSlot::Drift => MixKind::Drift,
        recs::MixSlot::Stretch => MixKind::Stretch,
        recs::MixSlot::Family => MixKind::Family,
        recs::MixSlot::Starter => MixKind::Starter,
        recs::MixSlot::Mood => MixKind::Mood,
        recs::MixSlot::Capsule => MixKind::Capsule,
    }
}

/// The analysed songs as the engine wants them, by song key: the projection of the embedding
/// (empty when only the basic profile exists) and the plain measures.
fn sounds_of(store: &Store) -> Result<HashMap<String, recs::Sound>, EncoreError> {
    let mut out = HashMap::new();
    for row in store.sounds_ok()? {
        let Some(profile) = row
            .profile
            .as_deref()
            .and_then(encore_analysis::SoundProfile::decode)
        else {
            continue;
        };
        let projection = match (row.model.as_deref(), row.embedding.as_deref()) {
            (Some(m), Some(e)) if m == encore_analysis::MODEL_NAME => {
                encore_analysis::project_encoded(e).unwrap_or_default()
            }
            _ => Vec::new(),
        };
        let byte = |v: f32| (v.clamp(0.0, 1.0) * 255.0).round() as u8;
        out.insert(
            row.song_key,
            recs::Sound {
                projection,
                bpm_tenths: (profile.bpm * 10.0).round().clamp(0.0, 65_535.0) as u16,
                energy: byte(profile.energy),
                brightness: byte(profile.brightness),
                dynamics: byte(profile.dynamics),
                key: profile
                    .key
                    .map_or(255, |k| k.pitch_class % 12 + if k.major { 0 } else { 12 }),
            },
        );
    }
    Ok(out)
}

/// The engine's inputs from the store. `learn`: false gives the model only the
/// library (Guest and Learn-from-my-listening-off use the plain fallbacks). While the
/// profile hides explicit songs they aren't in the catalog at all, so nothing the engine
/// makes (mixes, Autoplay, radio, moods, "sounds like") can hold one (ADR core-0026).
fn inputs(
    store: &Store,
    learn: bool,
) -> Result<(recs::Catalog, recs::History, HashMap<String, i64>), EncoreError> {
    inputs_with(store, learn, store.hides_explicit())
}

/// The whole library as the smart-picks catalog has it, explicit songs included (the
/// recap reads it, and the companion server gets the same list).
pub(super) fn library_songs(store: &Store) -> Result<Vec<recs::Song>, EncoreError> {
    Ok(inputs_with(store, false, false)?.0.songs().to_vec())
}

/// [`inputs`], keeping or leaving out the songs marked explicit.
fn inputs_with(
    store: &Store,
    learn: bool,
    drop_explicit: bool,
) -> Result<(recs::Catalog, recs::History, HashMap<String, i64>), EncoreError> {
    let mut rows = store.recs_songs()?;
    if drop_explicit {
        rows.retain(|r| !r.explicit);
    }
    let mut ids = HashMap::new();
    // What the analysed songs sound like (Phase 10). Without Learn from my listening the engine
    // still gets it: it is about the songs, not the person.
    let mut sounds = sounds_of(store)?;
    let songs: Vec<recs::Song> = rows
        .into_iter()
        .map(|r| {
            ids.insert(r.song_key.clone(), r.track_id);
            recs::Song {
                sound: sounds.remove(&r.song_key),
                key: r.song_key,
                title: r.title,
                artists: r.artists,
                album: r.album,
                album_artist: Some(r.album_artist),
                genres: r.genres,
                year: r.year,
                duration_ms: r.duration_ms,
                added_utc_ms: r.added_utc_ms,
                server_play_count: if learn { r.server_play_count } else { 0 },
                server_last_played_utc_ms: if learn {
                    r.server_last_played_utc_ms
                } else {
                    None
                },
                server_favorite: r.favorite,
                explicit: r.explicit,
            }
        })
        .collect();
    let catalog = recs::Catalog::new(songs);
    if !learn {
        return Ok((catalog, recs::History::default(), ids));
    }
    let rows = store.recs_plays()?;
    let mix_plays = rows
        .iter()
        .filter(|p| p.started_from == "mix")
        .filter_map(|p| {
            Some(recs::MixPlay {
                mix_id: p.context_id.clone()?,
                song_key: p.song_key.clone(),
                started_utc_ms: p.started_utc_ms,
                listened_ms: p.listened_ms,
                outcome: p.signal.as_deref().and_then(recs::Outcome::from_signal),
            })
        })
        .collect();
    let plays = rows
        .into_iter()
        .map(|p| recs::Play {
            outcome: p.signal.as_deref().and_then(recs::Outcome::from_signal),
            app_chosen: p.chosen_by == "app",
            strong_intent: matches!(p.started_from.as_str(), "search" | "queue" | "history"),
            song_key: p.song_key,
            started_utc_ms: p.started_utc_ms,
            utc_offset_minutes: p.utc_offset_minutes,
            listened_ms: p.listened_ms,
        })
        .collect();
    let history = recs::History {
        plays,
        mix_plays,
        likes: store.likes_with_times()?,
        // Songs added to a playlist, and songs downloaded by hand (section 21, +1.5).
        added: {
            let mut a = store.playlist_adds()?;
            a.extend(store.download_signals()?);
            a
        },
        feedback: store
            .feedback_rows()?
            .into_iter()
            .map(|f| recs::Feedback {
                song_key: f.song_key,
                more: f.more,
                at_utc_ms: f.at_utc_ms,
                bucket: f.bucket,
            })
            .collect(),
        not_interested: store
            .not_interested_rows()?
            .into_iter()
            .filter(|r| !r.removed)
            .map(|r| recs::NotInterested {
                scope: if r.scope == "artist" {
                    recs::Scope::Artist(r.value)
                } else {
                    recs::Scope::Song(r.value)
                },
                reason: reason_of(&r.reason),
                at_utc_ms: r.at_utc_ms,
                bucket: r.bucket,
            })
            .collect(),
        epoch_start_utc_ms: store
            .state_number(encore_store::EPOCH_KEY)?
            .unwrap_or(i64::MIN),
        household: super::household::household_pairs(store)?,
    };
    Ok((catalog, history, ids))
}

impl Inner {
    fn learns(&self, p: &Profile) -> Result<bool, EncoreError> {
        use crate::playlog::ListeningMode as M;
        Ok(!matches!(
            lock(&p.playback)?.log.mode(),
            M::Guest | M::LearningOff
        ))
    }

    pub(super) fn utc_offset(&self, p: &Profile) -> i32 {
        lock(&p.playback)
            .map(|pb| pb.utc_offset_minutes)
            .unwrap_or(0)
    }

    /// The model, rebuilt when its inputs changed or it is 10 minutes old.
    pub(super) fn recs_model(&self, p: &Profile) -> Result<Built, EncoreError> {
        let learn = self.learns(p)?;
        let now = now_ms();
        let fingerprint = format!("{}|{learn}", lock(&p.store)?.recs_fingerprint()?);
        if let Some(c) = lock(&p.recs)?.as_ref()
            && c.fingerprint == fingerprint
            && c.learning == learn
            && now - c.built_utc_ms < MODEL_MAX_AGE_MS
        {
            return Ok((c.model.clone(), c.catalog.clone(), c.ids.clone()));
        }
        let (catalog, history, ids) = inputs(&*lock(&p.store)?, learn)?;
        // The learned ranker, when this profile has one from this learning epoch (Phase 10).
        let trained: Option<recs::learn::Trained> = if learn {
            Self::stored(&*lock(&p.store)?, RANKER_KEY)
        } else {
            None
        };
        let ranker = trained
            .as_ref()
            .and_then(|t| t.ranker_for(&history))
            .cloned()
            .map(Arc::new);
        let model = recs::Model::build(&history, &catalog, &params(), now, self.utc_offset(p))
            .with_ranker(ranker);
        let cache = RecsCache {
            fingerprint,
            built_utc_ms: now,
            learning: learn,
            model: Arc::new(model),
            catalog: Arc::new(catalog),
            ids: Arc::new(ids),
        };
        let out = (
            cache.model.clone(),
            cache.catalog.clone(),
            cache.ids.clone(),
        );
        *lock(&p.recs)? = Some(cache);
        Ok(out)
    }

    fn adventurousness_percent(&self, p: &Profile, plays: u32) -> Result<u32, EncoreError> {
        // Exploration is fixed at Balanced while still learning (section 21).
        let setting = lock(&p.store)?.setting(ADVENTURE_KEY)?;
        let pct = match setting.as_deref() {
            _ if plays < params().full_from_plays => 10,
            Some("familiar") => 5,
            Some("adventurous") => 20,
            _ => 10,
        };
        Ok(pct)
    }

    pub(super) fn key_of(store: &Store, track_id: i64) -> Option<String> {
        store.track(track_id).ok().map(|t| t.song_key)
    }

    /// What the moment looks like for the engine: the current song and the last 5
    /// finished as seeds, everything queued excluded, and this session's skips and
    /// likes (the in-session adjustment), read from the log.
    pub(super) fn context(
        &self,
        p: &Profile,
        model: &recs::Model,
    ) -> Result<recs::Context, EncoreError> {
        // Playback before store, as everywhere else (the lock order).
        let pb = lock(&p.playback)?;
        let store = lock(&p.store)?;
        let v = pb.queue.view();
        let mut seeds = Vec::new();
        if let Some(c) = v.current.and_then(|c| Self::key_of(&store, c.track_id)) {
            seeds.push(c);
        }
        if let Some(r) = &pb.radio_seed {
            seeds.retain(|k| k != r);
            seeds.insert(0, r.clone());
        }
        let mut exclude: Vec<String> = Vec::new();
        for item in v
            .history
            .iter()
            .rev()
            .take(50)
            .chain(v.up_next)
            .chain(v.autoplay)
        {
            if let Some(k) = Self::key_of(&store, item.track_id) {
                exclude.push(k);
            }
        }
        // This session: plays since the last 30-minute gap.
        let now = now_ms();
        let recent = store.recent_play_events(60)?;
        let mut session = Vec::new();
        let mut last = now;
        for e in &recent {
            if last - e.started_utc_ms > SESSION_GAP_MS {
                break;
            }
            last = e.started_utc_ms;
            session.push(e);
        }
        let mut finished = 0;
        for e in &session {
            if e.signal.as_deref() == Some("finished") && finished < 5 {
                if !seeds.contains(&e.song_key) {
                    seeds.push(e.song_key.clone());
                }
                finished += 1;
            }
        }
        let early_skips_in_a_row = session
            .iter()
            .take_while(|e| e.chosen_by == "app" && e.signal.as_deref() == Some("skippedEarly"))
            .count() as u32;
        let pushed_away = session
            .iter()
            .filter(|e| e.chosen_by == "app" && e.signal.as_deref() == Some("skippedEarly"))
            .map(|e| e.song_key.clone())
            .collect();
        let since = session.last().map_or(now, |e| e.started_utc_ms);
        let pulled_toward = store
            .likes_with_times()?
            .into_iter()
            .filter(|(_, t)| *t >= since)
            .max_by_key(|(_, t)| *t)
            .map(|(k, _)| k);
        let only = self.playable_keys(&store)?;
        drop(store);
        drop(pb);
        Ok(recs::Context {
            seeds,
            exclude,
            early_skips_in_a_row,
            pushed_away,
            pulled_toward,
            exploration_percent: self.adventurousness_percent(p, model.plays_counted)?,
            // Offline (Phase 8; board 37): picks only from what can play.
            only,
            // ADR core-0026 (the catalog has none of them then either).
            hide_explicit: lock(&p.store)?.hides_explicit(),
            seed: now as u64,
        })
    }

    fn items(ids: &HashMap<String, i64>, picks: &[recs::Pick], from: QueueFrom) -> Vec<NewItem> {
        picks
            .iter()
            .filter_map(|x| ids.get(&x.song_key))
            .map(|&id| NewItem {
                track_id: id,
                chosen_by: QueueChosen::App,
                started_from: from,
                context_id: None,
            })
            .collect()
    }

    /// Fill the Autoplay section (board 37: 10 songs, refilled when fewer than 5
    /// are upcoming; touches only the Autoplay section). `force` refills anyway.
    pub(super) fn refill_autoplay(&self, force: bool) -> Result<Option<QueueState>, EncoreError> {
        let p = self.profile()?;
        {
            let pb = lock(&p.playback)?;
            let v = pb.queue.view();
            if !v.autoplay_enabled || v.current.is_none() {
                return Ok(None);
            }
            if !force && v.up_next.len() + v.autoplay.len() >= 5 {
                return Ok(None);
            }
        }
        let (model, catalog, ids) = self.recs_model(&p)?;
        let ctx = self.context(&p, &model)?;
        let radio = lock(&p.playback)?.radio_seed.clone();
        let picks = match &radio {
            Some(seed) => recs::radio(&model, &catalog, seed, &ctx, 10, &params()),
            None => recs::autoplay(&model, &catalog, &ctx, 10, &params()),
        };
        let from = if radio.is_some() {
            QueueFrom::Radio
        } else {
            QueueFrom::Autoplay
        };
        let items = Self::items(&ids, &picks, from);
        let (_, state) = self.with_queue(|pb, _| pb.queue.set_autoplay(items))?;
        Ok(Some(state))
    }

    fn pick_reason(
        &self,
        store: &Store,
        ids: &HashMap<String, i64>,
        r: &recs::Reason,
    ) -> PickReason {
        let song_of = |k: &str| {
            ids.get(k)
                .and_then(|id| store.track(*id).ok())
                .map(Song::from)
        };
        let mut out = PickReason {
            kind: ReasonKind::YouLikedIt,
            song: None,
            count: None,
            of: None,
            days: None,
            time_of_day: None,
            artist: None,
            genre: None,
        };
        match r {
            recs::Reason::FinishedOften {
                song_key,
                finished,
                of,
            } => {
                out.kind = ReasonKind::FinishedOften;
                out.song = song_of(song_key);
                out.count = Some(*finished);
                out.of = Some(*of);
            }
            recs::Reason::PlayedTogether { song_key } => {
                out.kind = ReasonKind::PlayedTogether;
                out.song = song_of(song_key);
            }
            recs::Reason::TimeOfDay { bucket } => {
                out.kind = ReasonKind::TimeOfDay;
                out.time_of_day = Some(time_of_day(*bucket));
            }
            recs::Reason::YouLikedIt => out.kind = ReasonKind::YouLikedIt,
            recs::Reason::Rediscover { days } => {
                out.kind = ReasonKind::Rediscover;
                out.days = Some(*days);
            }
            recs::Reason::SameArtist { artist } => {
                out.kind = ReasonKind::SameArtist;
                out.artist = Some(artist.clone());
            }
            recs::Reason::SameGenre { genre } => {
                out.kind = ReasonKind::SameGenre;
                out.genre = Some(genre.clone());
            }
            recs::Reason::PlayedElsewhere { count } => {
                out.kind = ReasonKind::PlayedElsewhere;
                out.count = Some(*count);
            }
            recs::Reason::NewToYou => out.kind = ReasonKind::NewToYou,
            recs::Reason::RecentlyAdded => out.kind = ReasonKind::RecentlyAdded,
        }
        out
    }

    pub(super) fn record_event(
        &self,
        p: &Profile,
        kind: &str,
        payload: serde_json::Value,
    ) -> Result<(), EncoreError> {
        let now = now_ms();
        let hlc = lock(&p.edits_clock)?.tick(now);
        lock(&p.store)?.insert_event(&EventRecord {
            id: crate::edits::new_id(),
            device_id: self.config.device_id.clone(),
            hlc: hlc.to_string(),
            kind: kind.to_owned(),
            payload: payload.to_string(),
            created_utc_ms: now,
        })?;
        Ok(())
    }

    fn bucket_now(&self, p: &Profile) -> u8 {
        recs::bucket_of(now_ms(), self.utc_offset(p))
    }

    // ------------------------------------------------------------- mixes

    pub(super) fn local_day(&self, p: &Profile, t: i64) -> i64 {
        (t + i64::from(self.utc_offset(p)) * 60_000).div_euclid(recs::DAY_MS)
    }

    pub(super) fn stored<T: serde::de::DeserializeOwned>(store: &Store, key: &str) -> Option<T> {
        store
            .recs_state(key)
            .ok()
            .flatten()
            .and_then(|v| serde_json::from_str(&v).ok())
    }

    pub(super) fn store_json<T: serde::Serialize>(
        store: &Store,
        key: &str,
        v: &T,
    ) -> Result<(), EncoreError> {
        let json = serde_json::to_string(v).map_err(EncoreError::internal)?;
        Ok(store.set_recs_state(key, Some(&json))?)
    }

    /// Today's mix set: built on this device at the first request after the profile's
    /// refresh hour (06:00 local time unless chosen), after 25 or more new plays, or on Regenerate; never replaced while one
    /// of its mixes is playing.
    pub(super) fn mix_set(&self, regenerate: bool) -> Result<recs::MixSet, EncoreError> {
        let p = self.profile()?;
        let (model, catalog, _) = self.recs_model(&p)?;
        let now = now_ms();
        let offset = self.utc_offset(&p);
        let today = self.local_day(&p, now);
        let local_hour = (now + i64::from(offset) * 60_000).rem_euclid(recs::DAY_MS) / 3_600_000;
        // What is playing, read before the store lock (playback comes first).
        let playing_context = lock(&p.playback)?
            .queue
            .current()
            .and_then(|c| c.context_id.clone());
        let store = lock(&p.store)?;
        let refresh_hour = i64::from(store.mix_choice()?.1);
        let old: Option<recs::MixSet> = Self::stored(&store, MIX_SET_KEY);
        if let Some(old) = &old {
            let playing = playing_context
                .as_ref()
                .is_some_and(|id| old.mixes.iter().any(|m| &m.id == id));
            let due_by_day = old.day < today && (local_hour >= refresh_hour || old.day < today - 1);
            let due_by_plays = model.plays_counted >= old.plays_counted + 25;
            let changed_stage = old.learning != (model.plays_counted < params().full_from_plays);
            if playing || !(regenerate || due_by_day || due_by_plays || changed_stage) {
                return Ok(old.clone());
            }
        }
        let hidden: Vec<String> = Self::stored(&store, HIDDEN_KEY).unwrap_or_default();
        let recent: Vec<(i64, String)> = Self::stored(&store, TITLES_KEY).unwrap_or_default();
        let recent_titles: Vec<String> = recent
            .iter()
            .filter(|(d, _)| today - d <= 14)
            .map(|(_, t)| t.clone())
            .collect();
        let mut set = recs::build_mixes(
            &model,
            &catalog,
            &params(),
            &recs::Previous {
                set: old.as_ref(),
                hidden: &hidden,
                recent_titles: &recent_titles,
                regenerate,
            },
        );
        // The listener's own names stay with the mixes (mix_edits.rs).
        super::mix_edits::apply_edits(&store, set.made_utc_ms, &mut set.mixes);
        Self::store_json(&store, MIX_SET_KEY, &set)?;
        let mut titles: Vec<(i64, String)> = recent
            .into_iter()
            .filter(|(d, _)| today - d <= 14)
            .collect();
        for m in &set.mixes {
            if !titles.iter().any(|(_, t)| *t == m.title) {
                titles.push((today, m.title.clone()));
            }
        }
        Self::store_json(&store, TITLES_KEY, &titles)?;
        Ok(set)
    }

    pub(super) fn pinned(&self, store: &Store) -> Vec<recs::Mix> {
        // One at a time: a pin from a newer app that this one can't read is left out,
        // not the whole list.
        Self::stored::<Vec<serde_json::Value>>(store, PINNED_KEY)
            .unwrap_or_default()
            .into_iter()
            .filter_map(|m| serde_json::from_value(m).ok())
            .collect()
    }

    /// Say a mix is pinned (as it is now) or unpinned, to the profile's other devices
    /// and the companion server (ADR core-0036). A Guest's word stays here.
    pub(super) fn share_pin(&self, p: &Profile, mix_id: &str) -> Result<(), EncoreError> {
        let guest = self.in_guest(p)?;
        let hlc = lock(&p.edits_clock)?.tick(now_ms()).to_string();
        let store = lock(&p.store)?;
        let mix = self.pinned(&store).into_iter().find(|m| m.id == mix_id);
        let payload = serde_json::json!({
            "mixId": mix_id, "pinned": mix.is_some(), "mix": mix,
        });
        self.keep_mix_word(&store, guest, "mixPin", &hlc, payload)
    }

    /// Mark a pin or a hide as said now and, outside Guest, keep its event to send.
    fn keep_mix_word(
        &self,
        store: &Store,
        guest: bool,
        kind: &str,
        hlc: &str,
        payload: serde_json::Value,
    ) -> Result<(), EncoreError> {
        // A Guest's mark has no clock, so any device's word replaces it and it is
        // never taken for one still to be announced.
        let (hlc, device) = if guest {
            ("", "")
        } else {
            (hlc, self.config.device_id.as_str())
        };
        let id = payload["mixId"].as_str().unwrap_or_default();
        if kind == "mixPin" {
            let pinned = payload["pinned"].as_bool().unwrap_or(false);
            store.apply_mix_pin(id, pinned, &payload["mix"], hlc, device)?;
        } else {
            let hidden = payload["hidden"].as_bool().unwrap_or(false);
            store.apply_mix_hide(id, hidden, &payload["mix"], hlc, device)?;
        }
        if !guest {
            store.insert_event(&EventRecord {
                id: crate::edits::new_id(),
                device_id: self.config.device_id.clone(),
                hlc: hlc.to_owned(),
                kind: kind.to_owned(),
                payload: payload.to_string(),
                created_utc_ms: now_ms(),
            })?;
        }
        Ok(())
    }

    /// Announce the pins made before pins synced: each once.
    pub(super) fn share_old_pins(&self, p: &Profile) -> Result<(), EncoreError> {
        if self.in_guest(p)? {
            return Ok(());
        }
        let unsaid: Vec<String> = {
            let store = lock(&p.store)?;
            let mut ids = Vec::new();
            // Oldest first, so the other devices list them in the same order.
            for m in self.pinned(&store).into_iter().rev() {
                if !store.mix_pin_marked(&m.id)? {
                    ids.push(m.id);
                }
            }
            ids
        };
        for id in unsaid {
            self.share_pin(p, &id)?;
        }
        Ok(())
    }

    /// Today's set as it was last built or fetched, without building one (None
    /// before the first build). Widgets and `play_mix` read it (Phase 9).
    pub(super) fn stored_mix_set(store: &Store) -> Option<recs::MixSet> {
        // None while Made for you is off.
        if !store.mix_choice().ok()?.0 {
            return None;
        }
        Self::stored(store, MIX_SET_KEY)
    }

    fn summary(
        &self,
        ids: &HashMap<String, i64>,
        store: &Store,
        m: &recs::Mix,
        pinned: bool,
        made: i64,
    ) -> MixSummary {
        let mut covers = Vec::new();
        let mut albums = Vec::new();
        for s in &m.songs {
            if let Some(id) = ids.get(&s.song_key)
                && let Ok(t) = store.track(*id)
            {
                if !albums.contains(&t.album_title) {
                    albums.push(t.album_title.clone());
                    covers.push(*id);
                }
                if covers.len() == 4 {
                    break;
                }
            }
        }
        MixSummary {
            mix_id: m.id.clone(),
            kind: mix_kind(m.slot),
            title: m.title.clone(),
            subtitle: m.subtitle.clone(),
            cover_song_ids: covers,
            song_count: m
                .songs
                .iter()
                .filter(|s| ids.contains_key(&s.song_key))
                .count() as u32,
            pinned,
            made_utc_ms: made,
        }
    }

    pub(super) fn find_mix(&self, store: &Store, mix_id: &str) -> Option<(recs::Mix, bool, i64)> {
        if let Some(m) = self.pinned(store).into_iter().find(|m| m.id == mix_id) {
            return Some((m, true, 0));
        }
        // A mood's mix as last opened; else today's set, where a new listener's calm and lively
        // mixes are mood mixes too.
        // Time capsules are kept the same way, as last listed.
        if mix_id.starts_with("mood-") || mix_id.starts_with("capsule-") {
            let kept: Vec<recs::Mix> = Self::stored(store, MOOD_MIXES_KEY).unwrap_or_default();
            if let Some(m) = kept.into_iter().find(|m| m.id == mix_id) {
                return Some((m, false, 0));
            }
        }
        let set: recs::MixSet = Self::stored(store, MIX_SET_KEY)?;
        let made = set.made_utc_ms;
        set.mixes
            .into_iter()
            .find(|m| m.id == mix_id)
            .map(|m| (m, false, made))
    }
}

#[cfg_attr(feature = "uniffi", uniffi::export)]
impl EncoreCore {
    /// Fill Autoplay now with 10 songs seeded by the current song and the last ones
    /// finished (the core also does this by itself when fewer than 5 are
    /// upcoming). Only the Autoplay section changes; songs the user queued are
    /// never touched.
    pub fn refresh_autoplay(&self) -> Result<QueueState, EncoreError> {
        match self.inner.refill_autoplay(true)? {
            Some(s) => Ok(s),
            None => self.queue(),
        }
    }

    /// Radio from a song, album, artist or playlist (section 21): it plays the
    /// seed, then Autoplay keeps the seed for the whole session.
    pub fn start_radio(&self, seed: RadioSeed, id: i64) -> Result<QueueState, EncoreError> {
        let p = self.inner.profile()?;
        let songs: Vec<i64> = {
            let store = lock(&p.store)?;
            match seed {
                RadioSeed::Song => vec![id],
                RadioSeed::Album => store.album_tracks(id)?.into_iter().map(|t| t.id).collect(),
                RadioSeed::Artist => store
                    .artist_tracks(
                        id,
                        encore_store::Page {
                            offset: 0,
                            limit: 50,
                        },
                    )?
                    .into_iter()
                    .map(|t| t.id)
                    .collect(),
                RadioSeed::Playlist => {
                    let source = store
                        .playlist_record(id)?
                        .ok_or_else(|| EncoreError::NotFound {
                            reason: "That playlist isn't in your library".into(),
                        })?
                        .source_id;
                    store
                        .playlist_items(id)?
                        .into_iter()
                        .filter_map(|r| {
                            store.track_by_item(source, &r.track_item_id).ok().flatten()
                        })
                        .map(|t| t.id)
                        .collect()
                }
            }
        };
        let first = *songs.first().ok_or_else(|| EncoreError::NotFound {
            reason: "Nothing to start a radio from".into(),
        })?;
        let key = Inner::key_of(&*lock(&p.store)?, first);
        self.play(
            vec![first],
            0,
            StartedFrom::Radio,
            Some(format!("radio-{id}")),
        )?;
        lock(&p.playback)?.radio_seed = key;
        self.refresh_autoplay()
    }

    /// Smart shuffle (section 21, New): the list shuffled, with one suggestion
    /// after every 4 songs. Suggestions have `chosen_by` App (show the spark mark;
    /// a swipe removes one).
    pub fn smart_shuffle(
        &self,
        song_ids: Vec<i64>,
        started_from: StartedFrom,
        context_id: Option<String>,
    ) -> Result<QueueState, EncoreError> {
        let p = self.inner.profile()?;
        // Offline (Phase 8): shuffle what can play.
        let song_ids = self.inner.offline_songs(&p, &song_ids)?;
        let (model, catalog, ids) = self.inner.recs_model(&p)?;
        let keys: Vec<String> = {
            let store = lock(&p.store)?;
            song_ids
                .iter()
                .filter_map(|id| Inner::key_of(&store, *id))
                .collect()
        };
        let ctx = self.inner.context(&p, &model)?;
        let order = recs::smart_shuffle(&model, &catalog, &keys, &ctx, &params());
        let items: Vec<NewItem> = order
            .iter()
            .filter_map(|(k, suggested)| {
                ids.get(k).map(|&id| NewItem {
                    track_id: id,
                    chosen_by: if *suggested {
                        QueueChosen::App
                    } else {
                        QueueChosen::User
                    },
                    started_from: if *suggested {
                        QueueFrom::SmartShuffle
                    } else {
                        started_from.into()
                    },
                    context_id: context_id.clone(),
                })
            })
            .collect();
        lock(&p.playback)?.radio_seed = None;
        Ok(self.inner.with_queue(|pb, _| pb.queue.play_smart(items))?.1)
    }

    /// Why this song (board 38): one or two reasons and up to two "sounds like".
    pub fn why_this_song(&self, song_id: i64) -> Result<WhyThisSong, EncoreError> {
        let p = self.inner.profile()?;
        let (model, catalog, ids) = self.inner.recs_model(&p)?;
        let key =
            Inner::key_of(&*lock(&p.store)?, song_id).ok_or_else(|| EncoreError::NotFound {
                reason: "That song isn't in your library".into(),
            })?;
        let ctx = self.inner.context(&p, &model)?;
        let reasons = recs::why(&model, &catalog, &key, &ctx);
        let alike = recs::sounds_like(&model, &catalog, &key, 2);
        let store = lock(&p.store)?;
        Ok(WhyThisSong {
            reasons: reasons
                .iter()
                .map(|r| self.inner.pick_reason(&store, &ids, r))
                .collect(),
            sounds_like: alike
                .iter()
                .filter_map(|k| ids.get(k).and_then(|id| store.track(*id).ok()))
                .map(Song::from)
                .collect(),
        })
    }

    /// More like this (+1.5 for the song and its neighbours here; not a like) or
    /// Fewer like this (-1). Show a one-line confirmation.
    pub fn more_like_this(&self, song_id: i64) -> Result<(), EncoreError> {
        self.feedback(song_id, true)
    }

    pub fn fewer_like_this(&self, song_id: i64) -> Result<(), EncoreError> {
        self.feedback(song_id, false)
    }

    /// Not interested in a song (board 38): it leaves every smart surface at once
    /// but still plays when picked. Undo for 5 s with `remove_not_interested`.
    pub fn not_interested_song(
        &self,
        song_id: i64,
        reason: NotInterestedReason,
    ) -> Result<NotInterestedItem, EncoreError> {
        let p = self.inner.profile()?;
        let (key, title) = {
            let store = lock(&p.store)?;
            let t = store.track(song_id).map_err(|_| EncoreError::NotFound {
                reason: "That song isn't in your library".into(),
            })?;
            (t.song_key.clone(), t.title.clone())
        };
        self.put_not_interested("song", &key, &title, reason, false)?;
        Ok(NotInterestedItem {
            song_id: Some(song_id),
            artist: None,
            label: title,
            reason,
            added_utc_ms: now_ms(),
        })
    }

    /// Not interested in an artist: none of their songs are suggested.
    pub fn not_interested_artist(
        &self,
        artist: String,
        reason: NotInterestedReason,
    ) -> Result<NotInterestedItem, EncoreError> {
        self.put_not_interested("artist", &artist, &artist, reason, false)?;
        Ok(NotInterestedItem {
            song_id: None,
            artist: Some(artist.clone()),
            label: artist,
            reason,
            added_utc_ms: now_ms(),
        })
    }

    /// Undo, or remove from Settings' list.
    pub fn remove_not_interested(&self, item: NotInterestedItem) -> Result<(), EncoreError> {
        let p = self.inner.profile()?;
        let (scope, value) = match (&item.song_id, &item.artist) {
            (Some(id), _) => (
                "song",
                Inner::key_of(&*lock(&p.store)?, *id).unwrap_or_default(),
            ),
            (None, Some(a)) => ("artist", a.clone()),
            _ => return Ok(()),
        };
        self.put_not_interested(scope, &value, &item.label, item.reason, true)
    }

    /// Settings, Not interested.
    pub fn not_interested_list(&self) -> Result<Vec<NotInterestedItem>, EncoreError> {
        let p = self.inner.profile()?;
        let store = lock(&p.store)?;
        Ok(store
            .not_interested_rows()?
            .into_iter()
            .filter(|r| !r.removed)
            .map(|r| NotInterestedItem {
                song_id: (r.scope == "song")
                    .then(|| store.track_ids_for_key(&r.value).ok()?.first().copied())
                    .flatten(),
                artist: (r.scope == "artist").then(|| r.value.clone()),
                label: r.label,
                reason: api_reason(&r.reason),
                added_utc_ms: r.at_utc_ms,
            })
            .collect())
    }

    /// Clear list (Not interested has its own; Reset suggestions leaves it).
    pub fn clear_not_interested(&self) -> Result<(), EncoreError> {
        for item in self.not_interested_list()? {
            self.remove_not_interested(item)?;
        }
        Ok(())
    }

    /// How adventurous (board 38); applies from the next refill.
    pub fn set_adventurousness(&self, level: Adventurousness) -> Result<(), EncoreError> {
        let p = self.inner.profile()?;
        let v = match level {
            Adventurousness::Familiar => "familiar",
            Adventurousness::Balanced => "balanced",
            Adventurousness::Adventurous => "adventurous",
        };
        Ok(lock(&p.store)?.set_setting(ADVENTURE_KEY, v)?)
    }

    pub fn adventurousness(&self) -> Result<Adventurousness, EncoreError> {
        let p = self.inner.profile()?;
        Ok(match lock(&p.store)?.setting(ADVENTURE_KEY)?.as_deref() {
            Some("familiar") => Adventurousness::Familiar,
            Some("adventurous") => Adventurousness::Adventurous,
            _ => Adventurousness::Balanced,
        })
    }

    /// Reset suggestions (board 38, note 5): a new learning epoch. Plays and
    /// feedback before now stop counting; likes, playlists, history and the Not
    /// interested list stay. Syncs as a tombstone no device can undo.
    pub fn reset_suggestions(&self) -> Result<(), EncoreError> {
        let p = self.inner.profile()?;
        let now = now_ms();
        lock(&p.store)?.raise_state(encore_store::EPOCH_KEY, now)?;
        lock(&p.store)?.set_recs_state(MIX_SET_KEY, None)?;
        lock(&p.store)?.set_recs_state(RANKER_KEY, None)?;
        lock(&p.store)?.set_recs_state(MOOD_MIXES_KEY, None)?;
        lock(&p.store)?.forget_mix_copies()?;
        self.inner.record_event(
            &p,
            "resetSuggestions",
            serde_json::json!({ "epochUtcMs": now }),
        )?;
        *lock(&p.recs)? = None;
        // Today's set is gone, so is Next up (Phase 9).
        self.inner.widgets_soon();
        self.send_soon();
        Ok(())
    }

    /// Clear listening history (board 38, note 6): every play and lyric tap so
    /// far is deleted, on this device, the companion server and every device of
    /// the profile; none can bring them back. The yearly recap starts again today.
    pub fn clear_listening_history(&self) -> Result<u32, EncoreError> {
        let p = self.inner.profile()?;
        let now = now_ms();
        let n = {
            let store = lock(&p.store)?;
            store.raise_state(encore_store::CLEARED_KEY, now)?;
            let n = store.clear_history_before(now)?;
            store.set_recs_state(MIX_SET_KEY, None)?;
            // A ranker learned from those plays goes with them, and the mood mixes it ordered.
            store.set_recs_state(RANKER_KEY, None)?;
            store.set_recs_state(MOOD_MIXES_KEY, None)?;
            store.forget_mix_copies()?;
            n
        };
        self.inner.record_event(
            &p,
            "clearHistory",
            serde_json::json!({ "beforeUtcMs": now }),
        )?;
        *lock(&p.recs)? = None;
        // The widgets lose the history at once, not a second later (Phase 9).
        self.inner.widgets_now();
        self.send_soon();
        Ok(n)
    }

    /// Home (the surfaces table of section 21): Made for you, Rediscover, Recently
    /// played, Deep Cuts, Recently added and Most played. Builds today's mixes when
    /// due (up to `smartPicks.budgets.mixBuildSeconds`). Async.
    pub async fn home(&self) -> Result<Home, EncoreError> {
        let inner = self.inner.clone();
        self.spawn(async move {
            let from_server = server_set(&inner, false).await;
            let home = tokio::task::block_in_place(|| home_of(&inner, false, from_server));
            // Today's set may be new: Next up follows it (Phase 9).
            inner.widgets_soon();
            home
        })
        .await
    }

    /// A new set now (Regenerate). Async.
    pub async fn regenerate_mixes(&self) -> Result<Home, EncoreError> {
        let inner = self.inner.clone();
        self.spawn(async move {
            // A new set starts over: no kept names or refreshed songs.
            if let Ok(p) = inner.profile() {
                let store = lock(&p.store)?;
                super::mix_edits::forget_edits(&store)?;
                store.forget_shown_mixes()?;
            }
            let from_server = server_set(&inner, true).await;
            let home = tokio::task::block_in_place(|| home_of(&inner, true, from_server));
            // A new set: Next up follows it (Phase 9).
            inner.widgets_soon();
            home
        })
        .await
    }

    /// Browse by mood (board 07; Phase 10): the moods this library has, from what its songs sound
    /// like, each with at least 25 songs, in a fixed order. Empty until enough songs are analysed
    /// (sound analysis is off until the person turns it on). Open one with `mix(mix_id)`.
    pub fn moods(&self) -> Result<Vec<MoodTile>, EncoreError> {
        let p = self.inner.profile()?;
        let (_, catalog, _) = self.inner.recs_model(&p)?;
        Ok(recs::moods::moods(&catalog)
            .into_iter()
            .map(|m| MoodTile {
                mix_id: format!("mood-{}", m.id),
                title: m.title.to_owned(),
                song_count: u32::try_from(m.songs.len()).unwrap_or(u32::MAX),
            })
            .collect())
    }

    /// Time capsules (plan section 7: "Your 2023", "Summer favorites"): the last of each
    /// season that is over, then each past year, with enough listening behind it.
    /// `southern` turns the seasons round. Empty with learning off, in Guest, or while the
    /// history is short. Open one with `mix(mix_id)`; it can be pinned, saved, renamed and
    /// downloaded like any mix.
    pub fn time_capsules(&self, southern: bool) -> Result<Vec<MixSummary>, EncoreError> {
        let p = self.inner.profile()?;
        if !self.inner.learns(&p)? {
            return Ok(Vec::new());
        }
        let (model, catalog, ids) = self.inner.recs_model(&p)?;
        let day = self.inner.local_day(&p, now_ms());
        let store = lock(&p.store)?;
        let (_, history, _) = inputs(&store, true)?;
        let mut made = recs::time_capsules(&model, &history, &catalog, southern);
        let mut kept: Vec<recs::Mix> = Inner::stored(&store, MOOD_MIXES_KEY).unwrap_or_default();
        kept.retain(|m| !m.id.starts_with("capsule-"));
        super::mix_edits::apply_edits(&store, day, &mut made);
        kept.extend(made.iter().cloned());
        Inner::store_json(&store, MOOD_MIXES_KEY, &kept)?;
        let pinned = self.inner.pinned(&store);
        Ok(made
            .iter()
            .map(|m| match pinned.iter().find(|p| p.id == m.id) {
                // A pinned capsule shows as it was pinned.
                Some(p) => self.inner.summary(&ids, &store, p, true, 0),
                None => self.inner.summary(&ids, &store, m, false, 0),
            })
            .collect())
    }

    /// Train this profile's learned ranker if it is due (docs/adr/core-0020): with a companion
    /// server, the server trains it from every device's plays and this device keeps a copy;
    /// without one, it trains here. Call it from the platform's background job (while charging).
    /// Nothing happens for Guest or with learning off, or below a few hundred plays. Returns
    /// whether a new one was saved. Async.
    pub async fn train_ranker_if_due(&self) -> Result<bool, EncoreError> {
        let inner = self.inner.clone();
        self.spawn(async move { train_ranker(&inner).await }).await
    }

    /// A mix's page (board 15), each song with one reason.
    pub fn mix(&self, mix_id: String) -> Result<MixPage, EncoreError> {
        let p = self.inner.profile()?;
        let day = self.inner.local_day(&p, now_ms());
        let (model, catalog, _) = self.inner.recs_model(&p)?;
        if let Some(mood) = mix_id.strip_prefix("mood-") {
            // A mood's mix is made fresh each time it opens (Phase 10), then kept so a pin, a
            // download or a widget finds it.
            let made =
                recs::build_mood_mix(&model, &catalog, &params(), mood).ok_or_else(|| {
                    EncoreError::NotFound {
                        reason: "This mood has too few songs for now".into(),
                    }
                })?;
            let store = lock(&p.store)?;
            let mut kept: Vec<recs::Mix> =
                Inner::stored(&store, MOOD_MIXES_KEY).unwrap_or_default();
            kept.retain(|m| m.id != made.id);
            kept.push(made);
            // Its name, and today's refreshed songs, if the listener asked for them.
            super::mix_edits::apply_edits(&store, day, &mut kept);
            Inner::store_json(&store, MOOD_MIXES_KEY, &kept)?;
        }
        self.mix_page(&mix_id)
    }

    /// Pin (kept past tomorrow; up to 10) or unpin a mix.
    pub fn pin_mix(&self, mix_id: String, pinned: bool) -> Result<(), EncoreError> {
        let p = self.inner.profile()?;
        let store = lock(&p.store)?;
        let mut list = self.inner.pinned(&store);
        let was = list.iter().any(|m| m.id == mix_id);
        list.retain(|m| m.id != mix_id);
        if pinned {
            if list.len() >= 10 {
                return Err(EncoreError::NotAllowed {
                    reason: "Up to 10 mixes can be pinned: unpin one first".into(),
                });
            }
            let (m, _, _) =
                self.inner
                    .find_mix(&store, &mix_id)
                    .ok_or_else(|| EncoreError::NotFound {
                        reason: "That mix is no longer here".into(),
                    })?;
            list.insert(0, m);
        }
        Inner::store_json(&store, PINNED_KEY, &list)?;
        drop(store);
        if pinned || was {
            self.inner.share_pin(&p, &mix_id)?;
            self.send_soon();
        }
        // The Mixes widget and the tile show pins (Phase 9).
        self.inner.widgets_soon();
        Ok(())
    }

    /// Hide a mix from today's set (Undo: `unhide_mix`).
    pub fn hide_mix(&self, mix_id: String) -> Result<(), EncoreError> {
        let p = self.inner.profile()?;
        // Only a day's mixes hide; any other ID changes nothing.
        if mix_id.starts_with("mix-") {
            let guest = self.inner.in_guest(&p)?;
            let hlc = lock(&p.edits_clock)?.tick(now_ms()).to_string();
            let store = lock(&p.store)?;
            // The mix goes with the word, so any device can list it and show it again.
            let mix = Inner::stored::<recs::MixSet>(&store, MIX_SET_KEY)
                .and_then(|set| set.mixes.into_iter().find(|m| m.id == mix_id));
            let payload = serde_json::json!({ "mixId": mix_id, "hidden": true, "mix": mix });
            self.inner
                .keep_mix_word(&store, guest, "mixHide", &hlc, payload)?;
        }
        self.send_soon();
        // Next up may have been this one (Phase 9).
        self.inner.widgets_soon();
        Ok(())
    }

    /// The mixes hidden from today's set, the latest hidden first. Earlier days'
    /// mixes don't come back, so they aren't listed.
    pub fn hidden_mixes(&self) -> Result<Vec<HiddenMix>, EncoreError> {
        let p = self.inner.profile()?;
        let store = lock(&p.store)?;
        Ok(store
            .hidden_mixes_of_the_day()?
            .into_iter()
            .filter_map(|m| serde_json::from_value::<recs::Mix>(m).ok())
            .map(|m| HiddenMix {
                song_count: m.songs.len() as u32,
                mix_id: m.id,
                title: m.title,
                subtitle: m.subtitle,
            })
            .collect())
    }

    /// Show a hidden mix again: it goes back into today's set, here and on the
    /// profile's other devices. An ID that isn't hidden changes nothing.
    pub fn unhide_mix(&self, mix_id: String) -> Result<(), EncoreError> {
        let p = self.inner.profile()?;
        let guest = self.inner.in_guest(&p)?;
        let hlc = lock(&p.edits_clock)?.tick(now_ms()).to_string();
        {
            let store = lock(&p.store)?;
            let hidden: Vec<String> = Inner::stored(&store, HIDDEN_KEY).unwrap_or_default();
            if !hidden.contains(&mix_id) {
                return Ok(());
            }
            let payload = serde_json::json!({ "mixId": mix_id, "hidden": false });
            self.inner
                .keep_mix_word(&store, guest, "mixHide", &hlc, payload)?;
        }
        self.send_soon();
        self.inner.widgets_soon();
        Ok(())
    }

    /// Not in this mix (board 15, item 5): the song leaves the mix and the mix's
    /// mood learns it doesn't fit (Fewer like this at this time of day).
    pub fn not_in_this_mix(&self, mix_id: String, song_id: i64) -> Result<(), EncoreError> {
        let p = self.inner.profile()?;
        let was_pinned = {
            let store = lock(&p.store)?;
            let key = Inner::key_of(&store, song_id).unwrap_or_default();
            let mut pinned = self.inner.pinned(&store);
            for m in pinned.iter_mut().filter(|m| m.id == mix_id) {
                m.songs.retain(|s| s.song_key != key);
            }
            Inner::store_json(&store, PINNED_KEY, &pinned)?;
            if let Some(mut set) = Inner::stored::<recs::MixSet>(&store, MIX_SET_KEY) {
                for m in set.mixes.iter_mut().filter(|m| m.id == mix_id) {
                    m.songs.retain(|s| s.song_key != key);
                }
                Inner::store_json(&store, MIX_SET_KEY, &set)?;
            }
            pinned.iter().any(|m| m.id == mix_id)
        };
        if was_pinned {
            self.inner.share_pin(&p, &mix_id)?;
        }
        // A mix's cover may have been that song's (Phase 9).
        self.inner.widgets_soon();
        self.feedback(song_id, false)
    }

    /// Save as playlist (board 15): a normal playlist with the mix's songs and
    /// title, written to the media server like any other.
    pub fn save_mix_as_playlist(&self, mix_id: String) -> Result<EditResult, EncoreError> {
        let page = self.mix(mix_id)?;
        let ids: Vec<i64> = page.songs.iter().map(|s| s.song.id).collect();
        let made = self.add_to(
            DropTarget {
                kind: DropTargetKind::NewPlaylist,
                id: None,
            },
            ids,
            None,
            true,
        )?;
        if let Some(pl) = made.playlist_id {
            self.rename_playlist(pl, page.summary.title)?;
        }
        Ok(made)
    }

    /// How suggestions are doing (board 38, note 7): local, the last 4 weeks.
    pub fn suggestion_stats(&self) -> Result<SuggestionStats, EncoreError> {
        let p = self.inner.profile()?;
        let (_, catalog, _) = self.inner.recs_model(&p)?;
        let plays: Vec<(recs::Play, String)> = lock(&p.store)?
            .recs_plays()?
            .into_iter()
            .map(|r| {
                (
                    recs::Play {
                        outcome: r.signal.as_deref().and_then(recs::Outcome::from_signal),
                        app_chosen: r.chosen_by == "app",
                        strong_intent: false,
                        song_key: r.song_key,
                        started_utc_ms: r.started_utc_ms,
                        utc_offset_minutes: r.utc_offset_minutes,
                        listened_ms: r.listened_ms,
                    },
                    r.started_from,
                )
            })
            .collect();
        let s = recs::stats(&plays, &catalog, now_ms());
        Ok(SuggestionStats {
            since_utc_ms: s.since_utc_ms,
            shelves: s
                .shelves
                .into_iter()
                .map(|x| ShelfStat {
                    shelf: x.shelf,
                    plays: x.plays,
                    early_skips_per_1000: x.early_skips_per_1000,
                    finished_per_1000: x.finished_per_1000,
                    artists_per_20_x10: x.artists_per_20_x10,
                    repeats_per_1000: x.repeats_per_1000,
                })
                .collect(),
        })
    }
}

impl EncoreCore {
    /// A mix as it is kept now, as its page shows it.
    pub(super) fn mix_page(&self, mix_id: &str) -> Result<MixPage, EncoreError> {
        let p = self.inner.profile()?;
        let (_, _, ids) = self.inner.recs_model(&p)?;
        let store = lock(&p.store)?;
        let (m, pinned, made) =
            self.inner
                .find_mix(&store, mix_id)
                .ok_or_else(|| EncoreError::NotFound {
                    reason: "That mix is no longer here".into(),
                })?;
        Ok(MixPage {
            summary: self.inner.summary(&ids, &store, &m, pinned, made),
            songs: m
                .songs
                .iter()
                .filter_map(|s| {
                    let t = store.track(*ids.get(&s.song_key)?).ok()?;
                    // A server's mix may hold a song hidden here (ADR core-0026).
                    if t.explicit && store.hides_explicit() {
                        return None;
                    }
                    Some(MixSong {
                        song: Song::from(t),
                        reason: s
                            .reasons
                            .first()
                            .map(|r| self.inner.pick_reason(&store, &ids, r)),
                        new_to_you: s.exploration,
                    })
                })
                .collect(),
        })
    }

    fn feedback(&self, song_id: i64, more: bool) -> Result<(), EncoreError> {
        let p = self.inner.profile()?;
        if !self.inner.learns(&p)? {
            return Err(EncoreError::NotAllowed {
                reason: "Suggestions aren't learning right now".into(),
            });
        }
        let key =
            Inner::key_of(&*lock(&p.store)?, song_id).ok_or_else(|| EncoreError::NotFound {
                reason: "That song isn't in your library".into(),
            })?;
        let bucket = self.inner.bucket_now(&p);
        let id = crate::edits::new_id();
        lock(&p.store)?.add_feedback(&FeedbackRow {
            id: id.clone(),
            song_key: key.clone(),
            more,
            bucket,
            at_utc_ms: now_ms(),
        })?;
        self.inner.record_event(
            &p,
            "feedback",
            serde_json::json!({ "songKey": key, "more": more, "bucket": bucket }),
        )?;
        self.send_soon();
        Ok(())
    }

    fn put_not_interested(
        &self,
        scope: &str,
        value: &str,
        label: &str,
        reason: NotInterestedReason,
        removed: bool,
    ) -> Result<(), EncoreError> {
        let p = self.inner.profile()?;
        let now = now_ms();
        let hlc = lock(&p.edits_clock)?.tick(now).to_string();
        let bucket = self.inner.bucket_now(&p);
        lock(&p.store)?.put_not_interested(&NotInterestedRow {
            scope: scope.to_owned(),
            value: value.to_owned(),
            label: label.to_owned(),
            reason: reason_name(reason).to_owned(),
            bucket,
            at_utc_ms: now,
            hlc: hlc.clone(),
            device_id: self.inner.config.device_id.clone(),
            removed,
        })?;
        // The event carries the same clock as the row, so every device ends the same.
        lock(&p.store)?.insert_event(&EventRecord {
            id: crate::edits::new_id(),
            device_id: self.inner.config.device_id.clone(),
            hlc,
            kind: "notInterested".into(),
            payload: serde_json::json!({ "scope": scope, "value": value, "label": label,
                "reason": reason_name(reason), "bucket": bucket, "removed": removed })
            .to_string(),
            created_utc_ms: now,
        })?;
        // Upcoming autoplay songs it covers go at once.
        let _ = self.inner.refill_autoplay(true);
        self.send_soon();
        Ok(())
    }
}

fn home_of(
    inner: &Inner,
    regenerate: bool,
    from_server: Option<recs::MixSet>,
) -> Result<Home, EncoreError> {
    use crate::playlog::ListeningMode as M;
    let p = inner.profile()?;
    let mode = lock(&p.playback)?.log.mode();
    let (model, catalog, ids) = inner.recs_model(&p)?;
    // Made for you off: only the pinned mixes.
    let on = lock(&p.store)?.mix_choice()?.0;
    let from_companion = on && from_server.is_some() && mode != M::LearningOff;
    let set = if mode == M::LearningOff || !on {
        None
    } else if let Some(set) = from_server {
        Some(set)
    } else {
        Some(inner.mix_set(regenerate)?)
    };
    let shelves = recs::build_shelves(&model, &catalog, &params());
    let store = lock(&p.store)?;
    // Never a song hidden as explicit (ADR core-0026): `ids` holds none of them then,
    // and the check stays for a song the play log names.
    let song = |k: &str| {
        ids.get(k)
            .and_then(|id| store.track(*id).ok())
            .filter(|t| !(t.explicit && store.hides_explicit()))
            .map(Song::from)
    };
    let pinned = inner.pinned(&store);
    let now = now_ms();
    let made = set.as_ref().map(|s| s.made_utc_ms);
    let mut mixes: Vec<MixSummary> = pinned
        .iter()
        .map(|m| inner.summary(&ids, &store, m, true, 0))
        .collect();
    if let Some(s) = &set {
        for m in &s.mixes {
            if !pinned.iter().any(|x| x.id == m.id) {
                mixes.push(inner.summary(&ids, &store, m, false, s.made_utc_ms));
            }
        }
    }
    let p_full = params().full_from_plays;
    let state = match (&set, mode) {
        // Off is the listener's own choice (`mix_settings`), not a card to explain.
        (None, M::LearningOff) => MixState::LearningOff,
        (None, M::Private | M::Guest) => MixState::Private,
        (None, _) => MixState::Fresh,
        (_, M::Private | M::Guest) => MixState::Private,
        (Some(s), _) if s.learning => MixState::NotEnoughPlays,
        (Some(s), _) if now - s.made_utc_ms > 48 * 3_600_000 => MixState::OutOfDate,
        _ => MixState::Fresh,
    };
    let mut recently_played = Vec::new();
    for e in store.recent_play_events(100)? {
        if recently_played.len() >= 12 {
            break;
        }
        if let Some(s) = song(&e.song_key)
            && !recently_played.iter().any(|x: &Song| x.id == s.id)
        {
            recently_played.push(s);
        }
    }
    let recently_added = store
        .tracks(
            encore_store::TrackSort::RecentlyAdded,
            encore_store::Page {
                offset: 0,
                limit: 12,
            },
        )?
        .into_iter()
        .map(Song::from)
        .collect();
    let most_played: Vec<Song> = store
        .most_played(12)?
        .into_iter()
        .filter_map(|id| store.track(id).ok())
        .filter(|t| !(t.explicit && store.hides_explicit()))
        .map(Song::from)
        .collect();
    Ok(Home {
        made_for_you: MixShelf {
            state,
            mixes,
            plays_so_far: model.plays_counted.min(p_full),
            plays_needed: p_full,
            made_utc_ms: made,
            from_companion,
        },
        rediscover: shelves
            .rediscover
            .iter()
            .filter_map(|x| song(&x.song_key))
            .collect(),
        recently_played,
        deep_cuts: shelves
            .deep_cuts
            .iter()
            .filter_map(|x| song(&x.song_key))
            .take(12)
            .collect(),
        recently_added,
        most_played,
    })
}

/// The profile's song list for the companion server, and its hash (SHA-256 of
/// the JSON, so an unchanged list isn't sent again).
fn catalog_payload(store: &Store) -> Result<(serde_json::Value, String), EncoreError> {
    use sha2::{Digest, Sha256};
    // Every song with its explicit mark: the server leaves marked ones out of the mixes
    // of a profile that hides them (`hideExplicit` in `/recs/home`) and out of a kid's
    // recap (ADR core-0026).
    let (catalog, _, _) = inputs_with(store, true, false)?;
    let mut songs = serde_json::to_value(catalog.songs()).map_err(EncoreError::internal)?;
    // Each song's items on the Jellyfin servers, so a TV signed in to one can play a mix
    // (ADR android-0014).
    let mut items: HashMap<String, std::collections::BTreeMap<String, String>> = HashMap::new();
    for (key, server, item) in store.jellyfin_items()? {
        items.entry(key).or_default().entry(server).or_insert(item);
    }
    for song in songs.as_array_mut().into_iter().flatten() {
        let found = song["key"].as_str().and_then(|k| items.get(k));
        if let Some(found) = found {
            song["items"] = serde_json::json!(found);
        }
    }
    let hash: String = Sha256::digest(songs.to_string().as_bytes())
        .iter()
        .map(|b| format!("{b:02x}"))
        .collect();
    Ok((songs, hash))
}

/// Send the song list to the companion server if it doesn't have this one.
pub(super) async fn upload_catalog(
    inner: &Inner,
    p: &Profile,
    s: &super::sync_loop::Session,
) -> Result<bool, crate::companion::CompanionError> {
    let local = |e: EncoreError| crate::companion::CompanionError::Refused(e.to_string());
    // The song list carries the media server's play counts: it stays here while
    // listening doesn't sync.
    if !inner.syncs_listening(p).map_err(local)? {
        return Ok(false);
    }
    let (songs, hash) = {
        let store = lock(&p.store).map_err(local)?;
        catalog_payload(&store).map_err(local)?
    };
    let held =
        super::sync_loop::signed(inner, s, |a| async move { s.client.catalog_hash(&a).await })
            .await?;
    if held.as_deref() == Some(hash.as_str()) {
        return Ok(false);
    }
    let (songs, hash) = (&songs, &hash);
    super::sync_loop::signed(inner, s, |a| async move {
        s.client.put_catalog(&a, hash, songs).await
    })
    .await?;
    Ok(true)
}

/// Today's set from the companion server, when the profile has one and it
/// answers; None otherwise (the device builds it itself).
async fn server_set(inner: &Arc<Inner>, regenerate: bool) -> Option<recs::MixSet> {
    use crate::playlog::ListeningMode as M;
    let p = inner.profile().ok()?;
    if lock(&p.playback).ok()?.log.mode() == M::LearningOff {
        return None;
    }
    if !lock(&p.store).ok()?.mix_choice().ok()?.0 {
        return None;
    }
    // Without "Sync listening to my server" the companion hasn't this listening: the
    // device builds the mixes.
    if !inner.syncs_listening(&p).ok()? {
        return None;
    }
    let s = lock(&p.companion).ok()?.clone()?;
    // The household's counts for this device's own ranking, once a day (best effort).
    let _ = inner.refresh_household(&p, &s, None).await;
    let (offset, playing) = {
        let pb = lock(&p.playback).ok()?;
        (
            pb.utc_offset_minutes,
            pb.queue.current().and_then(|c| c.context_id.clone()),
        )
    };
    let (hidden, titles, hide_explicit) = {
        let store = lock(&p.store).ok()?;
        let hidden: Vec<String> = Inner::stored(&store, HIDDEN_KEY).unwrap_or_default();
        let titles: Vec<(i64, String)> = Inner::stored(&store, TITLES_KEY).unwrap_or_default();
        (
            hidden,
            titles.into_iter().map(|(_, t)| t).collect::<Vec<String>>(),
            store.hides_explicit(),
        )
    };
    let body = serde_json::json!({ "utcOffsetMinutes": offset, "hidden": hidden,
        "recentTitles": titles, "regenerate": regenerate, "playingMixId": playing,
        "hideExplicit": hide_explicit });
    let ask = || {
        let (s, body) = (&s, &body);
        super::sync_loop::signed(inner, s, move |a| async move {
            s.client.recs_home(&a, body).await
        })
    };
    let reply = match ask().await {
        // No song list there yet: send it, then ask again.
        Err(crate::companion::CompanionError::Refused(_)) => {
            upload_catalog(inner, &p, &s).await.ok()?;
            ask().await.ok()?
        }
        other => other.ok()?,
    };
    let mut set: recs::MixSet = serde_json::from_value(reply).ok()?;
    if let Ok(store) = lock(&p.store) {
        // The server's set of today may be older than a hide.
        let hidden: Vec<String> = Inner::stored(&store, HIDDEN_KEY).unwrap_or_default();
        set.mixes.retain(|m| !hidden.contains(&m.id));
        // It may also be older than a Show again: that mix goes back in.
        if let Ok(mut v) = serde_json::to_value(&set)
            && store.put_back_shown_mixes(&mut v, None).unwrap_or(false)
            && let Ok(back) = serde_json::from_value(v)
        {
            set = back;
        }
        super::mix_edits::apply_edits(&store, set.made_utc_ms, &mut set.mixes);
        let _ = Inner::store_json(&store, MIX_SET_KEY, &set);
    }
    Some(set)
}

/// [`EncoreCore::train_ranker_if_due`].
async fn train_ranker(inner: &Arc<Inner>) -> Result<bool, EncoreError> {
    let p = inner.profile()?;
    if !inner.learns(&p)? {
        return Ok(false);
    }
    let last: Option<recs::learn::Trained> = Inner::stored(&*lock(&p.store)?, RANKER_KEY);
    let fresh = match server_ranker(inner, &p).await {
        // The server answered: its copy is the one (it saw every device's plays).
        Some(from_server) => from_server.filter(|t| last.as_ref() != Some(t)),
        None => {
            let offset = inner.utc_offset(&p);
            tokio::task::block_in_place(|| -> Result<_, EncoreError> {
                // The lock is let go before training: it can take a while on a phone.
                let (catalog, history, _) = inputs(&*lock(&p.store)?, true)?;
                let now = now_ms();
                Ok(recs::learn::due(last.as_ref(), &history, now)
                    .then(|| recs::learn::retrain(&history, &catalog, &params(), now, offset)))
            })?
        }
    };
    let Some(t) = fresh else {
        return Ok(false);
    };
    Inner::store_json(&*lock(&p.store)?, RANKER_KEY, &t)?;
    // The next pick is scored by it.
    *lock(&p.recs)? = None;
    Ok(true)
}

/// The learned ranker from the companion server: Some(None) when it has none yet, None when the
/// profile has no server or it did not answer (the device trains itself).
async fn server_ranker(inner: &Arc<Inner>, p: &Profile) -> Option<Option<recs::learn::Trained>> {
    if !inner.syncs_listening(p).ok()? {
        return None;
    }
    let s = lock(&p.companion).ok()?.clone()?;
    let offset = inner.utc_offset(p);
    let ask = || {
        let s = &s;
        super::sync_loop::signed(inner, s, move |a| async move {
            s.client.recs_model(&a, offset).await
        })
    };
    let reply = match ask().await {
        // No song list there yet: send it, then ask again.
        Err(crate::companion::CompanionError::Refused(_)) => {
            upload_catalog(inner, p, &s).await.ok()?;
            ask().await.ok()?
        }
        other => other.ok()?,
    };
    Some(serde_json::from_value(reply).ok().flatten())
}
