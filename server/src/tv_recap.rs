//! What a player on its own (`tv.rs`) may read of the year recap (ADR web-0002). It is
//! read only: nothing is built for a player, and it is given nothing of anyone else's.
//!
//! - `GET /tv/recap`: the years kept, newest first.
//! - `GET /tv/recap/{year}`: one kept year, cut down to what the player's screens draw,
//!   its songs as the media server's item numbers. A song the server's list doesn't have
//!   is left out, and so is an artist or album with no such song. The household's card,
//!   the full top lists, the song keys and every other beat stay here.
//!
//! The same choices as the mixes come first (`waiting`, `off`, `learningOff`, `private`,
//! `noList`), then the recap's own: `recapOff`, and a deleted year is gone. A copy that
//! isn't locked and was built before listening history was cleared is held back until the
//! next build.

use std::collections::{HashMap, HashSet};
use std::sync::Arc;

use axum::Json;
use axum::extract::{Path, State};
use encore_core::recap_input::artist_key;
use serde::Serialize;
use serde_json::Value;

use crate::auth::Device;
use crate::db::CLEARED_KEY;
use crate::error::ApiError;
use crate::tv::{CHOICES, Listed, choices_at, choosing_devices, playable, refusal};
use crate::{AppState, now_ms};

/// The songs the "Your songs" screen shows.
const TOP_SONGS: usize = 5;
/// The most songs of the year's playlist.
const MOST_PLAYLIST: usize = 100;

/// What a player may be told of: the songs it can play, and the newest deleted year.
struct Allowed {
    songs: Vec<(String, Listed)>,
    deleted: i32,
}

/// Why a player is given nothing, or what it may be told of.
fn allowed(state: &AppState, profile: i64) -> Result<Result<Allowed, &'static str>, ApiError> {
    let events = state.db.events_of(profile, CHOICES)?;
    let devices = choosing_devices(state, profile)?;
    let Some(choices) = choices_at(&events, &devices, now_ms()) else {
        return Ok(Err("waiting"));
    };
    if let Some(why) = refusal(choices) {
        return Ok(Err(why));
    }
    let (enabled, deleted) = crate::recap::choices_of(state, profile)?;
    if !enabled {
        return Ok(Err("recapOff"));
    }
    let songs = playable(state, profile, choices.hide_explicit)?;
    if songs.is_empty() {
        return Ok(Err("noList"));
    }
    Ok(Ok(Allowed { songs, deleted }))
}

/// The kept copy of `year` a player may be shown. None for a year never kept or deleted,
/// one with nothing to show, and one that isn't locked and is older than the last clear.
fn kept(
    state: &AppState,
    profile: i64,
    year: i32,
    deleted: i32,
) -> Result<Option<Value>, ApiError> {
    if year <= deleted {
        return Ok(None);
    }
    let Some(r) = state.db.recap(profile, year)? else {
        return Ok(None);
    };
    let cleared: Option<i64> = state
        .db
        .profile_value(profile, CLEARED_KEY)?
        .and_then(|v| v.parse().ok());
    if !r.locked && cleared.is_some_and(|t| t > r.built_utc_ms) {
        return Ok(None);
    }
    Ok(serde_json::from_str::<Value>(&r.document)
        .ok()
        .filter(|v| v["kind"] != "none"))
}

#[derive(Debug, Serialize)]
pub(crate) struct YearsReply {
    /// "ok", "waiting", "off", "learningOff", "private", "noList" or "recapOff".
    state: &'static str,
    /// Newest first.
    years: Vec<i32>,
}

/// `GET /tv/recap`.
pub(crate) async fn years(
    State(state): State<Arc<AppState>>,
    Device(d): Device,
) -> Result<Json<YearsReply>, ApiError> {
    let told = match allowed(&state, d.profile_id)? {
        Ok(told) => told,
        Err(why) => {
            return Ok(Json(YearsReply {
                state: why,
                years: Vec::new(),
            }));
        }
    };
    let mut years = Vec::new();
    for (year, _) in state.db.recaps(d.profile_id)?.into_iter().rev() {
        if kept(&state, d.profile_id, year, told.deleted)?.is_some() {
            years.push(year);
        }
    }
    Ok(Json(YearsReply { state: "ok", years }))
}

#[derive(Debug, Serialize)]
pub(crate) struct YearReply {
    /// As for the years, and "none" when there is nothing for this year.
    state: &'static str,
    #[serde(skip_serializing_if = "Option::is_none")]
    recap: Option<PlayerRecap>,
}

#[derive(Debug, Serialize)]
#[serde(rename_all = "camelCase")]
struct PlayerRecap {
    year: i32,
    /// "short" or "full".
    kind: String,
    so_far: bool,
    counted_through_utc_ms: i64,
    /// "YYYY-MM-DD": counted only since then.
    #[serde(skip_serializing_if = "Option::is_none")]
    since: Option<String>,
    /// The year's colours, "#rrggbb".
    colours: Vec<String>,
    #[serde(skip_serializing_if = "Option::is_none")]
    artist: Option<Artist>,
    #[serde(skip_serializing_if = "Option::is_none")]
    songs: Option<Songs>,
    #[serde(skip_serializing_if = "Option::is_none")]
    album: Option<Album>,
    #[serde(skip_serializing_if = "Option::is_none")]
    time: Option<Time>,
    #[serde(skip_serializing_if = "Option::is_none")]
    playlist: Option<Playlist>,
}

