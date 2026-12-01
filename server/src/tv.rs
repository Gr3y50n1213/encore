//! A player that plays on its own: the Roku channel (ADR android-0014), and the web,
//! LG and Samsung players (ADR web-0001). It signs in like any device, but it doesn't
//! build plays itself (the song key needs the core's Unicode rules) and it doesn't know
//! the profile's privacy choices. So:
//!
//! - `POST /tv/plays`: finished plays as the media server describes them. The server makes
//!   the same `play` event a phone would, with the core's song key and skip signal, and
//!   only if the profile's devices allow it.
//! - `GET /tv/mixes`: today's mixes as the media server's item numbers, under the same
//!   choices.
//! - `GET /tv/recap` and `GET /tv/recap/{year}`: the kept year recaps (`tv_recap.rs`).
//!
//! The choices come from the devices' `listeningChoices` events. Until one has told them,
//! nothing is recorded and no mix is shown: the TV keeps its plays and asks again.

use std::collections::{BTreeMap, HashMap, HashSet};
use std::sync::Arc;

use axum::Json;
use axum::extract::{RawQuery, State};
use axum::http::Method;
use encore_core::playlog::{EndReason, local_hour_and_weekday};
use encore_core::queue::ChosenBy;
use encore_core::signal::{Facts, classify};
use serde::{Deserialize, Serialize};
use serde_json::{Value, json};

use crate::auth::{Device, asks_to_leave};
use crate::db::Event;
use crate::error::ApiError;
use crate::recs::{HomeBody, build_home};
use crate::{AppState, now_ms};

/// The platforms these players sign in as: they make no choices of their own, and their
/// sign-in opens only what a player calls (`player_may`).
pub(crate) const PLAYER_PLATFORMS: [&str; 4] = ["roku", "web", "webos", "tizen"];
/// What a player is told when it asks for anything else.
pub(crate) const PLAYERS_ONLY: &str = "A player's sign-in (browser, TV or Roku) can only send its plays, read its mixes \
     and year recap, and sign itself out. Use an Encore app on a phone or computer for this.";

/// Whether a player's sign-in opens this request (ADR server-0003). `route` is the pattern
/// that matched, as `app` declares it; `path` and `query` are the request's own. Anything
/// not listed here is closed to players, so a new route is closed until it is added.
/// `/health`, `/auth/exchange` and `/auth/refresh` ask for no device sign-in, and so never
/// come here.
pub(crate) fn player_may(
    method: &Method,
    route: &str,
    path: &str,
    query: Option<&str>,
    own_device: &str,
) -> bool {
    match (method.as_str(), route) {
        ("POST", "/tv/plays") | ("GET", "/tv/mixes" | "/tv/recap" | "/tv/recap/{year}") => true,
        // Its own Sign out, which keeps no record: never another device, and never a
        // sign-out that would leave this install barred.
        ("DELETE", "/devices/{id}") => {
            path.strip_prefix("/devices/") == Some(own_device) && asks_to_leave(query)
        }
        _ => false,
    }
}
/// The most plays in one request.
const MOST_PLAYS: usize = 40;
/// The kind of event a device tells its choices with.
pub(crate) const CHOICES: &str = "listeningChoices";

/// What one device last said.
#[derive(Debug, Clone, Copy, Default, PartialEq, Eq)]
pub(crate) struct Choices {
    learning: bool,
    private: bool,
    sync: bool,
    pub(crate) hide_explicit: bool,
}

impl Choices {
    fn from(v: &Value) -> Choices {
        // A field that is missing or odd counts as the careful answer.
        Choices {
            learning: v["learning"].as_bool().unwrap_or(false),
            private: v["private"].as_bool().unwrap_or(true),
            sync: v["sync"].as_bool().unwrap_or(false),
            hide_explicit: v["hideExplicit"].as_bool().unwrap_or(true),
        }
    }
}

/// The profile's choices at `at_utc_ms`: each device's latest word by then (its first
/// word when it had said nothing yet), the most careful of them winning. None while no
/// device has said anything.
pub(crate) fn choices_at(
    events: &[Event],
    devices: &HashSet<String>,
    at_utc_ms: i64,
) -> Option<Choices> {
    let mut by_device: HashMap<&str, Vec<&Event>> = HashMap::new();
    for e in events {
        if e.kind == CHOICES && devices.contains(&e.device_id) {
            by_device.entry(&e.device_id).or_default().push(e);
        }
    }
    let mut all: Option<Choices> = None;
    for said in by_device.values_mut() {
        said.sort_by(|a, b| (a.created_utc_ms, &a.hlc).cmp(&(b.created_utc_ms, &b.hlc)));
        let then = said
            .iter()
            .rev()
            .find(|e| e.created_utc_ms <= at_utc_ms)
            .unwrap_or(&said[0]);
        let c = Choices::from(&then.payload);
        all = Some(match all {
            None => c,
            Some(a) => Choices {
                learning: a.learning && c.learning,
                private: a.private || c.private,
                sync: a.sync && c.sync,
                hide_explicit: a.hide_explicit || c.hide_explicit,
            },
        });
    }
    all
}

