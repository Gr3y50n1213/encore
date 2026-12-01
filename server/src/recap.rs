//! The year recap on the companion server (plan sections 5 and 25; ADR core-0028): the same
//! engine and the same input as the devices (`encore_core::recap_input`), from the synced
//! log, the song list a device sends (`PUT /catalog`) and the recap context it sends with
//! each ask (`PUT /recap/context`: the profile's ID that seeds the look, the packs, the
//! hemisphere, album colours).
//!
//! - `GET /recap/{year}`: the year's document, built now unless it is locked; kept.
//! - The job (`run_due`, hourly): from 1 December the year "so far", once a day; from
//!   1 January the final run of the year before, again whenever new plays arrive (devices
//!   that were offline syncing late); from 8 January (UTC) one last build, which the engine
//!   locks, and it is never built again. Every year stays in the archive.
//! - `GET /recap`: the years kept.
//! - Players on their own read the kept years only, cut down (`tv_recap.rs`).
//!
//! The profile's own choices come first (ADR core-0034): nothing is built, listed or
//! given while its recap is off, and a deleted year is gone for good.

use std::collections::BTreeMap;
use std::sync::Arc;
use std::time::Duration;

use axum::Json;
use axum::extract::{Path, State};
use encore_core::encore_recap;
use encore_core::recap_input::{self, RecapContext, RecapPlay};
use serde::Serialize;

use crate::auth::Device;
use crate::db::{CLEARED_KEY, Event};
use crate::error::ApiError;
use crate::{AppState, now_ms};

/// The device's recap context, in profile_state.
pub(crate) const CONTEXT_KEY: &str = "recapContext";
const DAY_MS: i64 = 86_400_000;

fn plain_id(id: &str) -> bool {
    !id.is_empty()
        && id.len() <= 64
        && id
            .bytes()
            .all(|b| b.is_ascii_alphanumeric() || b == b'-' || b == b'_')
}

/// `PUT /recap/context`.
pub(crate) async fn put_context(
    State(state): State<Arc<AppState>>,
    Device(d): Device,
    Json(ctx): Json<RecapContext>,
) -> Result<axum::http::StatusCode, ApiError> {
    if !plain_id(&ctx.profile_id)
        || ctx.packs.len() > 32
        || ctx.packs.iter().any(|p| p.is_empty() || p.len() > 32)
        || ctx.album_palettes.len() > 20_000
        || ctx
            .album_palettes
            .values()
            .any(|c| c.len() > 16 || c.iter().any(|x| x.len() > 9))
        || !(-18 * 60..=18 * 60).contains(&ctx.utc_offset_minutes)
    {
        return Err(ApiError::BadRequest(
            "That recap context isn't one this server takes".into(),
        ));
    }
    let json = serde_json::to_string(&ctx).map_err(|e| ApiError::Internal(e.to_string()))?;
    state
        .db
        .set_profile_value(d.profile_id, CONTEXT_KEY, &json)?;
    Ok(axum::http::StatusCode::NO_CONTENT)
}

#[derive(Debug, Serialize)]
#[serde(rename_all = "camelCase")]
pub(crate) struct RecapReply {
    /// The recap data document, exactly as the engine wrote it.
    document: String,
    locked: bool,
    built_utc_ms: i64,
}

/// What the profile chose: whether it has a recap, and the newest deleted year, whose
/// kept documents (and older ones) are removed here.
pub(crate) fn choices_of(state: &AppState, profile: i64) -> Result<(bool, i32), ApiError> {
    let chosen = state.db.events_of(profile, "profileChoice")?;
    let deleted =
        crate::choices::recaps_deleted_through(&state.db.events_of(profile, "recapDelete")?);
    if deleted > 0 {
        state.db.delete_recaps_through(profile, deleted)?;
    }
    Ok((crate::choices::recap_enabled(&chosen), deleted))
}

/// Remove what "Delete past recaps" covers, as soon as it arrives.
pub(crate) fn prune(state: &AppState, profile: i64) -> Result<(), ApiError> {
    choices_of(state, profile).map(drop)
}

#[derive(Debug, Serialize)]
pub(crate) struct YearsReply {
    /// Newest first.
    years: Vec<i32>,
}

/// `GET /recap`: the years kept that have something to show.
pub(crate) async fn years(
    State(state): State<Arc<AppState>>,
    Device(d): Device,
) -> Result<Json<YearsReply>, ApiError> {
    let (enabled, _) = choices_of(&state, d.profile_id)?;
    let mut years: Vec<i32> = Vec::new();
    if enabled {
        years = state
            .db
            .recaps(d.profile_id)?
            .into_iter()
            .filter(|(_, document)| {
                serde_json::from_str::<serde_json::Value>(document)
                    .is_ok_and(|v| v["kind"] != "none")
            })
            .map(|(y, _)| y)
            .collect();
        years.reverse();
    }
    Ok(Json(YearsReply { years }))
}

