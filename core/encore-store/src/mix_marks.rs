//! Pinned and hidden mixes, synced between a profile's devices (ADR core-0036; plan
//! section 5: pinned items are mutable state). A `mixPin` event carries the mix with its
//! songs, a `mixHide` one its ID; for each mix the latest (clock, device) wins. The lists
//! stay where they always were in `recs_state`, as JSON the core reads.

use serde_json::{Value, json};

use crate::{Result, Store};

/// The pinned mixes, newest first: a list of `encore_recs::Mix` as JSON.
pub const PINNED_MIXES_KEY: &str = "pinnedMixes";
/// The IDs of the mixes hidden from their day's set.
pub const HIDDEN_MIXES_KEY: &str = "hiddenMixes";
/// Today's set (`encore_recs::MixSet` as JSON).
pub const MIX_SET_KEY: &str = "mixSet";
/// Copies of the mixes hidden lately, so one shown again returns to its set:
/// `[{"at": place in the set, "mix": Mix}]`.
const HIDDEN_COPIES_KEY: &str = "hiddenMixCopies";
/// More than a few days' sets: older copies go first.
const KEPT_COPIES: usize = 24;
/// What was last said about each mix: "pin:<id>" or "hide:<id>" to [clock, device].
const MARKS_KEY: &str = "mixMarks";

impl Store {
    fn mix_json(&self, key: &str) -> Result<Option<Value>> {
        Ok(self
            .recs_state(key)?
            .and_then(|j| serde_json::from_str(&j).ok()))
    }

    /// Whether anything was said about this pin yet, here or on another device.
    pub fn mix_pin_marked(&self, mix_id: &str) -> Result<bool> {
        Ok(self
            .mix_json(MARKS_KEY)?
            .is_some_and(|m| !m[format!("pin:{mix_id}")].is_null()))
    }

    /// Keep the word `(hlc, device_id)` about `mark` if it is newer than the one held.
    fn mark_mix(&self, mark: String, hlc: &str, device_id: &str) -> Result<bool> {
        let mut marks = self
            .mix_json(MARKS_KEY)?
            .filter(Value::is_object)
            .unwrap_or_else(|| json!({}));
        let held = &marks[&mark];
        if !held.is_null()
            && (hlc, device_id)
                <= (
                    held[0].as_str().unwrap_or(""),
                    held[1].as_str().unwrap_or(""),
                )
        {
            return Ok(false);
        }
        marks[mark] = json!([hlc, device_id]);
        self.set_recs_state(MARKS_KEY, Some(&marks.to_string()))?;
        Ok(true)
    }

    /// A mix pinned (`mix` is its copy, songs and all) or unpinned. A newer copy of a
    /// pinned mix takes its place; a new pin goes first. A mix downloaded on this device
    /// keeps its pin here, since the download needs its songs. Returns whether this word
    /// was the newest.
    pub fn apply_mix_pin(
        &self,
        mix_id: &str,
        pinned: bool,
        mix: &Value,
        hlc: &str,
        device_id: &str,
    ) -> Result<bool> {
        if mix_id.is_empty() || (pinned && (mix["id"] != mix_id || !mix["songs"].is_array())) {
            return Ok(false);
        }
        if !self.mark_mix(format!("pin:{mix_id}"), hlc, device_id)? {
            return Ok(false);
        }
        if !pinned && self.download_collection("mix", mix_id)?.is_some() {
            return Ok(true);
        }
        let mut list = match self.mix_json(PINNED_MIXES_KEY)? {
            Some(Value::Array(list)) => list,
            _ => Vec::new(),
        };
        let at = list.iter().position(|m| m["id"] == mix_id);
        match (pinned, at) {
            (true, Some(i)) => list[i] = mix.clone(),
            (true, None) => list.insert(0, mix.clone()),
            (false, Some(i)) => {
                list.remove(i);
            }
            (false, None) => {}
        }
        self.set_recs_state(PINNED_MIXES_KEY, Some(&Value::Array(list).to_string()))?;
        Ok(true)
    }

    fn hidden_mix_ids(&self) -> Result<Vec<String>> {
        Ok(self
            .mix_json(HIDDEN_MIXES_KEY)?
            .and_then(|v| serde_json::from_value(v).ok())
            .unwrap_or_default())
    }

    fn mix_copies(&self) -> Result<Vec<Value>> {
        Ok(match self.mix_json(HIDDEN_COPIES_KEY)? {
            Some(Value::Array(list)) => list,
            _ => Vec::new(),
        })
    }

    fn keep_mix_copies(&self, copies: &[Value]) -> Result<()> {
        self.set_recs_state(HIDDEN_COPIES_KEY, Some(&json!(copies).to_string()))
    }