/// The profile's devices whose choices count: signed in, and not one of these players.
pub(crate) fn choosing_devices(
    state: &AppState,
    profile_id: i64,
) -> Result<HashSet<String>, ApiError> {
    Ok(state
        .db
        .signed_in_clients_but(profile_id, &PLAYER_PLATFORMS)?
        .into_iter()
        .collect())
}

/// Why nothing is recorded or shown, if so.
pub(crate) fn refusal(c: Choices) -> Option<&'static str> {
    if !c.sync {
        Some("off")
    } else if !c.learning {
        Some("learningOff")
    } else if c.private {
        Some("private")
    } else {
        None
    }
}

// A Roku may send a name in lower case, so each is taken that way too.
#[derive(Debug, Deserialize)]
#[serde(rename_all = "camelCase")]
pub(crate) struct TvPlay {
    /// The TV's own name for this play, so sending it twice stores it once.
    id: String,
    #[serde(alias = "itemid")]
    item_id: String,
    title: String,
    /// The first credited artist, else the album artist (what the song key uses).
    artist: String,
    #[serde(default)]
    album: String,
    /// The MusicBrainz recording ID, when the song has one.
    #[serde(default)]
    mbid: String,
    #[serde(alias = "durationms")]
    duration_ms: u64,
    /// When it started: seconds since 1970, and the milliseconds after that.
    #[serde(alias = "starteds")]
    started_s: i64,
    #[serde(default, alias = "startedmilli")]
    started_milli: i64,
    #[serde(default, alias = "utcoffsetminutes")]
    utc_offset_minutes: i32,
    #[serde(alias = "listenedms")]
    listened_ms: u64,
    #[serde(alias = "endreason")]
    end_reason: String,
    #[serde(default, alias = "startedfrom")]
    started_from: String,
    #[serde(default, alias = "contextid")]
    context_id: String,
    #[serde(default, alias = "chosenby")]
    chosen_by: String,
}

#[derive(Debug, Deserialize)]
pub(crate) struct PlaysBody {
    plays: Vec<TvPlay>,
}

#[derive(Debug, Serialize)]
#[serde(rename_all = "camelCase")]
pub(crate) struct PlaysReply {
    /// Done with: stored, or never to be stored. The TV forgets these.
    accepted: Vec<String>,
    stored: usize,
    /// "ok", "waiting" (no device has told the choices yet: keep the plays), "off",
    /// "learningOff" or "private".
    state: &'static str,
}

fn valid(p: &TvPlay) -> bool {
    let text = |s: &str, max: usize| s.len() <= max;
    !p.id.is_empty()
        && p.id.len() <= 48
        && p.id.chars().all(|c| c.is_ascii_alphanumeric() || c == '-')
        && !p.item_id.is_empty()
        && text(&p.item_id, 64)
        && !p.title.is_empty()
        && text(&p.title, 1000)
        && text(&p.artist, 1000)
        && text(&p.album, 1000)
        && text(&p.mbid, 64)
        && text(&p.context_id, 200)
        && p.duration_ms <= 86_400_000
        && p.listened_ms <= 86_400_000
        && (0..4_000_000_000).contains(&p.started_s)
        && (0..1000).contains(&p.started_milli)
        && (-1080..=1080).contains(&p.utc_offset_minutes)
}

fn end_reason(s: &str) -> Option<EndReason> {
    Some(match s {
        "finished" => EndReason::Finished,
        "skipped" => EndReason::Skipped,
        "error" => EndReason::Error,
        "endedBySystem" => EndReason::EndedBySystem,
        "handedOff" => EndReason::HandedOff,
        _ => return None,
    })
}

/// What a play may say it was started from (the core's `StartedFrom`).
const FROM: [&str; 13] = [
    "album",
    "playlist",
    "artist",
    "songs",
    "genre",
    "search",
    "radio",
    "mix",
    "autoplay",
    "smartShuffle",
    "queue",
    "history",
    "other",
];

