//! The year recap (Phase 11, plan sections 10 and 25, boards 39 to 41, ADRs core-0025 and
//! core-0028). The engine is `encore-recap`, a pure function; `recap_input` makes its input
//! the same way here and on the companion server. With a companion server that answers,
//! the recap is the server's (it has every device's plays, builds on 1 December, 1 January
//! and as late plays arrive until 8 January, and keeps every year); otherwise this device
//! builds it. A year built on or after 8 January is locked and kept.
//!
//! Also here: the card a profile stopped at (synced, so another device resumes there), and
//! what a song card needs to play its snippet.

use encore_store::Store;

use super::{EncoreCore, Inner, Profile, lock, now_ms, sync_loop};
use crate::api::types::*;
use crate::playlog::ListeningMode;
use crate::recap_input::{self, RecapContext, RecapPlay};

/// Where a year's locked recap is kept (`recs_state`), so it never changes again and
/// stays in the archive. Clear listening history keeps it (plan section 25).
fn kept_key(year: i32) -> String {
    format!("recap.year.{year}")
}

/// Who made the kept copy: "server" or "device". A device's own locked copy gives way to
/// the server's, which counted every device's late plays.
fn kept_from_key(year: i32) -> String {
    format!("recap.year.{year}.from")
}

/// The card a profile stopped at, per year (synced).
pub(super) fn progress_key(year: i32) -> String {
    format!("recap.progress.{year}")
}

/// The pack and colors of a year's recap as it was last opened, for the widget.
fn look_key(year: i32) -> String {
    format!("recap.widgetLook.{year}")
}

/// Plays before a recap says anything (the engine's own floor).
const READY_PLAYS: i64 = 10;

fn keep_look(store: &Store, year: i32, document: &str) -> Result<(), EncoreError> {
    let Ok(doc) = serde_json::from_str::<serde_json::Value>(document) else {
        return Ok(());
    };
    let Some(pack) = doc["pack"]["id"].as_str() else {
        return Ok(());
    };
    let look = serde_json::json!({ "pack": pack, "colors": doc["palette"]["colours"] });
    Ok(store.set_recs_state(&look_key(year), Some(&look.to_string()))?)
}

/// The Recap widget's data: this year so far at the device's offset.
pub(super) fn widget_recap(
    store: &Store,
    now: i64,
    utc_offset_minutes: i32,
) -> Result<WidgetRecap, EncoreError> {
    let local = now + i64::from(utc_offset_minutes) * 60_000;
    let year: i32 = recap_input::day_of(local, 0)[..4].parse().unwrap_or(2026);
    let h = store.recap_headline(
        recap_input::utc_ms_of_day(year, 1, 1),
        recap_input::utc_ms_of_day(year + 1, 1, 1),
    )?;
    let look = store
        .recs_state(&look_key(year))?
        .and_then(|j| serde_json::from_str::<serde_json::Value>(&j).ok())
        .unwrap_or_default();
    Ok(WidgetRecap {
        year,
        ready: h.plays >= READY_PLAYS,
        top_artist: h.top_artist,
        minutes: h.listened_ms / 60_000,
        plays: h.plays,
        pack: look["pack"].as_str().map(str::to_owned),
        colors: look["colors"]
            .as_array()
            .into_iter()
            .flatten()
            .filter_map(|c| c.as_str().map(str::to_owned))
            .collect(),
    })
}

fn deleted() -> EncoreError {
    EncoreError::NotFound {
        reason: "That year's recap was deleted".into(),
    }
}