    /// The mixes hidden from the kept set's day, as they were, the latest hidden first.
    /// Older days' mixes don't come back, so they aren't listed.
    pub fn hidden_mixes_of_the_day(&self) -> Result<Vec<Value>> {
        let Some(day) = self.mix_json(MIX_SET_KEY)?.and_then(|s| s["day"].as_i64()) else {
            return Ok(Vec::new());
        };
        let (prefix, hidden) = (format!("mix-{day}-"), self.hidden_mix_ids()?);
        Ok(self
            .mix_copies()?
            .into_iter()
            .rev()
            .map(|mut c| c["mix"].take())
            .filter(|m| {
                m["id"]
                    .as_str()
                    .is_some_and(|id| id.starts_with(&prefix) && hidden.iter().any(|h| h == id))
            })
            .collect())
    }

    /// Put the mixes shown again (only `only`, when given) back into `set` where they
    /// were, if they are of its day and it lacks them. Returns whether it changed.
    pub fn put_back_shown_mixes(&self, set: &mut Value, only: Option<&str>) -> Result<bool> {
        let Some(day) = set["day"].as_i64() else {
            return Ok(false);
        };
        let (prefix, hidden) = (format!("mix-{day}-"), self.hidden_mix_ids()?);
        let copies = self.mix_copies()?;
        let Some(mixes) = set["mixes"].as_array_mut() else {
            return Ok(false);
        };
        let mut changed = false;
        for copy in copies {
            let Some(id) = copy["mix"]["id"].as_str() else {
                continue;
            };
            if !id.starts_with(&prefix)
                || only.is_some_and(|o| o != id)
                || hidden.iter().any(|h| h == id)
                || mixes.iter().any(|m| m["id"] == id)
            {
                continue;
            }
            let at = copy["at"].as_u64().unwrap_or(u64::MAX);
            let at = usize::try_from(at).unwrap_or(usize::MAX).min(mixes.len());
            mixes.insert(at, copy["mix"].clone());
            changed = true;
        }
        Ok(changed)
    }

    /// A new set was asked for: mixes shown again don't join it.
    pub fn forget_shown_mixes(&self) -> Result<()> {
        let hidden = self.hidden_mix_ids()?;
        let mut copies = self.mix_copies()?;
        copies.retain(|c| hidden.iter().any(|h| c["mix"]["id"] == h.as_str()));
        self.keep_mix_copies(&copies)
    }

    /// Forget every copy of a hidden mix (its songs came from a history now gone).
    pub fn forget_mix_copies(&self) -> Result<()> {
        self.set_recs_state(HIDDEN_COPIES_KEY, None)
    }

