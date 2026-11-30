//! The synced profile choices the server keeps to (ADR core-0034), read from the
//! event log: `profileChoice` events (the latest by clock and device wins, as on the
//! devices) and `recapDelete` tombstones.

use encore_core::{DEFAULT_REFRESH_HOUR, MIXES_CHOICE, RECAP_CHOICE};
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
