//! Time capsules (plan section 7: "Your 2023", "Summer favorites"): what a person kept
//! coming back to in a past year, or in the last of each season that is over. Plain history,
//! ranked by plays: no guessing, and the same on every device.

use std::collections::{BTreeMap, HashMap};

use crate::mixes::{Mix, MixSlot};
use crate::model::Model;
use crate::rank::Pick;
use crate::titles;
use crate::{Catalog, DAY_MS, History, bucket_of};

/// Enjoyed plays a year or a season needs before it makes a capsule.
const YEAR_MIN_PLAYS: u32 = 50;
const SEASON_MIN_PLAYS: u32 = 30;
const MIN_SONGS: usize = 10;
const MAX_SONGS: usize = 40;
const PER_ARTIST: usize = 3;
const SEASONS: [&str; 4] = ["winter", "spring", "summer", "autumn"];
const SEASON_TITLES: [&str; 4] = ["Winter", "Spring", "Summer", "Autumn"];

/// The civil year and month of a day since 1970 (H. Hinnant's algorithm).
fn year_month(day: i64) -> (i64, u32) {
    let z = day + 719_468;
    let era = z.div_euclid(146_097);
    let doe = z - era * 146_097;
    let yoe = (doe - doe / 1_460 + doe / 36_524 - doe / 146_096) / 365;
    let doy = doe - (365 * yoe + yoe / 4 - yoe / 100);
    let mp = (5 * doy + 2) / 153;
    let month = if mp < 10 { mp + 3 } else { mp - 9 } as u32;
    (yoe + era * 400 + i64::from(month <= 2), month)
}

/// The season a month falls in (0 winter .. 3 autumn) and the season's year: a northern
/// winter belongs to the year of its December, as a southern summer does.
fn season(year: i64, month: u32, southern: bool) -> (usize, i64) {
    let north = (month as usize % 12) / 3;
    let which = if southern { (north + 2) % 4 } else { north };
    (which, if month <= 2 { year - 1 } else { year })
}

/// Songs of one period: index to (plays, listened).
#[derive(Default)]
struct Heard {
    plays: u32,
    songs: HashMap<usize, (u32, u64)>,
}

impl Heard {
    fn add(&mut self, song: usize, listened_ms: u64) {
        self.plays += 1;
        let e = self.songs.entry(song).or_default();
        e.0 += 1;
        e.1 += listened_ms;
    }
}

fn capsule(model: &Model, cat: &Catalog, id: String, title: String, heard: &Heard) -> Option<Mix> {
    let bucket = bucket_of(model.now_utc_ms, model.utc_offset_minutes);
    let mut ranked: Vec<(usize, (u32, u64))> = heard.songs.iter().map(|(i, h)| (*i, *h)).collect();
    ranked.sort_by(|a, b| b.1.cmp(&a.1).then(a.0.cmp(&b.0)));
    let mut per_artist: HashMap<&str, usize> = HashMap::new();
    let mut songs = Vec::new();
    for (i, _) in ranked {
        if songs.len() >= MAX_SONGS {
            break;
        }
        if model.excluded(cat, i, bucket) {
            continue;
        }
        let artist = cat.get(i).artists.first().map_or("", String::as_str);
        let n = per_artist.entry(artist).or_default();
        if *n >= PER_ARTIST {
            continue;
        }
        *n += 1;
        songs.push(i);
    }
    if songs.len() < MIN_SONGS {
        return None;
    }
    let artists: Vec<&str> = songs
        .iter()
        .filter_map(|&i| cat.get(i).artists.first().map(String::as_str))
        .collect();
    Some(Mix {
        id,
        slot: MixSlot::Capsule,
        title,
        subtitle: titles::subtitle(&artists),
        moment: None,
        songs: songs
            .iter()
            .map(|&i| Pick {
                song_key: cat.get(i).key.clone(),
                exploration: false,
                reasons: Vec::new(),
            })
            .collect(),
    })
}