/// The `play` event for one TV play, as a phone's core writes it.
fn event_of(p: &TvPlay, end: EndReason, device_id: &str, events: &[Event]) -> Event {
    let started = p.started_s * 1000 + p.started_milli;
    let ended = started + p.listened_ms as i64;
    let key = encore_sources::song_key::song_key(
        Some(p.mbid.as_str()),
        &p.artist,
        &p.title,
        p.duration_ms,
    );
    let chosen = if p.chosen_by == "app" {
        ChosenBy::App
    } else {
        ChosenBy::User
    };
    let rules = encore_core::tokens::tokens().signal;
    let heard_recently = events.iter().any(|e| {
        e.kind == "play"
            && e.payload["songKey"] == key.as_str()
            && e.payload["listenedMs"].as_u64().unwrap_or(0) >= rules.early_skip_ms
            && e.payload["startedUtcMs"]
                .as_i64()
                .is_some_and(|t| t < started && t >= started - rules.too_soon_ms)
    });
    let signal = classify(
        &Facts {
            end,
            listened_ms: p.listened_ms,
            duration_ms: p.duration_ms,
            chosen_by: chosen,
            ms_since_interruption: None,
            heard_recently,
        },
        &rules,
    );
    let (hour, weekday) = local_hour_and_weekday(started, p.utc_offset_minutes);
    let from = FROM
        .into_iter()
        .find(|f| *f == p.started_from)
        .unwrap_or("other");
    Event {
        id: format!("tv-{}", p.id),
        device_id: device_id.to_owned(),
        kind: "play".into(),
        hlc: format!("{ended:013}-00000"),
        version: 1,
        payload: json!({
            "deviceId": device_id, "songKey": key, "sourceKind": "jellyfin",
            "sourceItemId": p.item_id, "title": p.title, "artist": p.artist,
            "album": (!p.album.is_empty()).then_some(&p.album),
            "durationMs": p.duration_ms, "startedUtcMs": started,
            "utcOffsetMinutes": p.utc_offset_minutes, "localHour": hour,
            "localWeekday": weekday, "listenedMs": p.listened_ms,
            "endReason": end.as_str(), "startedFrom": from,
            "contextId": (!p.context_id.is_empty()).then_some(&p.context_id),
            "chosenBy": chosen.as_str(), "updatedUtcMs": ended, "signal": signal.as_str(),
            "origin": null, "seeks": 0,
        }),
        created_utc_ms: started,
    }
}

/// `POST /tv/plays`.
pub(crate) async fn plays(
    State(state): State<Arc<AppState>>,
    Device(d): Device,
    Json(body): Json<PlaysBody>,
) -> Result<Json<PlaysReply>, ApiError> {
    if body.plays.len() > MOST_PLAYS {
        return Err(ApiError::BadRequest(format!(
            "at most {MOST_PLAYS} plays at once"
        )));
    }
    let events = state.db.all_events(d.profile_id)?;
    let devices = choosing_devices(&state, d.profile_id)?;
    let now = now_ms();
    let Some(current) = choices_at(&events, &devices, now) else {
        return Ok(Json(PlaysReply {
            accepted: Vec::new(),
            stored: 0,
            state: "waiting",
        }));
    };
    let mut accepted = Vec::with_capacity(body.plays.len());
    let mut kept = Vec::new();
    for p in &body.plays {
        accepted.push(p.id.clone());
        // A malformed play is dropped: sending it again would not mend it.
        let Some(end) = end_reason(&p.end_reason).filter(|_| valid(p)) else {
            continue;
        };
        // Refused now or when it was played: it is never recorded.
        let then = choices_at(&events, &devices, p.started_s * 1000 + p.started_milli);
        if refusal(current).is_some() || then.is_none_or(|c| refusal(c).is_some()) {
            continue;
        }
        kept.push(event_of(p, end, &d.client_device_id, &events));
    }
    let stored = kept.len();
    if stored > 0 {
        let (_, changed) = state.db.push(&d, &kept, now)?;
        if changed {
            state.wake(d.profile_id);
            state.live.nudge(d.profile_id, &d.device_id);
        }
    }
    Ok(Json(PlaysReply {
        accepted,
        stored,
        state: refusal(current).unwrap_or("ok"),
    }))
}

#[derive(Debug, Serialize)]
pub(crate) struct TvMix {
    id: String,
    title: String,
    subtitle: String,
    /// The media server's item numbers, in the mix's order.
    items: Vec<String>,
}

#[derive(Debug, Serialize)]
pub(crate) struct MixesReply {
    /// "ok", "waiting", "off", "learningOff", "private" or "noList" (no device has sent
    /// a song list with the server's item numbers yet).
    state: &'static str,
    mixes: Vec<TvMix>,
}