/// `GET /recap/{year}`.
pub(crate) async fn get(
    State(state): State<Arc<AppState>>,
    Device(d): Device,
    Path(year): Path<i32>,
) -> Result<Json<RecapReply>, ApiError> {
    if !(2000..=2100).contains(&year) {
        return Err(ApiError::BadRequest("No recap for that year".into()));
    }
    let (enabled, deleted) = choices_of(&state, d.profile_id)?;
    if !enabled {
        return Err(ApiError::NotFound("The recap is off.".into()));
    }
    if year <= deleted {
        return Err(ApiError::NotFound("That year's recap was deleted.".into()));
    }
    if let Some(r) = state.db.recap(d.profile_id, year)?
        && r.locked
    {
        return Ok(Json(RecapReply {
            document: r.document,
            locked: true,
            built_utc_ms: r.built_utc_ms,
        }));
    }
    let built = build_and_keep(&state, d.profile_id, year, now_ms()).await?;
    Ok(Json(built))
}

/// The plays and lyric taps in the synced log, as the devices' stores hold them.
pub(crate) fn plays_of(events: &[Event]) -> Vec<RecapPlay> {
    let mut jumps: BTreeMap<&str, Vec<(i64, &str, u32, u64)>> = BTreeMap::new();
    for e in events.iter().filter(|e| e.kind == "lyricJump") {
        let v = &e.payload;
        if let (Some(play), Some(line), Some(start)) = (
            v["playId"].as_str(),
            v["lineIndex"].as_u64(),
            v["lineStartMs"].as_u64(),
        ) {
            jumps.entry(play).or_default().push((
                e.created_utc_ms,
                e.id.as_str(),
                line as u32,
                start,
            ));
        }
    }
    let mut out = Vec::new();
    for e in events.iter().filter(|e| e.kind == "play") {
        let v = &e.payload;
        let s = |k: &str| v[k].as_str().map(str::to_owned);
        let (Some(song_key), Some(title), Some(artist), Some(started), Some(end_reason)) = (
            s("songKey"),
            s("title"),
            s("artist"),
            v["startedUtcMs"].as_i64(),
            s("endReason"),
        ) else {
            continue;
        };
        let mut j = jumps.remove(e.id.as_str()).unwrap_or_default();
        j.sort();
        out.push(RecapPlay {
            song_key,
            title,
            artist,
            album: s("album"),
            started_utc_ms: started,
            utc_offset_minutes: v["utcOffsetMinutes"].as_i64().unwrap_or(0) as i32,
            listened_ms: v["listenedMs"].as_u64().unwrap_or(0),
            duration_ms: v["durationMs"].as_u64().unwrap_or(0),
            end_reason,
            started_from: s("startedFrom").unwrap_or_default(),
            lyric_jumps: j.into_iter().map(|(_, _, l, st)| (l, st)).collect(),
        });
    }
    out
}

/// Build a profile's recap of `year` from what the server holds, and keep it.
pub(crate) async fn build_and_keep(
    state: &Arc<AppState>,
    profile: i64,
    year: i32,
    now: i64,
) -> Result<RecapReply, ApiError> {
    let ctx: RecapContext = state
        .db
        .profile_value(profile, CONTEXT_KEY)?
        .and_then(|j| serde_json::from_str(&j).ok())
        .ok_or_else(|| {
            ApiError::NotFound("Open the recap on one of this profile's devices first.".into())
        })?;
    let Some(job) = state.start_job(profile, "recap") else {
        // A build is running: the last one kept, if any.
        return state
            .db
            .recap(profile, year)?
            .map(|r| RecapReply {
                document: r.document,
                locked: r.locked,
                built_utc_ms: r.built_utc_ms,
            })
            .ok_or_else(|| {
                ApiError::Unavailable("The recap is being built. Try again in a moment.".into())
            });
    };
    let events = state.db.all_events(profile)?;
    // Household learning: the other opted-in profiles' logs (none unless this one opted
    // in too).
    let household = crate::household::others_events(state, profile)?;
    let songs: Vec<encore_recs::Song> = state
        .db
        .catalog(profile)?
        .and_then(|(_, j)| serde_json::from_str(&j).ok())
        .unwrap_or_default();
    let past: Vec<(i32, String)> = state
        .db
        .recaps(profile)?
        .into_iter()
        .filter(|(y, _)| *y < year)
        .collect();
    let cleared: Option<i64> = state
        .db
        .profile_value(profile, CLEARED_KEY)?
        .and_then(|v| v.parse().ok());
    let watermark = state.db.play_watermark(profile)?;
    let built = tokio::time::timeout(
        Duration::from_secs(60),
        tokio::task::spawn_blocking(move || {
            let _job = job;
            let plays = plays_of(&events);
            let (from, _) = recap_input::year_span(year);
            let before = recap_input::artists_before(&plays, from);
            let mut input = recap_input::recap_input(
                year, &plays, &before, &songs, &past, &ctx, cleared, false, now,
            );
            let (_, to) = recap_input::year_span(year);
            input.household = crate::household::recap_household(&household, &plays, from, to);
            encore_recap::build_recap(&input).map(|d| (d.locked, d.to_json()))
        }),
    )
    .await
    .map_err(|_| ApiError::Unavailable("The recap took too long to build.".into()))?
    .map_err(|e| ApiError::Internal(e.to_string()))?
    .map_err(|e| ApiError::Internal(e.to_string()))?;
    let (locked, document) = built;
    state
        .db
        .put_recap(profile, year, &document, locked, now, watermark)?;
    // A delete that arrived while this was being built wins.
    prune(state, profile)?;
    Ok(RecapReply {
        document,
        locked,
        built_utc_ms: now,
    })
}

