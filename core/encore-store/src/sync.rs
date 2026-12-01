//! What this device sends to the companion server, and how what other devices sent
//! is applied (plan section 5; docs/adr/core-0010-sync.md).
//!
//! - Plays are sent when they start and again once they end (version 0, then 1).
//!   Another device's play is added to the log, or replaces a version it has
//!   that hadn't ended.
//! - Lyric jumps are sent once.
//! - Edit events (likes, playlist edits, undos) are sent once. Likes merge
//!   last-writer-wins per song by (hybrid clock, device). Playlist edits name the
//!   playlist by its media-server ID; the playlist is then re-read from the
//!   media server, which is the truth for playlists.
//!
//! Guest, Private listening and Learn-from-my-listening-off write no plays, so
//! there is nothing of theirs to send.

use rusqlite::{OptionalExtension, params};
use serde_json::{Value, json};

use crate::{PlayEventRecord, Result, Store, StoreError};

/// The settings key of the pull cursor.
const CURSOR_KEY: &str = "companion.cursor";

/// The server's log run last seen (ADR core-0037), and the highest sequence number the
/// server was seen to hold during it.
const LOG_KEY: &str = "companion.log";
const SEEN_KEY: &str = "companion.seen";

/// The spans "Sync listening to my server" was off, as JSON [[from, to or null], ...].
const LISTENING_OFF_KEY: &str = "sync.listeningOff";

/// SQL: `column` is outside every span (the spans are this database's own integers).
fn outside(spans: &[(i64, Option<i64>)], column: &str) -> String {
    spans
        .iter()
        .map(|(from, to)| {
            let to = to.unwrap_or(i64::MAX);
            format!(" AND NOT ({column} >= {from} AND {column} < {to})")
        })
        .collect()
}

/// SQL for the events table: what says something about taste stays here too.
fn taste_outside(spans: &[(i64, Option<i64>)]) -> String {
    spans
        .iter()
        .map(|(from, to)| {
            let to = to.unwrap_or(i64::MAX);
            format!(
                " AND NOT (kind IN ('feedback', 'notInterested', 'resetSuggestions', 'mixPin', 'mixHide')
                   AND created_utc_ms >= {from} AND created_utc_ms < {to})"
            )
        })
        .collect()
}
/// Smart picks' learning epoch (Reset suggestions), in `recs_state`.
pub const EPOCH_KEY: &str = "epochUtcMs";
/// Plays before this were cleared (Clear listening history), in `recs_state`.
pub const CLEARED_KEY: &str = "clearedBeforeUtcMs";
/// Delete sound analysis: what was analysed before it is gone on every device.
pub const SOUNDS_CLEARED_KEY: &str = "soundsClearedBeforeUtcMs";

/// An event on its way to the server.
#[derive(Debug, Clone, PartialEq)]
pub struct OutEvent {
    pub id: String,
    pub kind: String,
    pub hlc: String,
    pub version: i64,
    pub payload: Value,
    pub created_utc_ms: i64,
}

/// An event another device wrote.
#[derive(Debug, Clone, PartialEq)]
pub struct InEvent {
    pub id: String,
    pub device_id: String,
    pub kind: String,
    pub hlc: String,
    pub version: i64,
    pub payload: Value,
    pub created_utc_ms: i64,
}

/// What applying a batch changed, so the core can refresh screens and the media
/// server.
#[derive(Debug, Clone, Default, PartialEq, Eq)]
pub struct Applied {
    /// Plays added or brought up to date.
    pub plays: u32,
    /// Songs whose like changed here, and to what.
    pub likes: Vec<(String, bool)>,
    /// Songs this device had decided differently and lost: send the winner to the
    /// media server.
    pub reassert: Vec<(String, bool)>,
    /// Local playlists to re-read from the media server.
    pub playlists: Vec<i64>,
    /// A playlist this device doesn't have yet: sync the library.
    pub new_playlists: bool,
    /// The newest clock seen, for this device's clock to observe.
    pub newest_hlc: Option<String>,
    /// Not interested, feedback or the learning epoch changed: rebuild smart picks.
    pub recs: bool,
    /// Another device cleared the listening history.
    pub history_cleared: bool,
    /// Another device deleted the sound analysis: it is gone here too.
    pub sounds_cleared: bool,
    /// Another device pinned, unpinned or hid a mix.
    pub mixes: bool,
}

/// The songs an edit event likes or unlikes, if it is one.
pub fn like_effect(kind: &str, payload: &Value) -> Option<(Vec<String>, bool)> {
    let liked = match (kind, payload["undoes"].as_str()) {
        ("like", _) => true,
        ("unlike", _) => false,
        ("undo", Some("like")) => false,
        ("undo", Some("unlike")) => true,
        _ => return None,
    };
    let keys: Vec<String> = payload["songKeys"]
        .as_array()?
        .iter()
        .filter_map(|k| k.as_str().map(str::to_owned))
        .collect();
    Some((keys, liked))
}

const PLAY_COLS: &str =
    "id, device_id, hlc, song_key, source_kind, source_item_id, title, artist, album,
     duration_ms, started_utc_ms, utc_offset_minutes, local_hour, local_weekday, listened_ms,
     end_reason, started_from, context_id, chosen_by, updated_utc_ms, signal, origin, seeks";

fn play_json(p: &PlayEventRecord) -> Value {
    json!({
        "deviceId": p.device_id, "songKey": p.song_key, "sourceKind": p.source_kind,
        "sourceItemId": p.source_item_id, "title": p.title, "artist": p.artist,
        "album": p.album, "durationMs": p.duration_ms, "startedUtcMs": p.started_utc_ms,
        "utcOffsetMinutes": p.utc_offset_minutes, "localHour": p.local_hour,
        "localWeekday": p.local_weekday, "listenedMs": p.listened_ms,
        "endReason": p.end_reason, "startedFrom": p.started_from, "contextId": p.context_id,
        "chosenBy": p.chosen_by, "updatedUtcMs": p.updated_utc_ms, "signal": p.signal,
        "origin": p.origin, "seeks": p.seeks,
    })
}