/// What the engine needs from this device: the input and the context the server gets.
#[allow(clippy::too_many_arguments)]
fn input_of(
    store: &Store,
    profile_id: &str,
    year: i32,
    packs: &[String],
    southern: bool,
    utc_offset_minutes: i32,
    guest: bool,
    now: i64,
) -> Result<(encore_recap::RecapInput, RecapContext), EncoreError> {
    let (from, to) = recap_input::year_span(year);
    let rows = store.recap_plays(from, to)?;
    let mut album_palettes = std::collections::BTreeMap::new();
    let mut plays = Vec::with_capacity(rows.len());
    for r in rows {
        if let (Some(album), Some(id)) = (r.album.as_deref(), r.album_id) {
            let k = recap_input::album_key(&r.artist, album);
            if !album_palettes.contains_key(&k)
                && let Some(colours) = palette_colours(store, id)?
            {
                album_palettes.insert(k, colours);
            }
        }
        plays.push(RecapPlay {
            song_key: r.song_key,
            title: r.title,
            artist: r.artist,
            album: r.album,
            started_utc_ms: r.started_utc_ms,
            utc_offset_minutes: r.utc_offset_minutes,
            listened_ms: r.listened_ms,
            duration_ms: r.duration_ms,
            end_reason: r.end_reason,
            started_from: r.started_from,
            lyric_jumps: r.lyric_jumps,
        });
    }
    let before: Vec<(String, u64, i64)> = store
        .recap_artists_before(from)?
        .into_iter()
        .map(|a| (a.artist, a.plays, a.last_played_utc_ms))
        .collect();
    let mut past = Vec::new();
    for y in (year - 6)..year {
        if let Some(json) = store.recs_state(&kept_key(y))? {
            past.push((y, json));
        }
    }
    let ctx = RecapContext {
        profile_id: profile_id.to_owned(),
        packs: packs.to_vec(),
        southern,
        utc_offset_minutes,
        // A profile that hides explicit songs gets the kid's recap (plan section 25).
        kid: store.hides_explicit(),
        album_palettes,
        joined_utc_ms: store.sources()?.iter().map(|s| s.created_utc_ms).min(),
    };
    let library = super::recs::library_songs(store)?;
    let input = recap_input::recap_input(
        year,
        &plays,
        &before,
        &library,
        &past,
        &ctx,
        store.state_number(encore_store::CLEARED_KEY)?,
        // Guest records nothing, and Recap off shows nothing (board 41, states).
        guest || !store.recap_enabled()?,
        now,
    );
    Ok((input, ctx))
}

/// An album's cover colours as the palette sampled them, largest first ("#rrggbb").
fn palette_colours(store: &Store, album_id: i64) -> Result<Option<Vec<String>>, EncoreError> {
    let Some(cached) = store.cached_palette("album", album_id)? else {
        return Ok(None);
    };
    let Some(json) = cached.palette_json else {
        return Ok(None);
    };
    let Ok(p) = serde_json::from_str::<crate::palette::Palette>(&json) else {
        return Ok(None);
    };
    let colours: Vec<String> = p
        .sampled
        .iter()
        .map(|s| format!("#{}", s.colour.trim_start_matches('#').to_ascii_lowercase()))
        .collect();
    Ok((!colours.is_empty()).then_some(colours))
}

/// Whether a recap document is locked (built on or after its 8 January).
fn is_locked(json: &str) -> bool {
    serde_json::from_str::<serde_json::Value>(json)
        .ok()
        .and_then(|v| v["locked"].as_bool())
        .unwrap_or(false)
}

impl Inner {
    /// The companion's recap of `year`, after telling it how this device builds it. None
    /// when there is no companion or it doesn't answer.
    async fn server_recap(&self, p: &Profile, year: i32, ctx: &RecapContext) -> Option<String> {
        // Without "Sync listening to my server", this device builds its own.
        if !self.syncs_listening(p).ok()? {
            return None;
        }
        let s = lock(&p.companion).ok()?.clone()?;
        sync_loop::signed(self, &s, |a| {
            let s = &s;
            async move { s.client.put_recap_context(&a, ctx).await }
        })
        .await
        .ok()?;
        sync_loop::signed(self, &s, |a| {
            let s = &s;
            async move { s.client.recap(&a, year).await }
        })
        .await
        .ok()
    }

    /// The card position as kept: (card, finished, hlc, device, when).
    #[allow(clippy::type_complexity)]
    pub(super) fn kept_progress(
        store: &Store,
        year: i32,
    ) -> Result<Option<(u32, bool, String, String, i64)>, EncoreError> {
        Ok(store
            .recs_state(&progress_key(year))?
            .and_then(|j| serde_json::from_str::<serde_json::Value>(&j).ok())
            .map(|v| {
                (
                    v["card"].as_u64().unwrap_or(0) as u32,
                    v["finished"].as_bool().unwrap_or(false),
                    v["hlc"].as_str().unwrap_or("").to_owned(),
                    v["deviceId"].as_str().unwrap_or("").to_owned(),
                    v["updatedUtcMs"].as_i64().unwrap_or(0),
                )
            }))
    }
}