/// A song of the stored list, with its items by media server.
#[derive(Debug, Deserialize)]
pub(crate) struct Listed {
    pub(crate) key: String,
    #[serde(default)]
    pub(crate) artists: Vec<String>,
    #[serde(default)]
    pub(crate) album: Option<String>,
    #[serde(default)]
    pub(crate) album_artist: Option<String>,
    #[serde(default)]
    explicit: bool,
    #[serde(default)]
    items: BTreeMap<String, String>,
}

/// The songs of the stored list that the profile's media server has, each after its item
/// number there, without explicit ones when the profile hides them. None without a list.
pub(crate) fn playable(
    state: &AppState,
    profile_id: i64,
    hide_explicit: bool,
) -> Result<Vec<(String, Listed)>, ApiError> {
    let Some((_, songs)) = state.db.catalog(profile_id)? else {
        return Ok(Vec::new());
    };
    let server = state.db.media_server_id(profile_id)?;
    let listed: Vec<Listed> =
        serde_json::from_str(&songs).map_err(|e| ApiError::Internal(e.to_string()))?;
    Ok(listed
        .into_iter()
        .filter(|s| !(hide_explicit && s.explicit))
        .filter_map(|mut s| s.items.remove(&server).map(|i| (i, s)))
        .collect())
}

fn no_mixes(state: &'static str) -> Result<Json<MixesReply>, ApiError> {
    Ok(Json(MixesReply {
        state,
        mixes: Vec::new(),
    }))
}

/// `GET /tv/mixes?utcOffsetMinutes=`.
pub(crate) async fn mixes(
    State(state): State<Arc<AppState>>,
    Device(d): Device,
    RawQuery(raw): RawQuery,
) -> Result<Json<MixesReply>, ApiError> {
    let offset: i32 = url::form_urlencoded::parse(raw.unwrap_or_default().as_bytes())
        .find(|(k, _)| k == "utcOffsetMinutes")
        .and_then(|(_, v)| v.parse().ok())
        .filter(|m| (-1080..=1080).contains(m))
        .unwrap_or(0);
    let events = state.db.all_events(d.profile_id)?;
    let devices = choosing_devices(&state, d.profile_id)?;
    let now = now_ms();
    let Some(choices) = choices_at(&events, &devices, now) else {
        return no_mixes("waiting");
    };
    if let Some(why) = refusal(choices) {
        return no_mixes(why);
    }
    let (on, refresh_hour) = crate::choices::mixes(&events);
    let pinned = crate::choices::pinned_mixes(&events);
    if !on && pinned.is_empty() {
        // Made for you is off and nothing is pinned: a TV has nothing to show.
        return no_mixes("ok");
    }
    let items: HashMap<String, String> = playable(&state, d.profile_id, choices.hide_explicit)?
        .into_iter()
        .map(|(item, s)| (s.key, item))
        .collect();
    if items.is_empty() {
        return no_mixes("noList");
    }
    // The set the profile's devices see today; one is built only when there is none for
    // today yet, so a TV never changes a day's mixes under a phone.
    let held: Option<encore_recs::MixSet> = state
        .db
        .mix_set(d.profile_id)?
        .and_then(|j| serde_json::from_str(&j).ok());
    let local = now + i64::from(offset) * 60_000;
    let today = local.div_euclid(encore_recs::DAY_MS);
    let early = local.rem_euclid(encore_recs::DAY_MS) < i64::from(refresh_hour) * 3_600_000;
    let today_set = match held {
        // Off: the pinned mixes only, as on the devices.
        _ if !on => Vec::new(),
        Some(s) if s.day >= today || (early && s.day == today - 1) => s.mixes,
        _ => {
            build_home(
                state.clone(),
                d.profile_id,
                HomeBody::for_tv(offset, choices.hide_explicit),
            )
            .await?
            .set
            .mixes
        }
    };
    // Pinned first, then the day's others that no device hid.
    let hidden = crate::choices::hidden_mixes(&events);
    let others: Vec<_> = today_set
        .into_iter()
        .filter(|m| !hidden.contains(&m.id) && !pinned.iter().any(|p| p.id == m.id))
        .collect();
    let mixes: Vec<TvMix> = pinned
        .into_iter()
        .chain(others)
        .map(|m| TvMix {
            items: m
                .songs
                .iter()
                .filter_map(|p| items.get(&p.song_key).cloned())
                .collect(),
            id: m.id,
            title: m.title,
            subtitle: m.subtitle,
        })
        .filter(|m| !m.items.is_empty())
        .collect();
    Ok(Json(MixesReply { state: "ok", mixes }))
}