fn play_from(e: &InEvent) -> Option<PlayEventRecord> {
    let v = &e.payload;
    let s = |k: &str| v[k].as_str().map(str::to_owned);
    Some(PlayEventRecord {
        id: e.id.clone(),
        device_id: e.device_id.clone(),
        hlc: e.hlc.clone(),
        song_key: s("songKey")?,
        source_kind: s("sourceKind")?,
        source_item_id: s("sourceItemId")?,
        title: s("title")?,
        artist: s("artist")?,
        album: s("album"),
        duration_ms: v["durationMs"].as_u64()?,
        started_utc_ms: v["startedUtcMs"].as_i64()?,
        utc_offset_minutes: v["utcOffsetMinutes"].as_i64()? as i32,
        local_hour: v["localHour"].as_u64()? as u8,
        local_weekday: v["localWeekday"].as_u64()? as u8,
        listened_ms: v["listenedMs"].as_u64()?,
        end_reason: s("endReason")?,
        started_from: s("startedFrom")?,
        context_id: s("contextId"),
        chosen_by: s("chosenBy")?,
        updated_utc_ms: v["updatedUtcMs"].as_i64()?,
        signal: s("signal"),
        origin: s("origin"),
        seeks: v["seeks"].as_u64().unwrap_or(0) as u32,
    })
}

/// Whether (hlc, device) `a` is later than `b`: the clock decides, and the device
/// ID breaks a tie the same way on every device.
fn later(a: (&str, &str), b: (&str, &str)) -> bool {
    a > b
}

impl Store {
    /// What this device still has to send, oldest first: plays, then lyric jumps
    /// (so a jump never arrives before its play), then edit events.
    pub fn pending_out(&self, own_device: &str, limit: u32) -> Result<Vec<OutEvent>> {
        let mut out = Vec::new();
        let spans = self.listening_off_spans()?;
        {
            let mut st = self.conn.prepare_cached(&format!(
                "SELECT {PLAY_COLS} FROM play_events
                 WHERE device_id = ?1
                   AND synced < CASE WHEN end_reason = '{}' THEN 1 ELSE 2 END{}
                 ORDER BY hlc LIMIT ?2",
                crate::playlog::IN_PROGRESS,
                outside(&spans, "started_utc_ms")
            ))?;
            let rows = st.query_map(params![own_device, limit], crate::playlog::row)?;
            for p in rows {
                let p = p?;
                out.push(OutEvent {
                    version: i64::from(p.end_reason != crate::playlog::IN_PROGRESS),
                    payload: play_json(&p),
                    created_utc_ms: p.started_utc_ms,
                    kind: "play".into(),
                    id: p.id,
                    hlc: p.hlc,
                });
            }
        }
        let left = limit.saturating_sub(out.len() as u32);
        if left > 0 {
            let mut st = self.conn.prepare_cached(&format!(
                "SELECT id, play_event_id, hlc, line_index, line_start_ms, at_utc_ms
                 FROM lyric_jumps WHERE synced = 0 AND device_id = ?1{} ORDER BY hlc LIMIT ?2",
                outside(&spans, "at_utc_ms")
            ))?;
            let rows = st.query_map(params![own_device, left], |r| {
                Ok(OutEvent {
                    id: r.get(0)?,
                    kind: "lyricJump".into(),
                    hlc: r.get(2)?,
                    version: 0,
                    payload: json!({
                        "playId": r.get::<_, String>(1)?,
                        "lineIndex": r.get::<_, i64>(3)?,
                        "lineStartMs": r.get::<_, i64>(4)?,
                    }),
                    created_utc_ms: r.get(5)?,
                })
            })?;
            for j in rows {
                out.push(j?);
            }
        }
        let left = limit.saturating_sub(out.len() as u32);
        if left > 0 {
            let mut st = self.conn.prepare_cached(&format!(
                "SELECT id, hlc, kind, payload, created_utc_ms FROM events
                 WHERE synced = 0 AND device_id = ?1{} ORDER BY hlc LIMIT ?2",
                taste_outside(&spans)
            ))?;
            let rows = st.query_map(params![own_device, left], |r| {
                let payload: String = r.get(3)?;
                Ok(OutEvent {
                    id: r.get(0)?,
                    hlc: r.get(1)?,
                    kind: r.get(2)?,
                    version: 0,
                    payload: serde_json::from_str(&payload).unwrap_or(Value::Null),
                    created_utc_ms: r.get(4)?,
                })
            })?;
            for e in rows {
                out.push(e?);
            }
        }
        Ok(out)
    }