#[derive(Debug, Serialize)]
#[serde(rename_all = "camelCase")]
struct Artist {
    name: String,
    plays: u64,
    listened_ms: u64,
    /// A song of theirs, for finding them: the best loved of the year's, else any.
    item: String,
    /// The best loved of the year's songs that is theirs: what the screen plays.
    #[serde(skip_serializing_if = "Option::is_none")]
    song: Option<String>,
    /// Seconds on screen.
    seconds: u64,
}

#[derive(Debug, Serialize)]
#[serde(rename_all = "camelCase")]
struct Songs {
    seconds: u64,
    /// Where the first song's sound starts, when the document says.
    #[serde(skip_serializing_if = "Option::is_none")]
    snippet_start_ms: Option<u64>,
    top: Vec<Song>,
}

#[derive(Debug, Serialize)]
struct Song {
    item: String,
    title: String,
    artist: String,
    plays: u64,
}

#[derive(Debug, Serialize)]
#[serde(rename_all = "camelCase")]
struct Album {
    name: String,
    artist: String,
    plays: u64,
    listened_ms: u64,
    #[serde(skip_serializing_if = "Option::is_none")]
    play_throughs: Option<u64>,
    /// A song on it, for finding it: the best loved of the year's, else any.
    item: String,
    /// The best loved of the year's songs that is on it: what the screen plays.
    #[serde(skip_serializing_if = "Option::is_none")]
    song: Option<String>,
    seconds: u64,
}

#[derive(Debug, Serialize)]
#[serde(rename_all = "camelCase")]
struct Time {
    minutes: u64,
    /// 0 to 23, when the document has a listening clock.
    #[serde(skip_serializing_if = "Option::is_none")]
    peak_hour: Option<u64>,
    #[serde(skip_serializing_if = "Option::is_none")]
    peak_part: Option<String>,
    seconds: u64,
}

#[derive(Debug, Serialize)]
struct Playlist {
    title: String,
    items: Vec<String>,
}

/// `GET /tv/recap/{year}`.
pub(crate) async fn year(
    State(state): State<Arc<AppState>>,
    Device(d): Device,
    Path(year): Path<i32>,
) -> Result<Json<YearReply>, ApiError> {
    if !(2000..=2100).contains(&year) {
        return Err(ApiError::BadRequest("No recap for that year".into()));
    }
    let told = match allowed(&state, d.profile_id)? {
        Ok(told) => told,
        Err(why) => {
            return Ok(Json(YearReply {
                state: why,
                recap: None,
            }));
        }
    };
    let recap = kept(&state, d.profile_id, year, told.deleted)?
        .map(|document| cut(year, &document, &told.songs));
    Ok(Json(YearReply {
        state: if recap.is_some() { "ok" } else { "none" },
        recap,
    }))
}

fn text(v: &Value) -> String {
    v.as_str().unwrap_or_default().to_owned()
}

fn number(v: &Value) -> u64 {
    v.as_u64().unwrap_or(0)
}

fn list(v: &Value) -> &[Value] {
    v.as_array().map(Vec::as_slice).unwrap_or_default()
}

/// Whether the song is `artist`'s, as the apps decide it: credited as a whole or first,
/// or the album's artist.
fn by(song: &Listed, artist: &str) -> bool {
    let wanted = artist_key(artist);
    let credit = artist_key(&song.artists.join(", "));
    !wanted.is_empty()
        && (credit == wanted
            || credit.starts_with(&format!("{wanted}, "))
            || song
                .album_artist
                .as_deref()
                .is_some_and(|a| artist_key(a) == wanted))
}

/// A kept document and the songs a player may be told of.
struct Cut<'a> {
    document: &'a Value,
    songs: &'a [(String, Listed)],
    /// Song key to the item and the listed song.
    mine: HashMap<&'a str, (&'a str, &'a Listed)>,
}

