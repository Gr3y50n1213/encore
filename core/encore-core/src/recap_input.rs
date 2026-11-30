//! The year recap's input, made the same way on a device and on the companion server
//! (plan section 25, "Where it runs": "Because the engine is the same code, the two never
//! disagree"; ADR core-0028). Both hand this module the same things:
//!
//! - the plays of the year's span (every device's, through sync) and the artists heard
//!   before it, by the same rules (finished plays only);
//! - the library as the smart-picks catalog has it (`encore_recs::Song`: genres, album,
//!   album artist, the explicit mark, the sound), the list a device sends the server;
//! - the album colours the device has (by recap album key), which it sends too;
//! - the settings: the profile's ID (the seed), the packs, the hemisphere, the offset that
//!   dates a clear, whether explicit songs are hidden (a kid profile), and the clear.
//!
//! Pure: no store, no clock, no network. `encore_recap::build_recap` then gives the same
//! bytes for the same input.

use std::collections::BTreeMap;

use encore_recap::{
    ArtistBefore, Fingerprint, Hemisphere, LyricJump, PackInfo, PastRecap, Play, RecapInput,
};
use serde::{Deserialize, Serialize};

/// The version of every pack this core knows; the app names the packs it draws.
pub const PACK_VERSION: u32 = 1;

/// The play log's value for a play still going (never counted).
const IN_PROGRESS: &str = "inProgress";

/// One play as both sides read it.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct RecapPlay {
    pub song_key: String,
    pub title: String,
    pub artist: String,
    pub album: Option<String>,
    pub started_utc_ms: i64,
    pub utc_offset_minutes: i32,
    pub listened_ms: u64,
    pub duration_ms: u64,
    pub end_reason: String,
    pub started_from: String,
    /// (line index, line start), in the order they were tapped.
    pub lyric_jumps: Vec<(u32, u64)>,
}

/// What the device sends the server with each recap ask (`PUT /recap/context`), and what
/// a device uses itself.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct RecapContext {
    /// The profile's ID on the devices: it seeds the pack, layouts and words.
    pub profile_id: String,
    pub packs: Vec<String>,
    pub southern: bool,
    /// The device's offset now, which dates a Clear listening history.
    pub utc_offset_minutes: i32,
    /// Explicit songs are hidden: a kid profile's recap (no explicit plays, no late
    /// nights).
    #[serde(default)]
    pub kid: bool,
    /// When this device added the profile's first server or music folder, for "Since
    /// 14 Jun" in a year the profile began. An older play in the log counts instead.
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub joined_utc_ms: Option<i64>,
    /// Album colours by recap album key (`album_key`), most prominent first.
    #[serde(default)]
    pub album_palettes: BTreeMap<String, Vec<String>>,
}

/// The span of plays a year's recap reads: the year in every time zone (UTC-14 to UTC+14).
pub fn year_span(year: i32) -> (i64, i64) {
    const FOURTEEN_HOURS_MS: i64 = 14 * 3_600_000;
    (
        utc_ms_of_day(year, 1, 1) - FOURTEEN_HOURS_MS,
        utc_ms_of_day(year + 1, 1, 1) + FOURTEEN_HOURS_MS,
    )
}

/// Midnight UTC at the start of a calendar day (proleptic Gregorian).
pub fn utc_ms_of_day(year: i32, month: u32, day: u32) -> i64 {
    // Howard Hinnant's days_from_civil.
    let y = i64::from(year) - i64::from(month <= 2);
    let era = y.div_euclid(400);
    let yoe = y - era * 400;
    let m = i64::from(month);
    let doy = (153 * (if m > 2 { m - 3 } else { m + 9 }) + 2) / 5 + i64::from(day) - 1;
    let doe = yoe * 365 + yoe / 4 - yoe / 100 + doy;
    (era * 146_097 + doe - 719_468) * 86_400_000
}

/// The calendar day ("YYYY-MM-DD") of an instant at a UTC offset.
pub fn day_of(utc_ms: i64, offset_minutes: i32) -> String {
    let days = (utc_ms + i64::from(offset_minutes) * 60_000).div_euclid(86_400_000);
    // civil_from_days.
    let z = days + 719_468;
    let era = z.div_euclid(146_097);
    let doe = z - era * 146_097;
    let yoe = (doe - doe / 1_460 + doe / 36_524 - doe / 146_096) / 365;
    let doy = doe - (365 * yoe + yoe / 4 - yoe / 100);
    let mp = (5 * doy + 2) / 153;
    let d = doy - (153 * mp + 2) / 5 + 1;
    let m = if mp < 10 { mp + 3 } else { mp - 9 };
    let y = yoe + era * 400 + i64::from(m <= 2);
    format!("{y:04}-{m:02}-{d:02}")
}