/// The capsules this history makes now: the last completed one of each season (the newest
/// first), then each past year (the newest first). `southern` turns the seasons round.
pub fn time_capsules(model: &Model, history: &History, cat: &Catalog, southern: bool) -> Vec<Mix> {
    let local = |t: i64, offset: i32| (t + i64::from(offset) * 60_000).div_euclid(DAY_MS);
    let (this_year, this_month) = year_month(local(model.now_utc_ms, model.utc_offset_minutes));
    let now_season = season(this_year, this_month, southern);
    let mut years: BTreeMap<i64, Heard> = BTreeMap::new();
    let mut seasons: BTreeMap<(i64, usize), Heard> = BTreeMap::new();
    for p in &history.plays {
        if p.started_utc_ms < history.epoch_start_utc_ms || !p.outcome.is_some_and(|o| o.enjoyed())
        {
            continue;
        }
        let Some(i) = cat.find(&p.song_key) else {
            continue;
        };
        let (year, month) = year_month(local(p.started_utc_ms, p.utc_offset_minutes));
        if year < this_year {
            years.entry(year).or_default().add(i, p.listened_ms);
        }
        let (which, of) = season(year, month, southern);
        if (which, of) != now_season {
            seasons
                .entry((of, which))
                .or_default()
                .add(i, p.listened_ms);
        }
    }
    let mut out = Vec::new();
    // The newest instance of each season that is over, newest first. Within a season's
    // year the order in time is spring, summer, autumn, winter (winter ends last).
    let order = |&(of, which): &(i64, usize)| {
        let north = if southern { (which + 2) % 4 } else { which };
        (of, if north == 0 { 4 } else { north })
    };
    let mut keys: Vec<(i64, usize)> = seasons.keys().copied().collect();
    keys.sort_by_key(|k| std::cmp::Reverse(order(k)));
    let mut taken = [false; 4];
    for (of, which) in keys {
        let heard = &seasons[&(of, which)];
        if taken[which] || heard.plays < SEASON_MIN_PLAYS {
            continue;
        }
        if let Some(mix) = capsule(
            model,
            cat,
            format!("capsule-{}-{of}", SEASONS[which]),
            format!("{} {of} Favorites", SEASON_TITLES[which]),
            heard,
        ) {
            taken[which] = true;
            out.push(mix);
        }
    }
    for (year, heard) in years.iter().rev() {
        if heard.plays < YEAR_MIN_PLAYS {
            continue;
        }
        if let Some(mix) = capsule(
            model,
            cat,
            format!("capsule-year-{year}"),
            format!("Your {year}"),
            heard,
        ) {
            out.push(mix);
        }
    }
    out
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::{Params, Play, tests::NOW, tests::library};

    #[test]
    fn seasons_and_years_by_the_calendar() {
        assert_eq!(year_month(0), (1970, 1));
        assert_eq!(year_month(19_782), (2024, 2));
        assert_eq!(season(2026, 7, false), (2, 2026));
        assert_eq!(season(2026, 7, true), (0, 2026));
        assert_eq!(season(2026, 1, false), (0, 2025));
        assert_eq!(season(2026, 12, false), (0, 2026));
    }

    #[test]
    fn a_past_year_and_season_become_capsules() {
        let cat = library();
        let p = Params::default();
        // 120 finished plays in July of the year before NOW's.
        let then = NOW - 430 * DAY_MS;
        let history = History {
            plays: (0..120)
                .map(|i| Play {
                    // One song of each of 30 artists (the library has 40 songs an artist).
                    song_key: cat.get((i % 30) * 40).key.clone(),
                    started_utc_ms: then + i as i64 * 600_000,
                    utc_offset_minutes: 0,
                    listened_ms: 200_000,
                    outcome: Some(crate::Outcome::Finished),
                    app_chosen: false,
                    strong_intent: false,
                })
                .collect(),
            epoch_start_utc_ms: i64::MIN,
            ..History::default()
        };
        let model = Model::build(&history, &cat, &p, NOW, 0);
        let made = time_capsules(&model, &history, &cat, false);
        assert!(!made.is_empty());
        for m in &made {
            assert_eq!(m.slot, MixSlot::Capsule);
            assert!(m.songs.len() >= MIN_SONGS && m.songs.len() <= MAX_SONGS);
            let words = m.title.split(' ').count();
            assert!((2..=4).contains(&words), "{}", m.title);
        }
        assert!(made.iter().any(|m| m.id.starts_with("capsule-year-")));
        assert!(made.iter().any(|m| m.title.ends_with("Favorites")));
        assert_eq!(made, time_capsules(&model, &history, &cat, false));
        // Nothing from a history that was reset.
        let mut reset = history.clone();
        reset.epoch_start_utc_ms = NOW;
        assert!(time_capsules(&model, &reset, &cat, false).is_empty());
    }
}