    /// How many things are waiting to be sent (for "Waiting to sync").
    pub fn pending_out_count(&self, own_device: &str) -> Result<u32> {
        let spans = self.listening_off_spans()?;
        Ok(self.conn.query_row(
            &format!(
                "SELECT (SELECT count(*) FROM play_events WHERE device_id = ?1
                     AND synced < CASE WHEN end_reason = '{}' THEN 1 ELSE 2 END{})
                  + (SELECT count(*) FROM lyric_jumps WHERE synced = 0 AND device_id = ?1{})
                  + (SELECT count(*) FROM events WHERE synced = 0 AND device_id = ?1
                     AND kind <> 'listeningChoices'{})",
                crate::playlog::IN_PROGRESS,
                outside(&spans, "started_utc_ms"),
                outside(&spans, "at_utc_ms"),
                taste_outside(&spans)
            ),
            [own_device],
            |r| r.get(0),
        )?)
    }

    /// The times "Sync listening to my server" was off (board 19), as (from, to); `to` is
    /// None while it still is.
    fn listening_off_spans(&self) -> Result<Vec<(i64, Option<i64>)>> {
        Ok(self
            .setting(LISTENING_OFF_KEY)?
            .and_then(|j| serde_json::from_str(&j).ok())
            .unwrap_or_default())
    }

    /// Whether listening goes to the companion now.
    pub fn syncs_listening(&self) -> Result<bool> {
        Ok(self
            .listening_off_spans()?
            .last()
            .is_none_or(|s| s.1.is_some()))
    }

    /// Turn it on or off. What was listened to while it was off is never sent, not even
    /// after it is on again, or to a server connected later.
    pub fn set_syncs_listening(&self, on: bool, now_utc_ms: i64) -> Result<()> {
        let mut spans = self.listening_off_spans()?;
        match spans.last_mut() {
            Some((_, to @ None)) if on => *to = Some(now_utc_ms),
            Some((_, None)) => return Ok(()),
            _ if !on => spans.push((now_utc_ms, None)),
            _ => return Ok(()),
        }
        let json = serde_json::to_string(&spans).map_err(|e| StoreError::Edit(e.to_string()))?;
        self.set_setting(LISTENING_OFF_KEY, &json)
    }

    /// Count everything this device made as not sent: the companion server may not
    /// have it (it was restored from a backup, set up anew, or this device connects
    /// again). A server that holds an event already ignores it.
    pub fn resend_all(&self, own_device: &str) -> Result<()> {
        self.in_transaction(|s| {
            for table in ["play_events", "lyric_jumps", "events"] {
                s.conn.execute(
                    &format!("UPDATE {table} SET synced = 0 WHERE device_id = ?1"),
                    [own_device],
                )?;
            }
            Ok(())
        })
    }

    /// The server holds these now.
    pub fn mark_sent(&self, sent: &[OutEvent]) -> Result<()> {
        self.in_transaction(|s| {
            for e in sent {
                match e.kind.as_str() {
                    "play" => s.conn.execute(
                        "UPDATE play_events SET synced = max(synced, ?2) WHERE id = ?1",
                        params![e.id, e.version + 1],
                    )?,
                    "lyricJump" => s
                        .conn
                        .execute("UPDATE lyric_jumps SET synced = 1 WHERE id = ?1", [&e.id])?,
                    _ => s
                        .conn
                        .execute("UPDATE events SET synced = 1 WHERE id = ?1", [&e.id])?,
                };
            }
            Ok(())
        })
    }

    /// The songs this device or another liked or unliked since `since_utc_ms`: a sync
    /// that began before then may have read the server's favourites before the change
    /// reached it.
    pub fn like_decisions_since(
        &self,
        since_utc_ms: i64,
    ) -> Result<std::collections::HashSet<String>> {
        let mut st = self.conn.prepare(
            "SELECT payload FROM events
             WHERE kind IN ('like', 'unlike', 'undo') AND created_utc_ms >= ?1",
        )?;
        let mut keys = std::collections::HashSet::new();
        for payload in st.query_map([since_utc_ms], |r| r.get::<_, String>(0))? {
            let v: Value = serde_json::from_str(&payload?).unwrap_or(Value::Null);
            keys.extend(
                v["songKeys"]
                    .as_array()
                    .into_iter()
                    .flatten()
                    .filter_map(|k| k.as_str().map(str::to_owned)),
            );
        }
        Ok(keys)
    }

    /// Record who last decided each song's like (called for every local like,
    /// unlike or undo of one).
    pub(crate) fn note_like_decision(
        &self,
        keys: &[String],
        liked: bool,
        hlc: &str,
        device_id: &str,
        from_here: bool,
    ) -> Result<()> {
        let mut st = self.conn.prepare_cached(
            "INSERT INTO like_clock (song_key, liked, hlc, device_id, from_here)
             VALUES (?1, ?2, ?3, ?4, ?5)
             ON CONFLICT (song_key) DO UPDATE SET liked = excluded.liked, hlc = excluded.hlc,
                 device_id = excluded.device_id, from_here = excluded.from_here",
        )?;
        for k in keys {
            st.execute(params![k, liked, hlc, device_id, from_here])?;
        }
        Ok(())
    }

    /// Apply what other devices sent. Unknown kinds are skipped (a newer app may
    /// send more), and so is anything malformed.
    pub fn apply_remote(&self, events: &[InEvent]) -> Result<Applied> {
        self.in_transaction(|s| {
            let mut a = Applied::default();
            for e in events {
                if a.newest_hlc.as_deref().is_none_or(|n| e.hlc.as_str() > n) {
                    a.newest_hlc = Some(e.hlc.clone());
                }
                match e.kind.as_str() {
                    "play" => {
                        if s.apply_play(e)? {
                            a.plays += 1;
                        }
                    }
                    "lyricJump" => s.apply_jump(e)?,
                    "libraryRemove" => {
                        let removed = e.payload["removed"].as_bool().unwrap_or(false);
                        let mut changed = false;
                        for song in e.payload["songs"].as_array().into_iter().flatten() {
                            if let Some(key) = song["key"].as_str() {
                                let text = |k: &str| song[k].as_str().unwrap_or("").to_owned();
                                changed |= s.put_removed(&crate::RemovedRow {
                                    song_key: key.to_owned(),
                                    title: text("title"),
                                    artist: text("artist"),
                                    album: song["album"].as_str().map(str::to_owned),
                                    removed,
                                    at_utc_ms: e.created_utc_ms,
                                    hlc: e.hlc.clone(),
                                    device_id: e.device_id.clone(),
                                })?;
                            }
                        }
                        if changed {
                            s.refresh_removed()?;
                            // Smart picks read the library again.
                            a.recs = true;
                        }
                    }
                    "notInterested" => {
                        let v = &e.payload;
                        if let (Some(scope), Some(value)) =
                            (v["scope"].as_str(), v["value"].as_str())
                        {
                            a.recs |= s.put_not_interested(&crate::NotInterestedRow {
                                scope: scope.to_owned(),
                                value: value.to_owned(),
                                label: v["label"].as_str().unwrap_or(value).to_owned(),
                                reason: v["reason"].as_str().unwrap_or("notMyTaste").to_owned(),
                                bucket: v["bucket"].as_u64().unwrap_or(0) as u8,
                                at_utc_ms: e.created_utc_ms,
                                hlc: e.hlc.clone(),
                                device_id: e.device_id.clone(),
                                removed: v["removed"].as_bool().unwrap_or(false),
                            })?;
                        }
                    }
                    "feedback" => {
                        let v = &e.payload;
                        if let Some(key) = v["songKey"].as_str() {
                            s.add_feedback(&crate::FeedbackRow {
                                id: e.id.clone(),
                                song_key: key.to_owned(),
                                more: v["more"].as_bool().unwrap_or(true),
                                bucket: v["bucket"].as_u64().unwrap_or(0) as u8,
                                at_utc_ms: e.created_utc_ms,
                            })?;
                            a.recs = true;
                        }
                    }
                    // A tombstone: the newest epoch wins, so no device can undo it.
                    "resetSuggestions" => {
                        if let Some(t) = e.payload["epochUtcMs"].as_i64() {
                            a.recs |= s.raise_state(EPOCH_KEY, t)?;
                        }
                    }
                    "clearHistory" => {
                        if let Some(t) = e.payload["beforeUtcMs"].as_i64()
                            && s.raise_state(CLEARED_KEY, t)?
                        {
                            s.clear_history_before(t)?;
                            a.history_cleared = true;
                            a.recs = true;
                        }
                    }
                    // Delete sound analysis (owner, 24 November 2026: "figure out what's
                    // best"): a tombstone like Clear listening history, so every device of
                    // the profile starts over and none brings the old analysis back.
                    "soundDelete" => {
                        if let Some(t) = e.payload["beforeUtcMs"].as_i64()
                            && s.raise_state(SOUNDS_CLEARED_KEY, t)?
                        {
                            s.delete_sounds()?;
                            a.sounds_cleared = true;
                            a.recs = true;
                        }
                    }
                    // Where the profile stopped in a recap story (board 41).
                    "recapProgress" => {
                        let v = &e.payload;
                        if let (Some(year), Some(card)) = (v["year"].as_i64(), v["card"].as_u64()) {
                            s.apply_recap_progress(
                                year as i32,
                                card as u32,
                                v["finished"].as_bool().unwrap_or(false),
                                &e.hlc,
                                &e.device_id,
                                e.created_utc_ms,
                            )?;
                        }
                    }
                    // A synced profile choice (Recap off, Made for you).
                    "profileChoice" => {
                        if let Some(name) = e.payload["name"].as_str() {
                            a.recs |=
                                s.apply_choice(name, &e.payload["value"], &e.hlc, &e.device_id)?;
                        }
                    }
                    // A mix pinned or unpinned, with its songs (ADR core-0036).
                    "mixPin" => {
                        let v = &e.payload;
                        if let (Some(id), Some(pinned)) =
                            (v["mixId"].as_str(), v["pinned"].as_bool())
                        {
                            a.mixes |=
                                s.apply_mix_pin(id, pinned, &v["mix"], &e.hlc, &e.device_id)?;
                        }
                    }
                    // A mix hidden from its day's set, or shown again.
                    "mixHide" => {
                        let v = &e.payload;
                        if let (Some(id), Some(hidden)) =
                            (v["mixId"].as_str(), v["hidden"].as_bool())
                        {
                            a.mixes |=
                                s.apply_mix_hide(id, hidden, &v["mix"], &e.hlc, &e.device_id)?;
                        }
                    }
                    // Delete past recaps: a tombstone, like Clear listening history.
                    "recapDelete" => {
                        if let Some(y) = e.payload["throughYear"].as_i64() {
                            a.recs |= s.delete_recaps_through(y.clamp(0, 9999) as i32)?;
                        }
                    }
                    "playlistCreate" => a.new_playlists = true,
                    k if k.starts_with("playlist") => match s.playlist_named_by(&e.payload)? {
                        Some(id) => {
                            if !a.playlists.contains(&id) {
                                a.playlists.push(id);
                            }
                        }
                        None => a.new_playlists = true,
                    },
                    _ => {
                        if let Some((keys, liked)) = like_effect(&e.kind, &e.payload) {
                            s.apply_like(e, &keys, liked, &mut a)?;
                        }
                    }
                }
            }
            Ok(a)
        })
    }

    fn apply_play(&self, e: &InEvent) -> Result<bool> {
        let Some(p) = play_from(e) else {
            return Ok(false);
        };
        // Cleared history stays cleared: an older play arriving late is dropped.
        if p.started_utc_ms < self.state_number(CLEARED_KEY)?.unwrap_or(i64::MIN) {
            return Ok(false);
        }
        let held: Option<String> = self
            .conn
            .query_row(
                "SELECT end_reason FROM play_events WHERE id = ?1",
                [&p.id],
                |r| r.get(0),
            )
            .optional()?;
        match held {
            None => {
                self.insert_play_event(&p)?;
            }
            // Only a version that ended replaces one still going.
            Some(r) if r == crate::playlog::IN_PROGRESS && p.end_reason != r => {
                self.conn.execute(
                    "UPDATE play_events SET listened_ms = ?2, end_reason = ?3, signal = ?4,
                         origin = ?5, seeks = ?6, updated_utc_ms = ?7 WHERE id = ?1",
                    params![
                        p.id,
                        p.listened_ms as i64,
                        p.end_reason,
                        p.signal,
                        p.origin,
                        p.seeks,
                        p.updated_utc_ms
                    ],
                )?;
            }
            Some(_) => return Ok(false),
        }
        self.conn
            .execute("UPDATE play_events SET synced = 2 WHERE id = ?1", [&p.id])?;
        Ok(true)
    }

    fn apply_jump(&self, e: &InEvent) -> Result<()> {
        let v = &e.payload;
        let (Some(play), Some(line), Some(start)) = (
            v["playId"].as_str(),
            v["lineIndex"].as_i64(),
            v["lineStartMs"].as_i64(),
        ) else {
            return Ok(());
        };
        self.conn.execute(
            "INSERT OR IGNORE INTO lyric_jumps (id, play_event_id, device_id, hlc, line_index,
                 line_start_ms, at_utc_ms, synced)
             SELECT ?1, ?2, ?3, ?4, ?5, ?6, ?7, 1 WHERE EXISTS (SELECT 1 FROM play_events WHERE id = ?2)",
            params![e.id, play, e.device_id, e.hlc, line, start, e.created_utc_ms],
        )?;
        Ok(())
    }

    /// The local playlist a playlist event names (media server ID and the
    /// playlist's ID there).
    fn playlist_named_by(&self, payload: &Value) -> Result<Option<i64>> {
        let (Some(server), Some(item)) =
            (payload["serverId"].as_str(), payload["playlist"].as_str())
        else {
            return Ok(None);
        };
        Ok(self
            .conn
            .query_row(
                "SELECT p.id FROM playlists p JOIN sources s ON s.id = p.source_id
                 WHERE s.server_id = ?1 AND p.source_item_id = ?2",
                params![server, item],
                |r| r.get(0),
            )
            .optional()?)
    }

    fn apply_like(&self, e: &InEvent, keys: &[String], liked: bool, a: &mut Applied) -> Result<()> {
        for k in keys {
            let held: Option<(bool, String, String, bool)> = self
                .conn
                .query_row(
                    "SELECT liked, hlc, device_id, from_here FROM like_clock WHERE song_key = ?1",
                    [k],
                    |r| Ok((r.get(0)?, r.get(1)?, r.get(2)?, r.get(3)?)),
                )
                .optional()?;
            if let Some((_, hlc, device, _)) = &held
                && !later((&e.hlc, &e.device_id), (hlc, device))
            {
                continue;
            }
            if liked {
                self.conn.execute(
                    "INSERT OR IGNORE INTO likes (song_key, liked_utc_ms) VALUES (?1, ?2)",
                    params![k, e.created_utc_ms],
                )?;
            } else {
                self.conn
                    .execute("DELETE FROM likes WHERE song_key = ?1", [k])?;
            }
            self.conn.execute(
                "UPDATE tracks SET favorite = ?2 WHERE song_key = ?1",
                params![k, liked],
            )?;
            self.note_like_decision(std::slice::from_ref(k), liked, &e.hlc, &e.device_id, false)?;
            a.likes.push((k.clone(), liked));
            if let Some((was, _, _, true)) = held
                && was != liked
            {
                a.reassert.push((k.clone(), liked));
            }
        }
        Ok(())
    }

    /// The library's songs with this key (one per album it is on).
    pub fn track_ids_for_key(&self, song_key: &str) -> Result<Vec<i64>> {
        let mut st = self
            .conn
            .prepare_cached("SELECT id FROM tracks WHERE song_key = ?1 ORDER BY id")?;
        let ids = st.query_map([song_key], |r| r.get(0))?;
        Ok(ids.collect::<rusqlite::Result<_>>()?)
    }

    /// A number kept in `recs_state`.
    pub fn state_number(&self, key: &str) -> Result<Option<i64>> {
        Ok(self.recs_state(key)?.and_then(|v| v.parse().ok()))
    }

    /// Raise a number in `recs_state` to `value` if it is higher (tombstones only
    /// move forward). Returns whether it moved.
    pub fn raise_state(&self, key: &str, value: i64) -> Result<bool> {
        if self.state_number(key)?.is_some_and(|v| v >= value) {
            return Ok(false);
        }
        self.set_recs_state(key, Some(&value.to_string()))?;
        Ok(true)
    }

    /// The pull cursor (0 before the first pull).
    pub fn sync_cursor(&self) -> Result<i64> {
        Ok(self
            .setting(CURSOR_KEY)?
            .and_then(|c| c.parse().ok())
            .unwrap_or(0))
    }

    pub fn set_sync_cursor(&self, cursor: i64) -> Result<()> {
        self.set_setting(CURSOR_KEY, &cursor.to_string())
    }

    /// The server's log run this device last saw, and how far; None before the first
    /// reply from a server that names its runs.
    pub fn sync_log(&self) -> Result<Option<(String, i64)>> {
        let Some(log) = self.setting(LOG_KEY)?.filter(|l| !l.is_empty()) else {
            return Ok(None);
        };
        let seen = self
            .setting(SEEN_KEY)?
            .and_then(|s| s.parse().ok())
            .unwrap_or(0);
        Ok(Some((log, seen)))
    }

    fn set_sync_log(&self, log: &str, seen: i64) -> Result<()> {
        self.set_setting(LOG_KEY, log)?;
        self.set_setting(SEEN_KEY, &seen.to_string())
    }

    /// A pull was taken in: the new cursor, and the run it came from (None from an older
    /// server, which leaves what was known). `restored` forgets how far the old log got.
    pub fn set_pulled(&self, cursor: i64, log: Option<&str>, restored: bool) -> Result<()> {
        if self.sync_cursor()? != cursor {
            self.set_sync_cursor(cursor)?;
        }
        let Some(log) = log else { return Ok(()) };
        let known = self.sync_log()?;
        let seen = match &known {
            Some((_, seen)) if !restored => cursor.max(*seen),
            _ => cursor,
        };
        if known != Some((log.to_owned(), seen)) {
            self.set_sync_log(log, seen)?;
        }
        Ok(())
    }

    /// The server took a push, its log then at `seq` of run `log`. Another run than the
    /// one known is left for the next pull to judge: it may be a restored log.
    pub fn note_pushed(&self, log: &str, seq: i64) -> Result<()> {
        match self.sync_log()? {
            None => self.set_sync_log(log, seq),
            Some((known, seen)) if known == log && seq > seen => self.set_sync_log(log, seq),
            Some(_) => Ok(()),
        }
    }

    /// Disconnected: the next server's log is read from its start.
    pub fn forget_sync_position(&self) -> Result<()> {
        self.set_sync_cursor(0)?;
        self.set_sync_log("", 0)
    }

    /// Keep the queue as it is now, to load (paused) when the profile opens again.
    pub fn save_queue(&self, queue_json: &str, now_utc_ms: i64) -> Result<()> {
        self.conn.execute(
            "INSERT INTO saved_queue (id, queue_json, saved_utc_ms) VALUES (1, ?1, ?2)
             ON CONFLICT (id) DO UPDATE SET queue_json = excluded.queue_json,
                 saved_utc_ms = excluded.saved_utc_ms",
            params![queue_json, now_utc_ms],
        )?;
        Ok(())
    }

    pub fn saved_queue(&self) -> Result<Option<String>> {
        Ok(self
            .conn
            .query_row("SELECT queue_json FROM saved_queue WHERE id = 1", [], |r| {
                r.get(0)
            })
            .optional()?)
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::mirror::tests::sample_delta;
    use crate::test_support::store_with_source;
    use crate::{EventRecord, LyricJumpRecord};

    /// ADR core-0037: how far the server was seen to get stays with its log run until a
    /// pull has judged a new one.
    #[test]
    fn the_position_in_the_servers_log_waits_for_a_pull_to_move_on() {
        let (store, _) = store_with_source();
        let at = |s: &Store| s.sync_log().unwrap();
        // An older server names no run.
        store.set_pulled(3, None, false).unwrap();
        assert_eq!((store.sync_cursor().unwrap(), at(&store)), (3, None));
        store.set_pulled(4, Some("a"), false).unwrap();
        store.note_pushed("a", 9).unwrap();
        assert_eq!(at(&store), Some(("a".into(), 9)));
        store.note_pushed("b", 20).unwrap();
        assert_eq!(at(&store), Some(("a".into(), 9)));
        // A restart: nothing was lost, so how far it got still counts.
        store.set_pulled(5, Some("b"), false).unwrap();
        assert_eq!(at(&store), Some(("b".into(), 9)));
        // A restore: start from what this reply held.
        store.set_pulled(2, Some("c"), true).unwrap();
        assert_eq!(store.sync_cursor().unwrap(), 2);
        assert_eq!(at(&store), Some(("c".into(), 2)));
        store.forget_sync_position().unwrap();
        assert_eq!((store.sync_cursor().unwrap(), at(&store)), (0, None));
    }

    fn play(id: &str, device: &str, hlc: &str, ended: bool) -> PlayEventRecord {
        PlayEventRecord {
            id: id.into(),
            device_id: device.into(),
            hlc: hlc.into(),
            song_key: "k1".into(),
            source_kind: "jellyfin".into(),
            source_item_id: "t1".into(),
            title: "Song".into(),
            artist: "A".into(),
            album: None,
            duration_ms: 200_000,
            started_utc_ms: 1_000,
            utc_offset_minutes: 60,
            local_hour: 9,
            local_weekday: 3,
            listened_ms: if ended { 200_000 } else { 0 },
            end_reason: if ended {
                "finished"
            } else {
                crate::playlog::IN_PROGRESS
            }
            .into(),
            started_from: "album".into(),
            context_id: None,
            chosen_by: "user".into(),
            updated_utc_ms: 1_000,
            signal: ended.then(|| "finished".into()),
            origin: None,
            seeks: 0,
        }
    }

    /// Board 19: what is listened to while "Sync listening" is off never leaves, not even
    /// once it is on again or after everything is sent anew; likes still go.
    #[test]
    fn listening_made_while_sync_is_off_stays_here() {
        let (store, _) = crate::test_support::store_with_source();
        store.set_syncs_listening(false, 500).unwrap();
        assert!(!store.syncs_listening().unwrap());
        // Started at 1,000: inside the span.
        store
            .insert_play_event(&play("p1", "phone", "1", true))
            .unwrap();
        local_event(&store, "e1", "like", json!({ "songKeys": ["k"] }), "2");
        let kinds = |store: &Store| -> Vec<String> {
            store
                .pending_out("phone", 100)
                .unwrap()
                .into_iter()
                .map(|e| e.kind)
                .collect()
        };
        assert_eq!(kinds(&store), ["like"]);
        assert_eq!(store.pending_out_count("phone").unwrap(), 1);
        store.set_syncs_listening(true, 2_000).unwrap();
        assert!(store.syncs_listening().unwrap());
        store.resend_all("phone").unwrap();
        assert_eq!(kinds(&store), ["like"]);
        let mut later = play("p2", "phone", "3", true);
        later.started_utc_ms = 3_000;
        store.insert_play_event(&later).unwrap();
        assert_eq!(kinds(&store), ["play", "like"]);
    }

    /// The race behind a like that vanished: one made while a sync was reading the
    /// server's favourites is protected from that sync's reading.
    #[test]
    fn likes_decided_during_a_sync_are_known() {
        let (store, _) = crate::test_support::store_with_source();
        local_event(&store, "e1", "like", json!({ "songKeys": ["a", "b"] }), "1");
        assert!(store.like_decisions_since(2).unwrap().is_empty());
        let since = store.like_decisions_since(1).unwrap();
        assert!(since.contains("a") && since.contains("b"));
    }

    fn incoming(o: &OutEvent, device: &str) -> InEvent {
        InEvent {
            id: o.id.clone(),
            device_id: device.into(),
            kind: o.kind.clone(),
            hlc: o.hlc.clone(),
            version: o.version,
            payload: o.payload.clone(),
            created_utc_ms: o.created_utc_ms,
        }
    }

    fn like_event(id: &str, kind: &str, keys: &[&str], hlc: &str, device: &str) -> InEvent {
        InEvent {
            id: id.into(),
            device_id: device.into(),
            kind: kind.into(),
            hlc: hlc.into(),
            version: 0,
            payload: json!({ "songKeys": keys }),
            created_utc_ms: 5,
        }
    }

    fn local_event(store: &Store, id: &str, kind: &str, payload: Value, hlc: &str) {
        store
            .insert_event(&EventRecord {
                id: id.into(),
                device_id: "phone".into(),
                hlc: hlc.into(),
                kind: kind.into(),
                payload: payload.to_string(),
                created_utc_ms: 1,
            })
            .unwrap();
    }

    #[test]
    fn a_play_is_sent_when_it_starts_and_again_when_it_ends() {
        let (store, _) = store_with_source();
        store
            .insert_play_event(&play("p1", "phone", "h1", false))
            .unwrap();
        store
            .insert_lyric_jump(&LyricJumpRecord {
                id: "j1".into(),
                play_event_id: "p1".into(),
                device_id: "phone".into(),
                hlc: "h2".into(),
                line_index: 3,
                line_start_ms: 12_000,
                at_utc_ms: 2_000,
            })
            .unwrap();
        local_event(&store, "e1", "like", json!({ "songKeys": ["k1"] }), "h3");
        let out = store.pending_out("phone", 100).unwrap();
        let kinds: Vec<&str> = out.iter().map(|e| e.kind.as_str()).collect();
        assert_eq!(
            kinds,
            ["play", "lyricJump", "like"],
            "plays first, then jumps"
        );
        assert_eq!(out[0].version, 0);
        assert_eq!(store.pending_out_count("phone").unwrap(), 3);
        store.mark_sent(&out).unwrap();
        assert!(store.pending_out("phone", 100).unwrap().is_empty());

        store
            .finish_play_event("p1", 200_000, "finished", Some("finished"), None, 9)
            .unwrap();
        let out = store.pending_out("phone", 100).unwrap();
        assert_eq!((out.len(), out[0].version), (1, 1), "sent again, ended");
        assert_eq!(out[0].payload["endReason"], "finished");
        store.mark_sent(&out).unwrap();
        assert_eq!(store.pending_out_count("phone").unwrap(), 0);
        // Another device's events are never sent from here.
        assert!(store.pending_out("mac", 100).unwrap().is_empty());
    }

    #[test]
    fn another_devices_play_joins_the_log_and_its_end_replaces_it() {
        let (phone, _) = store_with_source();
        let (mac, _) = store_with_source();
        phone
            .insert_play_event(&play("p1", "phone", "h1", false))
            .unwrap();
        let started = phone.pending_out("phone", 10).unwrap();
        assert_eq!(
            mac.apply_remote(&[incoming(&started[0], "phone")])
                .unwrap()
                .plays,
            1
        );
        assert_eq!(
            mac.play_event("p1").unwrap().unwrap().end_reason,
            crate::playlog::IN_PROGRESS
        );
        phone.mark_sent(&started).unwrap();
        phone
            .finish_play_event(
                "p1",
                150_000,
                "skipped",
                Some("skippedLate"),
                Some("swipe"),
                9,
            )
            .unwrap();
        let ended = phone.pending_out("phone", 10).unwrap();
        let a = mac.apply_remote(&[incoming(&ended[0], "phone")]).unwrap();
        assert_eq!(a.plays, 1);
        let p = mac.play_event("p1").unwrap().unwrap();
        assert_eq!(
            (p.end_reason.as_str(), p.listened_ms, p.origin.as_deref()),
            ("skipped", 150_000, Some("swipe"))
        );
        // The older version arriving late changes nothing; the Mac never sends it back.
        assert_eq!(
            mac.apply_remote(&[incoming(&started[0], "phone")])
                .unwrap()
                .plays,
            0
        );
        assert!(mac.pending_out("mac", 10).unwrap().is_empty());
    }

    #[test]
    fn likes_merge_last_writer_wins_and_the_loser_reasserts_the_winner() {
        let (store, src) = store_with_source();
        store.apply_delta(src, &sample_delta()).unwrap();
        let key: String = store
            .conn
            .query_row("SELECT song_key FROM tracks ORDER BY id LIMIT 1", [], |r| {
                r.get(0)
            })
            .unwrap();
        // This device liked it at h5.
        store.like(&key, 1).unwrap();
        local_event(
            &store,
            "mine",
            "like",
            json!({ "songKeys": [key] }),
            "0000000000005-0000",
        );
        // An older unlike from the Mac loses.
        let older = like_event("m1", "unlike", &[&key], "0000000000003-0000", "mac");
        let a = store.apply_remote(&[older]).unwrap();
        assert!(a.likes.is_empty());
        assert!(store.liked_keys().unwrap().contains(&key));
        // A later unlike from the Mac wins: unliked here, and this device sends the
        // unlike to the media server too (its own like may have reached it last).
        let newer = like_event("m2", "unlike", &[&key], "0000000000009-0000", "mac");
        let a = store.apply_remote(&[newer]).unwrap();
        assert_eq!(a.likes, vec![(key.clone(), false)]);
        assert_eq!(a.reassert, vec![(key.clone(), false)]);
        assert!(!store.liked_keys().unwrap().contains(&key));
        let fav: bool = store
            .conn
            .query_row(
                "SELECT favorite FROM tracks WHERE song_key = ?1",
                [&key],
                |r| r.get(0),
            )
            .unwrap();
        assert!(!fav);
        // A tie on the clock goes the same way everywhere: the larger device ID.
        let tie_low = like_event("a", "like", &[&key], "0000000000009-0000", "aaa");
        assert!(store.apply_remote(&[tie_low]).unwrap().likes.is_empty());
        let tie_high = like_event("z", "like", &[&key], "0000000000009-0000", "zzz");
        assert_eq!(store.apply_remote(&[tie_high]).unwrap().likes.len(), 1);
        // An undo of a like is an unlike.
        let undo = InEvent {
            payload: json!({ "undoes": "like", "songKeys": [key] }),
            ..like_event("u", "undo", &[], "0000000000010-0000", "mac")
        };
        assert_eq!(
            store.apply_remote(&[undo]).unwrap().likes,
            vec![(key, false)]
        );
    }

    #[test]
    fn playlist_events_name_the_playlist_to_re_read_and_odd_events_are_skipped() {
        let (store, src) = store_with_source();
        store.apply_delta(src, &sample_delta()).unwrap();
        let (id, item, server): (i64, String, String) = store
            .conn
            .query_row(
                "SELECT p.id, p.source_item_id, s.server_id FROM playlists p JOIN sources s ON s.id = p.source_id LIMIT 1",
                [],
                |r| Ok((r.get(0)?, r.get(1)?, r.get(2)?)),
            )
            .unwrap();
        let ev = |kind: &str, payload: Value| InEvent {
            payload,
            ..like_event("x", kind, &[], "h", "mac")
        };
        let a = store
            .apply_remote(&[
                ev(
                    "playlistAdd",
                    json!({ "serverId": server, "playlist": item }),
                ),
                ev(
                    "playlistMove",
                    json!({ "serverId": server, "playlist": item }),
                ),
                ev(
                    "playlistAdd",
                    json!({ "serverId": server, "playlist": "elsewhere" }),
                ),
                ev("somethingNew", json!({})),
                ev("play", json!({ "broken": true })),
            ])
            .unwrap();
        assert_eq!(a.playlists, vec![id]);
        assert!(a.new_playlists);
        assert_eq!(a.plays, 0);
        assert_eq!(a.newest_hlc.as_deref(), Some("h"));
    }

    #[test]
    fn the_cursor_and_the_saved_queue_are_kept() {
        let (store, _) = store_with_source();
        assert_eq!(store.sync_cursor().unwrap(), 0);
        store.set_sync_cursor(42).unwrap();
        assert_eq!(store.sync_cursor().unwrap(), 42);
        assert_eq!(store.saved_queue().unwrap(), None);
        store.save_queue("{\"a\":1}", 5).unwrap();
        store.save_queue("{\"a\":2}", 6).unwrap();
        assert_eq!(store.saved_queue().unwrap().as_deref(), Some("{\"a\":2}"));
    }
}

