//! The synced profile choices the server keeps to (ADR core-0034), read from the
//! event log: `profileChoice` events (the latest by clock and device wins, as on the
//! devices), `recapDelete` tombstones, and the pinned and hidden mixes (ADR core-0036).

use std::collections::BTreeMap;

use encore_core::{DEFAULT_REFRESH_HOUR, MIXES_CHOICE, RECAP_CHOICE};
use encore_recs::Mix;
use serde_json::Value;

use crate::db::Event;

/// The value of the choice `name` in force; null when never set.
fn latest(events: &[Event], name: &str) -> Value {
    events
        .iter()
        .filter(|e| e.kind == "profileChoice" && e.payload["name"] == name)
        .max_by(|a, b| (&a.hlc, &a.device_id).cmp(&(&b.hlc, &b.device_id)))
        .map(|e| e.payload["value"].clone())
        .unwrap_or_default()
}

/// Whether the profile has a yearly recap.
pub(crate) fn recap_enabled(events: &[Event]) -> bool {
    latest(events, RECAP_CHOICE)["enabled"]
        .as_bool()
        .unwrap_or(true)
}

/// Made for you: whether it is on, and the local hour it refreshes.
pub(crate) fn mixes(events: &[Event]) -> (bool, u32) {
    let v = latest(events, MIXES_CHOICE);
    (
        v["enabled"].as_bool().unwrap_or(true),
        v["refreshHour"]
            .as_u64()
            .filter(|h| *h < 24)
            .map_or(DEFAULT_REFRESH_HOUR, |h| h as u32),
    )
}

/// The newest year whose recap was deleted; 0 for none.
pub(crate) fn recaps_deleted_through(events: &[Event]) -> i32 {
    events
        .iter()
        .filter(|e| e.kind == "recapDelete")
        .filter_map(|e| e.payload["throughYear"].as_i64())
        .filter(|y| (2000..=2100).contains(y))
        .max()
        .unwrap_or(0) as i32
}

/// The latest word on each mix of one kind (`mixPin`, `mixHide`), by clock and device.
fn mix_words<'a>(events: &'a [Event], kind: &str) -> BTreeMap<&'a str, &'a Event> {
    let mut latest: BTreeMap<&str, &Event> = BTreeMap::new();
    for e in events.iter().filter(|e| e.kind == kind) {
        let Some(id) = e.payload["mixId"].as_str() else {
            continue;
        };
        let held = latest.entry(id).or_insert(e);
        if (&e.hlc, &e.device_id) > (&held.hlc, &held.device_id) {
            *held = e;
        }
    }
    latest
}

/// The mixes the profile has pinned, as its devices hold them, newest word first
/// (ADR core-0036).
pub(crate) fn pinned_mixes(events: &[Event]) -> Vec<Mix> {
    let mut said: Vec<&Event> = mix_words(events, "mixPin")
        .into_values()
        .filter(|e| e.payload["pinned"] == true)
        .collect();
    said.sort_by(|a, b| (&b.hlc, &b.device_id).cmp(&(&a.hlc, &a.device_id)));
    said.into_iter()
        .filter_map(|e| serde_json::from_value::<Mix>(e.payload["mix"].clone()).ok())
        .collect()
}

/// The IDs of the mixes the profile has hidden.
pub(crate) fn hidden_mixes(events: &[Event]) -> Vec<String> {
    mix_words(events, "mixHide")
        .into_iter()
        .filter(|(_, e)| e.payload["hidden"] == true)
        .map(|(id, _)| id.to_owned())
        .collect()
}