#[cfg_attr(feature = "uniffi", uniffi::export)]
impl EncoreCore {
    /// The open profile's recap of `year` (Phase 11): the recap data document as JSON
    /// (schema 1, `docs/core/recap-engine.md`). `packs` are the design packs this app
    /// draws ("editorial", "tide", "bloom", "glass"); `southern` turns the seasons
    /// round; `utc_offset_minutes` (the device's now) dates a Clear listening history.
    /// With a companion server that answers, it is the server's document (every device's
    /// plays, late ones included until 8 January); otherwise built here. A year built on
    /// or after 8 January is locked: kept and given back unchanged from then on (a
    /// device's own locked copy gives way to the server's once it answers). Async.
    pub async fn recap(
        &self,
        year: i32,
        packs: Vec<String>,
        southern: bool,
        utc_offset_minutes: i32,
    ) -> Result<String, EncoreError> {
        let inner = self.inner.clone();
        self.spawn(async move {
            let p = inner.profile()?;
            let guest = lock(&p.playback)?.log.mode() == ListeningMode::Guest;
            let has_companion = lock(&p.companion)?.is_some() && inner.syncs_listening(&p)?;
            let (kept, from_server, enabled) = {
                let store = lock(&p.store)?;
                if year <= store.recaps_deleted_through()? {
                    return Err(deleted());
                }
                let enabled = store.recap_enabled()?;
                (
                    store.recs_state(&kept_key(year))?.filter(|_| enabled),
                    store.recs_state(&kept_from_key(year))?.as_deref() == Some("server"),
                    enabled,
                )
            };
            // Nothing is asked, kept or drawn: with Recap off the engine says `none`.
            let quiet = guest || !enabled;
            if let Some(k) = &kept
                && (from_server || !has_companion)
            {
                return Ok(k.clone());
            }
            let (input, ctx) = {
                let store = lock(&p.store)?;
                input_of(
                    &store,
                    &p.id,
                    year,
                    &packs,
                    southern,
                    utc_offset_minutes,
                    guest,
                    now_ms(),
                )?
            };
            if !quiet && let Some(doc) = inner.server_recap(&p, year, &ctx).await {
                {
                    let store = lock(&p.store)?;
                    if is_locked(&doc) {
                        store.set_recs_state(&kept_key(year), Some(&doc))?;
                        store.set_recs_state(&kept_from_key(year), Some("server"))?;
                    }
                    keep_look(&store, year, &doc)?;
                }
                inner.widgets_soon();
                return Ok(doc);
            }
            if let Some(k) = kept {
                return Ok(k);
            }
            let data = encore_recap::build_recap(&input).map_err(EncoreError::internal)?;
            let json = data.to_json();
            // A device keeps its own lock only without a companion server, whose final
            // recap counts every device's late plays.
            if data.locked && !quiet && !has_companion {
                let store = lock(&p.store)?;
                store.set_recs_state(&kept_key(year), Some(&json))?;
                store.set_recs_state(&kept_from_key(year), Some("device"))?;
            }
            if !quiet {
                keep_look(&*lock(&p.store)?, year, &json)?;
                inner.widgets_soon();
            }
            Ok(json)
        })
        .await
    }

    /// The monthly recap (plan section 10) of `month` (1 to 12) in `year`: the same
    /// engine and document, kind `short` (minutes, top song, top artist, top album) with
    /// `month` set, or `none` under 10 plays. Built here from this device's copy of the
    /// log, never kept. Async.
    pub async fn recap_month(
        &self,
        year: i32,
        month: u32,
        packs: Vec<String>,
        southern: bool,
        utc_offset_minutes: i32,
    ) -> Result<String, EncoreError> {
        if !(1..=12).contains(&month) {
            return Err(EncoreError::NotAllowed {
                reason: "A month is 1 to 12".into(),
            });
        }
        let inner = self.inner.clone();
        self.spawn(async move {
            let p = inner.profile()?;
            let guest = lock(&p.playback)?.log.mode() == ListeningMode::Guest;
            if year <= lock(&p.store)?.recaps_deleted_through()? {
                return Err(deleted());
            }
            let (mut input, _) = input_of(
                &*lock(&p.store)?,
                &p.id,
                year,
                &packs,
                southern,
                utc_offset_minutes,
                guest,
                now_ms(),
            )?;
            input.month = Some(month);
            let data = encore_recap::build_recap(&input).map_err(EncoreError::internal)?;
            Ok(data.to_json())
        })
        .await
    }