    /// A mix hidden from its day's set, or shown again. Only a day's mixes can be hidden
    /// (IDs starting "mix-"); hiding one takes it out of the kept set and keeps a copy
    /// (the set's, else `mix`, as the word carried it), which showing it again puts back.
    pub fn apply_mix_hide(
        &self,
        mix_id: &str,
        hidden: bool,
        mix: &Value,
        hlc: &str,
        device_id: &str,
    ) -> Result<bool> {
        if !mix_id.starts_with("mix-")
            || !self.mark_mix(format!("hide:{mix_id}"), hlc, device_id)?
        {
            return Ok(false);
        }
        let mut list = self.hidden_mix_ids()?;
        list.retain(|h| h != mix_id);
        if hidden {
            list.push(mix_id.to_owned());
        }
        self.set_recs_state(HIDDEN_MIXES_KEY, Some(&json!(list).to_string()))?;
        let mut set = self.mix_json(MIX_SET_KEY)?;
        if !hidden {
            if let Some(set) = &mut set
                && self.put_back_shown_mixes(set, Some(mix_id))?
            {
                self.set_recs_state(MIX_SET_KEY, Some(&set.to_string()))?;
            }
            return Ok(true);
        }
        let mut copy = (mix["id"] == mix_id && mix["songs"].is_array())
            .then(|| json!({ "at": KEPT_COPIES, "mix": mix }));
        if let Some(set) = &mut set
            && let Some(mixes) = set["mixes"].as_array_mut()
            && let Some(at) = mixes.iter().position(|m| m["id"] == mix_id)
        {
            copy = Some(json!({ "at": at, "mix": mixes.remove(at) }));
            self.set_recs_state(MIX_SET_KEY, Some(&set.to_string()))?;
        }
        if let Some(copy) = copy {
            let mut copies = self.mix_copies()?;
            copies.retain(|c| c["mix"]["id"] != mix_id);
            copies.push(copy);
            let over = copies.len().saturating_sub(KEPT_COPIES);
            copies.drain(..over);
            self.keep_mix_copies(&copies)?;
        }
        Ok(true)
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::InEvent;
    use crate::test_support::store_with_source;

    fn event(n: u32, kind: &str, payload: Value) -> InEvent {
        InEvent {
            id: format!("e{n}"),
            device_id: "other".into(),
            kind: kind.into(),
            hlc: format!("{n:013}-00000"),
            version: 0,
            payload,
            created_utc_ms: i64::from(n),
        }
    }

    fn ids(s: &Store, key: &str) -> Vec<String> {
        let v = s.mix_json(key).unwrap().unwrap_or_default();
        v.as_array()
            .into_iter()
            .flatten()
            .filter_map(|m| m.as_str().or(m["id"].as_str()).map(str::to_owned))
            .collect()
    }

    #[test]
    fn a_hidden_mix_is_listed_and_goes_back_where_it_was() {
        let (s, _) = store_with_source();
        let mix = |id: &str| json!({ "id": id, "songs": [] });
        let set = |ids: &[&str]| {
            json!({ "day": 7, "mixes": ids.iter().map(|i| mix(i)).collect::<Vec<_>>() })
        };
        let keep = |v: Value| {
            s.set_recs_state(MIX_SET_KEY, Some(&v.to_string())).unwrap();
        };
        let kept = || s.mix_json(MIX_SET_KEY).unwrap().unwrap();
        let hide = |n: u32, id: &str, hidden: bool, copy: Value| {
            let hlc = format!("{n:013}-00000");
            s.apply_mix_hide(id, hidden, &copy, &hlc, "other").unwrap()
        };
        let listed = || -> Vec<String> {
            s.hidden_mixes_of_the_day()
                .unwrap()
                .iter()
                .filter_map(|m| m["id"].as_str().map(str::to_owned))
                .collect()
        };
        keep(set(&["mix-7-a", "mix-7-b"]));
        assert!(hide(1, "mix-7-a", true, Value::Null));
        // Hidden on another device before this set held it: the word carries it.
        assert!(hide(2, "mix-7-c", true, mix("mix-7-c")));
        // Another day's isn't listed.
        assert!(hide(3, "mix-6-a", true, mix("mix-6-a")));
        assert_eq!(listed(), ["mix-7-c", "mix-7-a"]);
        assert_eq!(kept(), set(&["mix-7-b"]));

        assert!(hide(4, "mix-7-a", false, Value::Null));
        assert_eq!(kept(), set(&["mix-7-a", "mix-7-b"]));
        assert_eq!(listed(), ["mix-7-c"]);

        // A server's set built while it was hidden gets it back, until a new set is
        // asked for.
        let mut from_server = set(&["mix-7-b"]);
        assert!(s.put_back_shown_mixes(&mut from_server, None).unwrap());
        assert_eq!(from_server, set(&["mix-7-a", "mix-7-b"]));
        s.forget_shown_mixes().unwrap();
        let mut from_server = set(&["mix-7-b"]);
        assert!(!s.put_back_shown_mixes(&mut from_server, None).unwrap());
        assert_eq!(listed(), ["mix-7-c"]);
        s.forget_mix_copies().unwrap();
        assert!(listed().is_empty());
    }

    #[test]
    fn pins_and_hides_from_other_devices_follow_the_latest_word() {
        let (s, _) = store_with_source();
        let mix = |id: &str, title: &str| json!({ "id": id, "title": title, "songs": [] });
        s.set_recs_state(
            MIX_SET_KEY,
            Some(&json!({ "day": 1, "mixes": [mix("mix-a", "A"), mix("mix-b", "B")] }).to_string()),
        )
        .unwrap();
        let pin = |n: u32, id: &str, pinned: bool, title: &str| {
            event(
                n,
                "mixPin",
                json!({ "mixId": id, "pinned": pinned, "mix": mix(id, title) }),
            )
        };
        let applied = s
            .apply_remote(&[
                pin(2, "mix-a", true, "A"),
                pin(3, "mood-calm", true, "Calm"),
                event(4, "mixHide", json!({ "mixId": "mix-b", "hidden": true })),
            ])
            .unwrap();
        assert!(applied.mixes);
        assert_eq!(ids(&s, PINNED_MIXES_KEY), ["mood-calm", "mix-a"]);
        assert_eq!(ids(&s, HIDDEN_MIXES_KEY), ["mix-b"]);
        assert_eq!(
            s.mix_json(MIX_SET_KEY).unwrap().unwrap()["mixes"],
            json!([mix("mix-a", "A")])
        );

        // An older word changes nothing; a newer copy keeps its place.
        let applied = s.apply_remote(&[pin(1, "mix-a", false, "A")]).unwrap();
        assert!(!applied.mixes);
        s.apply_remote(&[pin(5, "mix-a", true, "Renamed")]).unwrap();
        assert_eq!(ids(&s, PINNED_MIXES_KEY), ["mood-calm", "mix-a"]);
        assert_eq!(
            s.mix_json(PINNED_MIXES_KEY).unwrap().unwrap()[1]["title"],
            "Renamed"
        );

        // Unpinned and shown again; a broken pin is skipped.
        s.apply_remote(&[
            pin(6, "mix-a", false, "A"),
            event(7, "mixHide", json!({ "mixId": "mix-b", "hidden": false })),
            event(
                8,
                "mixPin",
                json!({ "mixId": "mix-c", "pinned": true, "mix": 3 }),
            ),
        ])
        .unwrap();
        assert_eq!(ids(&s, PINNED_MIXES_KEY), ["mood-calm"]);
        assert!(ids(&s, HIDDEN_MIXES_KEY).is_empty());
        assert!(s.mix_pin_marked("mix-a").unwrap());
        assert!(!s.mix_pin_marked("mix-c").unwrap());
    }
}