/// The name the recap groups an artist by, the same on every device and the server.
pub fn artist_key(artist: &str) -> String {
    artist.trim().to_lowercase()
}

/// The recap's album key: the play's artist and album, ignoring case and spaces.
pub fn album_key(artist: &str, album: &str) -> String {
    format!("{}|{}", artist_key(artist), album.trim().to_lowercase())
}

/// A song's sound as the recap reads it (energy and valence in permille), from the
/// smart-picks sound: energy as measured, valence from brightness. Integers only, so the
/// same on every platform.
pub fn fingerprint_of(s: &encore_recs::Sound) -> Fingerprint {
    let permille = |b: u8| ((u32::from(b) * 1000 + 127) / 255) as u16;
    Fingerprint {
        energy: permille(s.energy),
        valence: permille(s.brightness),
    }
}

/// Whether a play is counted at all (finished, inside the span).
pub fn counted(p: &RecapPlay, from: i64, to: i64) -> bool {
    p.started_utc_ms >= from && p.started_utc_ms < to && p.end_reason != IN_PROGRESS
}

/// Artists heard before `before`, from every earlier finished play: (name as logged,
/// plays, last played).
pub fn artists_before(plays: &[RecapPlay], before: i64) -> Vec<(String, u64, i64)> {
    let mut by: BTreeMap<&str, (u64, i64)> = BTreeMap::new();
    for p in plays {
        if p.started_utc_ms < before && p.end_reason != IN_PROGRESS {
            let e = by.entry(p.artist.as_str()).or_insert((0, i64::MIN));
            e.0 += 1;
            e.1 = e.1.max(p.started_utc_ms);
        }
    }
    by.into_iter()
        .map(|(a, (n, last))| (a.to_owned(), n, last))
        .collect()
}

/// What a kept year's document tells the next year (its pack, lead hue, minutes and
/// personality), read leniently: a field that is missing is simply not known.
pub fn past_of(year: i32, json: &str) -> PastRecap {
    let doc: serde_json::Value = serde_json::from_str(json).unwrap_or_default();
    let personality = doc["beats"]
        .as_array()
        .and_then(|b| b.iter().find(|b| b["id"] == "personality"))
        .map(|b| &b["data"]);
    PastRecap {
        year,
        pack: doc["pack"]["id"].as_str().map(String::from),
        lead_hue: doc["palette"]["leadHue"].as_u64().map(|h| h as u16),
        listened_ms: doc["totals"]["listenedMs"].as_u64(),
        personality_metric: personality
            .and_then(|p| p["metric"].as_str())
            .map(String::from),
        personality_value: personality
            .and_then(|p| p["value"].as_u64())
            .map(|v| v as u32),
    }
}