    /// The years with a kept (locked) recap on this device, newest first.
    pub fn recap_years(&self) -> Result<Vec<i32>, EncoreError> {
        let p = self.inner.profile()?;
        let store = lock(&p.store)?;
        let this_year: i32 = recap_input::day_of(now_ms(), 0)[..4]
            .parse()
            .unwrap_or(2026);
        let mut years = Vec::new();
        if !store.recap_enabled()? {
            return Ok(years);
        }
        for y in (2020..=this_year).rev() {
            if store.recs_state(&kept_key(y))?.is_some() {
                years.push(y);
            }
        }
        Ok(years)
    }

    /// Where the profile stopped in `year`'s story (board 41: "Open it on the Mac and it
    /// resumes where the phone stopped"; resume only within `recap.taps.resumeWithinDays`
    /// of `updated_utc_ms`). Synced across the profile's devices. None: not opened yet.
    pub fn recap_progress(&self, year: i32) -> Result<Option<RecapProgress>, EncoreError> {
        let p = self.inner.profile()?;
        let store = lock(&p.store)?;
        Ok(
            Inner::kept_progress(&store, year)?.map(|(card, finished, _, _, at)| RecapProgress {
                year,
                card,
                finished,
                updated_utc_ms: at,
            }),
        )
    }

    /// The card now on screen, and whether the story was finished (it stays finished, so
    /// the "new" dot clears on every device). The latest change wins on every device.
    /// Nothing is kept in Guest.
    pub fn set_recap_progress(
        &self,
        year: i32,
        card: u32,
        finished: bool,
    ) -> Result<RecapProgress, EncoreError> {
        let p = self.inner.profile()?;
        if lock(&p.playback)?.log.mode() == ListeningMode::Guest {
            return Err(EncoreError::NotAllowed {
                reason: "Nothing is saved in Guest mode".into(),
            });
        }
        let now = now_ms();
        let hlc = lock(&p.edits_clock)?.tick(now).to_string();
        let payload = serde_json::json!({ "year": year, "card": card, "finished": finished });
        {
            let store = lock(&p.store)?;
            store.apply_recap_progress(
                year,
                card,
                finished,
                &hlc,
                &self.inner.config.device_id,
                now,
            )?;
            store.insert_event(&encore_store::EventRecord {
                id: crate::edits::new_id(),
                device_id: self.inner.config.device_id.clone(),
                hlc,
                kind: "recapProgress".into(),
                payload: payload.to_string(),
                created_utc_ms: now,
            })?;
        }
        self.recap_progress(year)?
            .ok_or_else(|| EncoreError::internal("recap progress"))
    }

    /// What song cards need to play their snippet (plan section 25, "Sound": 12 s from
    /// the line jumped to most, else 30% in): for each song key in the document (`key` of
    /// its song entries), the library's song to stream (None when it left the library or
    /// is hidden as explicit), where to start when the document gives no
    /// `snippetStartMs`, and whether it plays offline now.
    pub fn recap_songs(&self, song_keys: Vec<String>) -> Result<Vec<RecapSong>, EncoreError> {
        let p = self.inner.profile()?;
        let playable = self.inner.playable_now(&p)?;
        let store = lock(&p.store)?;
        let t = crate::tokens::tokens();
        song_keys
            .into_iter()
            .map(|key| {
                let id = store
                    .track_ids_with_keys(std::slice::from_ref(&key))?
                    .into_iter()
                    .min();
                let song = id
                    .filter(|id| !super::explicit::is_hidden(&store, *id))
                    .and_then(|id| store.track(id).ok());
                Ok(RecapSong {
                    fallback_start_ms: song.as_ref().map_or(0, |s| {
                        (s.duration_ms * u64::from(t.recap_snippet_start_percent) / 100) as i64
                    }),
                    snippet_ms: t.recap_snippet_ms,
                    crossfade_ms: t.recap_crossfade_ms,
                    playable_now: song
                        .as_ref()
                        .is_some_and(|s| playable.as_ref().is_none_or(|set| set.contains(&s.id))),
                    song: song.map(Song::from),
                    song_key: key,
                })
            })
            .collect()
    }
}