impl<'a> Cut<'a> {
    fn new(document: &'a Value, songs: &'a [(String, Listed)]) -> Cut<'a> {
        let mine = songs
            .iter()
            .map(|(item, s)| (s.key.as_str(), (item.as_str(), s)))
            .collect();
        Cut {
            document,
            songs,
            mine,
        }
    }

    /// A beat's data and its seconds on screen.
    fn beat(&self, kind: &str) -> Option<(&'a Value, u64)> {
        list(&self.document["beats"])
            .iter()
            .find(|b| b["data"]["type"] == kind)
            .map(|b| (&b["data"], number(&b["seconds"])))
    }

    /// The item of a song of the document, when the player may have it.
    fn item(&self, song_key: &Value) -> Option<&'a str> {
        self.mine.get(song_key.as_str()?).map(|(item, _)| *item)
    }

    /// The year's song keys, best loved first: the five, the detail's, the playlist's.
    fn ranked(&self) -> Vec<&'a str> {
        let mut keys = Vec::new();
        if let Some((data, _)) = self.beat("topSong") {
            keys.extend(list(&data["top"]).iter().filter_map(|s| s["key"].as_str()));
        }
        let detail = list(&self.document["detail"]["topSongs"]);
        keys.extend(detail.iter().filter_map(|s| s["key"].as_str()));
        if let Some((data, _)) = self.beat("closer") {
            keys.extend(list(&data["songKeys"]).iter().filter_map(Value::as_str));
        }
        keys
    }

    /// The item of the best loved of the year's songs that fits, and the item of that
    /// one, else of any that fits.
    fn find(&self, fits: impl Fn(&Listed) -> bool) -> Option<(String, Option<String>)> {
        let ranked = self
            .ranked()
            .iter()
            .filter_map(|k| self.mine.get(k))
            .find(|(_, s)| fits(s))
            .map(|(item, _)| (*item).to_owned());
        let item = ranked.clone().or_else(|| {
            self.songs
                .iter()
                .find(|(_, s)| fits(s))
                .map(|(item, _)| item.clone())
        })?;
        Some((item, ranked))
    }

    fn artist(&self) -> Option<Artist> {
        let (data, seconds) = self.beat("topArtist")?;
        let top = list(&data["top"]).first()?;
        let name = text(&top["name"]);
        let (item, song) = self.find(|s| by(s, &name))?;
        Some(Artist {
            item,
            song,
            plays: number(&top["plays"]),
            listened_ms: number(&top["listenedMs"]),
            seconds,
            name,
        })
    }

    fn top_songs(&self) -> Option<Songs> {
        let (data, seconds) = self.beat("topSong")?;
        let all = list(&data["top"]);
        let top: Vec<Song> = all
            .iter()
            .take(TOP_SONGS)
            .filter_map(|s| {
                Some(Song {
                    item: self.item(&s["key"])?.to_owned(),
                    title: text(&s["title"]),
                    artist: text(&s["artist"]),
                    plays: number(&s["plays"]),
                })
            })
            .collect();
        // The start was found for the number one song, so it goes only with that one.
        let first_is_there = all.first().and_then(|s| self.item(&s["key"])).is_some();
        (!top.is_empty()).then(|| Songs {
            seconds,
            snippet_start_ms: data["snippetStartMs"].as_u64().filter(|_| first_is_there),
            top,
        })
    }

    fn album(&self) -> Option<Album> {
        let (data, seconds) = self.beat("topAlbum")?;
        let top = list(&data["top"]).first()?;
        let (name, artist) = (text(&top["name"]), text(&top["artist"]));
        let wanted = artist_key(&name);
        let (item, song) = self.find(|s| {
            s.album.as_deref().is_some_and(|a| artist_key(a) == wanted) && by(s, &artist)
        })?;
        Some(Album {
            item,
            song,
            plays: number(&top["plays"]),
            listened_ms: number(&top["listenedMs"]),
            play_throughs: data["playThroughs"].as_u64(),
            seconds,
            name,
            artist,
        })
    }

    fn time(&self) -> Option<Time> {
        let (data, seconds) = self.beat("minutes")?;
        let minutes = number(&data["minutes"]);
        (minutes > 0).then(|| Time {
            minutes,
            peak_hour: self
                .beat("listeningClock")
                .and_then(|(clock, _)| clock["peakHour"].as_u64())
                .filter(|h| *h < 24),
            peak_part: data["peakPart"].as_str().map(str::to_owned),
            seconds,
        })
    }

    fn playlist(&self) -> Option<Playlist> {
        let (data, _) = self.beat("closer")?;
        let mut seen = HashSet::new();
        let items: Vec<String> = list(&data["songKeys"])
            .iter()
            .filter_map(|k| self.item(k))
            .filter(|item| seen.insert(*item))
            .take(MOST_PLAYLIST)
            .map(str::to_owned)
            .collect();
        (!items.is_empty()).then(|| Playlist {
            title: text(&data["title"]),
            items,
        })
    }
}

/// The player's part of a kept document: only what its screens draw, only songs the
/// media server has.
fn cut(year: i32, document: &Value, songs: &[(String, Listed)]) -> PlayerRecap {
    let part = Cut::new(document, songs);
    PlayerRecap {
        year,
        kind: text(&document["kind"]),
        so_far: document["soFar"].as_bool().unwrap_or(false),
        counted_through_utc_ms: document["countedThroughUtcMs"].as_i64().unwrap_or(0),
        since: document["since"]["day"].as_str().map(str::to_owned),
        colours: list(&document["palette"]["colours"])
            .iter()
            .filter_map(|c| c.as_str().map(str::to_owned))
            .collect(),
        artist: part.artist(),
        songs: part.top_songs(),
        album: part.album(),
        time: part.time(),
        playlist: part.playlist(),
    }
}