#[cfg(test)]
mod recs_sync_tests {
    use super::*;
    use crate::test_support::store_with_source;

    fn ev(id: &str, kind: &str, hlc: &str, device: &str, payload: Value) -> InEvent {
        InEvent {
            id: id.into(),
            device_id: device.into(),
            kind: kind.into(),
            hlc: hlc.into(),
            version: 0,
            payload,
            created_utc_ms: 100,
        }
    }

    #[test]
    fn reset_and_clear_are_tombstones_no_device_can_undo() {
        let (store, _) = store_with_source();
        let a = store
            .apply_remote(&[ev(
                "r1",
                "resetSuggestions",
                "h2",
                "mac",
                json!({ "epochUtcMs": 500 }),
            )])
            .unwrap();
        assert!(a.recs);
        // An older reset arriving later doesn't move the epoch back.
        store
            .apply_remote(&[ev(
                "r0",
                "resetSuggestions",
                "h1",
                "pad",
                json!({ "epochUtcMs": 300 }),
            )])
            .unwrap();
        assert_eq!(store.state_number(EPOCH_KEY).unwrap(), Some(500));
        // Clear: plays before it go everywhere, and a late older play is dropped.
        store
            .conn
            .execute_batch(
                "INSERT INTO play_events (id, device_id, hlc, song_key, source_kind, source_item_id,
                     title, artist, album, duration_ms, started_utc_ms, utc_offset_minutes, local_hour,
                     local_weekday, listened_ms, end_reason, started_from, context_id, chosen_by,
                     updated_utc_ms, synced)
                 VALUES ('p1', 'ipad', 'h', 'k', 'jellyfin', 't', 'S', 'A', NULL, 200000, 50, 0, 9, 2,
                     200000, 'finished', 'album', NULL, 'user', 50, 2)",
            )
            .unwrap();
        let a = store
            .apply_remote(&[ev(
                "c1",
                "clearHistory",
                "h3",
                "mac",
                json!({ "beforeUtcMs": 1000 }),
            )])
            .unwrap();
        assert!(a.history_cleared);
        assert_eq!(store.recs_plays().unwrap().len(), 0);
        let late = InEvent {
            payload: json!({ "songKey": "k", "sourceKind": "jellyfin", "sourceItemId": "t",
                "title": "S", "artist": "A", "durationMs": 200000, "startedUtcMs": 60,
                "utcOffsetMinutes": 0, "localHour": 9, "localWeekday": 2, "listenedMs": 200000,
                "endReason": "finished", "startedFrom": "album", "chosenBy": "user",
                "updatedUtcMs": 60, "seeks": 0 }),
            ..ev("p2", "play", "h4", "phone", json!({}))
        };
        assert_eq!(
            store.apply_remote(&[late]).unwrap().plays,
            0,
            "an older play stays cleared"
        );
        assert_eq!(store.recs_plays().unwrap().len(), 0);
    }

    #[test]
    fn deleting_sound_analysis_on_one_device_deletes_it_on_the_others() {
        let (store, _) = store_with_source();
        store
            .conn
            .execute_batch(
                "INSERT INTO sound_profiles (song_key, version, state, analysed_utc_ms)
                 VALUES ('k1', 1, 'ok', 10), ('k2', 1, 'unavailable', 20)",
            )
            .unwrap();
        let delete =
            |hlc: &str, at: i64| ev(hlc, "soundDelete", hlc, "mac", json!({ "beforeUtcMs": at }));
        let a = store.apply_remote(&[delete("s1", 1000)]).unwrap();
        assert!(a.sounds_cleared);
        assert_eq!(store.delete_sounds().unwrap(), 0, "nothing was left");
        // The same delete pulled again, or an older one, does nothing more.
        assert!(
            !store
                .apply_remote(&[delete("s2", 900)])
                .unwrap()
                .sounds_cleared
        );
    }

    #[test]
    fn not_interested_on_two_devices_offline_ends_the_same_everywhere() {
        let (phone, _) = store_with_source();
        let (mac, _) = store_with_source();
        let add = |hlc: &str, device: &str, removed: bool| {
            ev(
                hlc,
                "notInterested",
                hlc,
                device,
                json!({ "scope": "artist", "value": "Ember Cove",
                "label": "Ember Cove", "reason": "notMyTaste", "bucket": 3, "removed": removed }),
            )
        };
        // Offline: the phone adds it at h5, the Mac removes it at h7.
        let phone_add = add("h5", "phone", false);
        let mac_remove = add("h7", "mac", true);
        phone
            .apply_remote(std::slice::from_ref(&phone_add))
            .unwrap();
        mac.apply_remote(std::slice::from_ref(&mac_remove)).unwrap();
        // Online: each gets the other's.
        phone.apply_remote(&[mac_remove]).unwrap();
        mac.apply_remote(&[phone_add]).unwrap();
        for s in [&phone, &mac] {
            let rows = s.not_interested_rows().unwrap();
            assert_eq!(rows.len(), 1);
            assert!(rows[0].removed, "the later removal wins on both");
        }
    }
}
