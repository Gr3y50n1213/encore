//! Household learning (plan sections 7 and 25; ADR core-0030): profiles of the same media
//! server that opted in share anonymous counts, which helps small libraries and gives the
//! recap its household deep cut. Off until a profile turns it on, and it only ever sees the
//! other profiles that turned it on too.
//!
//! What leaves a profile: how often two songs were heard in one listening session, summed
//! over everyone else who opted in, and, for the recap, how many of them played a song.
//! Never who. In a household of two opted-in profiles those counts are necessarily the other
//! person's: the app says so before the switch is turned on.
//!
//! - `GET /household`, `PUT /household {optedIn}`: this profile's choice.
//! - `GET /household/co-listens`: the pairs, for a device's own ranking.

use std::collections::{BTreeMap, BTreeSet};
use std::sync::Arc;

use axum::Json;
use axum::extract::State;
use encore_core::encore_recap::Household;
use encore_core::recap_input::RecapPlay;
use serde::{Deserialize, Serialize};

use crate::AppState;
use crate::auth::Device;
use crate::db::Event;
use crate::error::ApiError;

/// In profile_state: "1" while the profile shares and receives.
pub(crate) const KEY: &str = "householdLearning";
/// The most other profiles counted.
const MOST_OTHERS: usize = 20;
/// Plays under this are not counted (the recap's own rule).
const COUNTED_MS: u64 = 2_000;

#[derive(Debug, Serialize)]
#[serde(rename_all = "camelCase")]
pub(crate) struct HouseholdReply {
    opted_in: bool,
    /// Other profiles of the same media server that opted in; 0 while this one hasn't.
    others: u32,
}

#[derive(Debug, Deserialize)]
#[serde(rename_all = "camelCase")]
pub(crate) struct HouseholdBody {
    opted_in: bool,
}

#[derive(Debug, Serialize)]
#[serde(rename_all = "camelCase")]
pub(crate) struct CoListens {
    others: u32,
    /// (song key, song key, sessions), the most shared first.
    pairs: Vec<(String, String, u32)>,
}

/// The other opted-in profiles of this one's media server; none unless it opted in too.
fn others_of(state: &AppState, profile: i64) -> Result<Vec<i64>, ApiError> {
    let mut others = state.db.household_others(profile, KEY)?;
    others.truncate(MOST_OTHERS);
    Ok(others)
}

fn reply(state: &AppState, profile: i64) -> Result<Json<HouseholdReply>, ApiError> {
    Ok(Json(HouseholdReply {
        opted_in: state.db.profile_value(profile, KEY)?.as_deref() == Some("1"),
        others: others_of(state, profile)?.len() as u32,
    }))
}

/// `GET /household`.
pub(crate) async fn get(
    State(state): State<Arc<AppState>>,
    Device(d): Device,
) -> Result<Json<HouseholdReply>, ApiError> {
    reply(&state, d.profile_id)
}

/// `PUT /household`.
pub(crate) async fn put(
    State(state): State<Arc<AppState>>,
    Device(d): Device,
    Json(body): Json<HouseholdBody>,
) -> Result<Json<HouseholdReply>, ApiError> {
    state
        .db
        .set_profile_value(d.profile_id, KEY, if body.opted_in { "1" } else { "0" })?;
    reply(&state, d.profile_id)
}

/// The other opted-in profiles' event logs.
pub(crate) fn others_events(state: &AppState, profile: i64) -> Result<Vec<Vec<Event>>, ApiError> {
    others_of(state, profile)?
        .into_iter()
        .map(|other| Ok(state.db.all_events(other)?))
        .collect()
}

/// `GET /household/co-listens`.
pub(crate) async fn co_listens(
    State(state): State<Arc<AppState>>,
    Device(d): Device,
) -> Result<Json<CoListens>, ApiError> {
    let logs = others_events(&state, d.profile_id)?;
    let others = logs.len() as u32;
    let pairs = tokio::task::spawn_blocking(move || pairs_of(&logs))
        .await
        .map_err(|e| ApiError::Internal(e.to_string()))?;
    Ok(Json(CoListens { others, pairs }))
}

/// The engine's co-listen pairs over other profiles' logs.
pub(crate) fn pairs_of(logs: &[Vec<Event>]) -> Vec<(String, String, u32)> {
    let empty = encore_recs::Catalog::new(Vec::new());
    let histories: Vec<encore_recs::History> = logs
        .iter()
        .map(|events| crate::recs::history_from(events, &empty))
        .collect();
    encore_recs::co_listens(&histories, &encore_recs::Params::default())
}

/// For the recap of one profile: how many of the others played each of its songs in the
/// span `from..to`. None when it didn't opt in or nobody else did.
pub(crate) fn recap_household(
    logs: &[Vec<Event>],
    mine: &[RecapPlay],
    from: i64,
    to: i64,
) -> Option<Household> {
    if logs.is_empty() {
        return None;
    }
    let in_span = |p: &RecapPlay| {
        p.started_utc_ms >= from && p.started_utc_ms < to && p.listened_ms >= COUNTED_MS
    };
    let wanted: BTreeSet<&str> = mine
        .iter()
        .filter(|p| in_span(p))
        .map(|p| p.song_key.as_str())
        .collect();
    let mut listeners: BTreeMap<String, u32> = BTreeMap::new();
    for events in logs {
        let theirs: BTreeSet<String> = crate::recap::plays_of(events)
            .into_iter()
            .filter(|p| in_span(p) && wanted.contains(p.song_key.as_str()))
            .map(|p| p.song_key)
            .collect();
        for key in theirs {
            *listeners.entry(key).or_default() += 1;
        }
    }
    Some(Household {
        others: logs.len() as u32,
        listeners,
    })
}