/// Which year is due for a build now, if any. `kept(year)`: the kept document's (locked,
/// built at, play watermark it saw); `watermark`: the newest play event now.
pub(crate) fn due_year(
    now: i64,
    kept: impl Fn(i32) -> Option<(bool, i64, i64)>,
    watermark: i64,
) -> Option<i32> {
    let day = recap_input::day_of(now, 0);
    let (y, m, d): (i32, u32, u32) = (
        day[..4].parse().ok()?,
        day[5..7].parse().ok()?,
        day[8..10].parse().ok()?,
    );
    match (m, d) {
        // December: the year so far, once a day.
        (12, _) => match kept(y) {
            Some((_, built, _)) if now - built < DAY_MS - 3_600_000 => None,
            _ => Some(y),
        },
        // 1 to 7 January: the final run, again when new plays arrived.
        (1, 1..=7) => {
            let jan1 = recap_input::utc_ms_of_day(y, 1, 1);
            match kept(y - 1) {
                Some((_, built, seen)) if built >= jan1 && seen >= watermark => None,
                _ => Some(y - 1),
            }
        }
        // From 8 January until it is locked: the last build, which locks it.
        _ => match kept(y - 1) {
            Some((true, _, _)) | None => None,
            Some((false, _, _)) => Some(y - 1),
        },
    }
}

/// Build every recap that is due (the hourly job). Returns how many were built.
pub async fn run_due(state: &Arc<AppState>, now: i64) -> usize {
    state
        .recap_checked
        .store(now, std::sync::atomic::Ordering::Relaxed);
    let Ok(profiles) = state.db.profiles_with(CONTEXT_KEY) else {
        return 0;
    };
    let mut built = 0;
    for profile in profiles {
        let Ok((true, deleted)) = choices_of(state, profile) else {
            continue;
        };
        let watermark = state.db.play_watermark(profile).unwrap_or(0);
        let kept = |y: i32| {
            state
                .db
                .recap(profile, y)
                .ok()
                .flatten()
                .map(|r| (r.locked, r.built_utc_ms, r.events_seen))
        };
        if let Some(year) = due_year(now, kept, watermark)
            && year > deleted
            && build_and_keep(state, profile, year, now).await.is_ok()
        {
            built += 1;
        }
    }
    built
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn the_job_runs_in_december_until_the_january_lock() {
        let at = |m: u32, d: u32| recap_input::utc_ms_of_day(2026, m, d) + 3_600_000;
        let next = |m: u32, d: u32| recap_input::utc_ms_of_day(2027, m, d) + 3_600_000;
        // November: nothing.
        assert_eq!(due_year(at(11, 30), |_| None, 0), None);
        // 1 December: the year so far; built an hour ago, not again today.
        assert_eq!(due_year(at(12, 1), |_| None, 0), Some(2026));
        assert_eq!(
            due_year(at(12, 1), |_| Some((false, at(12, 1) - 3_600_000, 0)), 0),
            None
        );
        assert_eq!(
            due_year(at(12, 2), |_| Some((false, at(12, 1), 0)), 0),
            Some(2026)
        );
        // 1 January: the final run of 2026; again when new plays arrived.
        assert_eq!(
            due_year(next(1, 1), |_| Some((false, at(12, 31), 5)), 5),
            Some(2026)
        );
        assert_eq!(
            due_year(next(1, 3), |_| Some((false, next(1, 2), 5)), 5),
            None
        );
        assert_eq!(
            due_year(next(1, 3), |_| Some((false, next(1, 2), 5)), 9),
            Some(2026)
        );
        // From 8 January: one last build, then never again.
        assert_eq!(
            due_year(next(1, 8), |_| Some((false, next(1, 7), 9)), 9),
            Some(2026)
        );
        assert_eq!(
            due_year(next(1, 9), |_| Some((true, next(1, 8), 9)), 12),
            None
        );
        assert_eq!(due_year(next(3, 1), |_| None, 0), None);
    }
}