/// The engine's input. `plays`: the year's span (others are ignored); `before`: the
/// artists heard before it (`artists_before`); `library`: the catalog's songs; `past`:
/// earlier years' kept documents; `cleared_utc_ms`: the last Clear listening history;
/// `recap_off`: Guest (records nothing, so no recap).
#[allow(clippy::too_many_arguments)]
pub fn recap_input(
    year: i32,
    plays: &[RecapPlay],
    before: &[(String, u64, i64)],
    library: &[encore_recs::Song],
    past: &[(i32, String)],
    ctx: &RecapContext,
    cleared_utc_ms: Option<i64>,
    recap_off: bool,
    now: i64,
) -> RecapInput {
    let (from, to) = year_span(year);
    let songs: BTreeMap<&str, &encore_recs::Song> =
        library.iter().map(|s| (s.key.as_str(), s)).collect();
    // Songs per album as the library has it: (album, album artist).
    let mut album_sizes: BTreeMap<(&str, &str), u32> = BTreeMap::new();
    for s in library {
        if let Some(a) = s.album.as_deref() {
            *album_sizes
                .entry((a, s.album_artist.as_deref().unwrap_or("")))
                .or_default() += 1;
        }
    }
    let mut album_track_counts = BTreeMap::new();
    let mut album_palettes = BTreeMap::new();
    let mut fingerprints = BTreeMap::new();
    let mut out = Vec::new();
    for p in plays.iter().filter(|p| counted(p, from, to)) {
        let lib = songs.get(p.song_key.as_str()).copied();
        let key = p.album.as_deref().map(|a| album_key(&p.artist, a));
        if let (Some(k), Some(s)) = (&key, lib)
            && let Some(a) = s.album.as_deref()
        {
            let n = album_sizes
                .get(&(a, s.album_artist.as_deref().unwrap_or("")))
                .copied()
                .unwrap_or(0);
            album_track_counts.entry(k.clone()).or_insert(n);
        }
        if let Some(k) = &key
            && let Some(c) = ctx.album_palettes.get(k)
        {
            album_palettes.insert(k.clone(), c.clone());
        }
        if let Some(sound) = lib.and_then(|s| s.sound.as_ref()) {
            fingerprints.insert(p.song_key.clone(), fingerprint_of(sound));
        }
        out.push(Play {
            artist_key: artist_key(&p.artist),
            song_key: p.song_key.clone(),
            title: p.title.clone(),
            artist: p.artist.clone(),
            album_key: key,
            album: p.album.clone(),
            started_utc_ms: p.started_utc_ms,
            utc_offset_minutes: p.utc_offset_minutes,
            listened_ms: p.listened_ms,
            duration_ms: (p.duration_ms > 0).then_some(p.duration_ms),
            genre: lib.and_then(|s| s.genres.iter().min().cloned()),
            explicit: lib.is_some_and(|s| s.explicit),
            end_reason: Some(p.end_reason.clone()),
            started_from: Some(p.started_from.clone()),
            lyric_jumps: p
                .lyric_jumps
                .iter()
                .map(|&(line_index, line_start_ms)| LyricJump {
                    line_index,
                    line_start_ms,
                })
                .collect(),
        });
    }
    // Artists heard before the year, merged by their recap name.
    let mut merged: BTreeMap<String, (u64, i64)> = BTreeMap::new();
    for (artist, n, last) in before {
        let e = merged.entry(artist_key(artist)).or_insert((0, i64::MIN));
        e.0 += n;
        e.1 = e.1.max(*last);
    }
    let artists_before = merged
        .into_iter()
        .map(|(artist_key, (plays, last))| ArtistBefore {
            artist_key,
            plays,
            last_played_utc_ms: (last != i64::MIN).then_some(last),
        })
        .collect();
    let mut past: Vec<PastRecap> = past
        .iter()
        .filter(|(y, _)| *y < year && *y >= year - 6)
        .map(|(y, json)| past_of(*y, json))
        .collect();
    past.sort_by_key(|p| p.year);
    let no_past = past.is_empty();
    RecapInput {
        year,
        profile_id: ctx.profile_id.clone(),
        kid_profile: ctx.kid,
        recap_off,
        counted_through_utc_ms: now,
        cleared_since: cleared_utc_ms
            .filter(|&t| t > from)
            .map(|t| day_of(t, ctx.utc_offset_minutes)),
        // "Since 14 Jun" only for a profile that began inside the span: nothing heard
        // before it, no earlier recap, and the first of its first play and the day this
        // device added it.
        joined_day: ctx
            .joined_utc_ms
            .filter(|_| before.is_empty() && no_past)
            .map(|added| out.iter().map(|p| p.started_utc_ms).fold(added, i64::min))
            .filter(|&t| t > from)
            .map(|t| day_of(t, ctx.utc_offset_minutes)),
        month: None,
        household: None,
        packs: ctx
            .packs
            .iter()
            .map(|id| PackInfo {
                id: id.clone(),
                version: PACK_VERSION,
            })
            .collect(),
        past,
        album_palettes,
        album_track_counts,
        fingerprints,
        artists_before,
        hemisphere: if ctx.southern {
            Hemisphere::South
        } else {
            Hemisphere::North
        },
        plays: out,
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn days_and_spans_are_calendar_exact() {
        assert_eq!(utc_ms_of_day(1970, 1, 1), 0);
        assert_eq!(utc_ms_of_day(2026, 1, 1), 1_767_225_600_000);
        assert_eq!(day_of(1_767_225_600_000, 0), "2026-01-01");
        assert_eq!(day_of(1_767_225_600_000 - 3_600_000, 120), "2026-01-01");
        assert_eq!(day_of(1_767_225_600_000 - 3_600_000, 0), "2025-12-31");
        assert_eq!(day_of(utc_ms_of_day(2028, 2, 29), 0), "2028-02-29");
        let (from, to) = year_span(2026);
        assert_eq!(to - from, 365 * 86_400_000 + 28 * 3_600_000);
    }

    #[test]
    fn keys_ignore_case_and_spaces_and_fingerprints_are_integers() {
        assert_eq!(artist_key(" Marigold Ave "), "marigold ave");
        assert_eq!(
            album_key("Marigold Ave", "Slow Burn"),
            "marigold ave|slow burn"
        );
        let s = encore_recs::Sound {
            projection: Vec::new(),
            bpm_tenths: 0,
            energy: 255,
            brightness: 0,
            dynamics: 0,
            key: 255,
        };
        assert_eq!(
            fingerprint_of(&s),
            Fingerprint {
                energy: 1000,
                valence: 0
            }
        );
    }
}
