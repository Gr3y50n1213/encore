//! The server's SQLite database: profiles, devices, token hashes and the synced
//! event log. Versioned migrations through `PRAGMA user_version`, as in the core.
//!
//! Tokens are stored only as SHA-256 hashes, so a copy of the database can't be
//! used to sign in. Looking a token up by its hash also means no comparison of the
//! token itself can leak timing.

use std::path::{Path, PathBuf};
use std::sync::Mutex;

use rusqlite::{Connection, OptionalExtension, params};
use serde::{Deserialize, Serialize};
use sha2::{Digest, Sha256};

/// Every migration, oldest first. Append only.
const MIGRATIONS: &[&str] = &[V1, V2, V3, V4, V5, V6];

/// The event log's identity (ADR core-0037): one row per start of the server, with the
/// highest sequence number the log held as it began. A database restored from any backup,
/// or set up anew, lacks the later rows, or holds less than a device saw during one.
const V6: &str = r#"
CREATE TABLE log_runs (
    n                INTEGER PRIMARY KEY AUTOINCREMENT,
    id               TEXT    NOT NULL UNIQUE,
    after_seq        INTEGER NOT NULL,
    started_utc_ms   INTEGER NOT NULL
);
"#;

/// The highest sequence number the event log ever held.
fn highest_seq(c: &Connection) -> Result<i64> {
    c.query_row(
        "SELECT coalesce((SELECT seq FROM sqlite_sequence WHERE name = 'events'), 0)",
        [],
        |r| r.get(0),
    )
}

/// The year recap's archive (plan section 5: "Recap data by year"; ADR core-0028): one
/// document per profile and year, exactly as the engine wrote it, whether it is locked,
/// when it was built and the newest play event it saw (late plays build it again).
const V5: &str = r#"
CREATE TABLE recap_archive (
    profile_id      INTEGER NOT NULL REFERENCES profiles(id) ON DELETE CASCADE,
    year            INTEGER NOT NULL,
    document        TEXT    NOT NULL,
    locked          INTEGER NOT NULL,
    built_utc_ms    INTEGER NOT NULL,
    events_seen     INTEGER NOT NULL,
    PRIMARY KEY (profile_id, year)
);
"#;

/// A row of `events`, in the column order the queries below ask for.
fn event_row(r: &rusqlite::Row<'_>) -> Result<Event> {
    let payload: String = r.get(5)?;
    Ok(Event {
        id: r.get(0)?,
        device_id: r.get(1)?,
        kind: r.get(2)?,
        hlc: r.get(3)?,
        version: r.get(4)?,
        payload: serde_json::from_str(&payload).unwrap_or(serde_json::Value::Null),
        created_utc_ms: r.get(6)?,
    })
}

/// A kept recap.
#[derive(Debug, Clone, PartialEq, Eq)]
pub(crate) struct RecapRow {
    pub document: String,
    pub locked: bool,
    pub built_utc_ms: i64,
    pub events_seen: i64,
}

/// Online lyrics (ADR core-0027): LRCLIB's answers by song (a hash of the title, artist,
/// album and length), shared by every profile, each kept until `expires_utc_ms`. About
/// songs, not people: nothing says who asked.
const V4: &str = r#"
CREATE TABLE lyrics_cache (
    key             TEXT    PRIMARY KEY,
    reply_json      TEXT    NOT NULL,
    fetched_utc_ms  INTEGER NOT NULL,
    expires_utc_ms  INTEGER NOT NULL
);
CREATE INDEX lyrics_cache_expires ON lyrics_cache (expires_utc_ms);
"#;

/// Shared sound analysis (Phase 10, docs/adr/core-0019): one row per song per media server,
/// made by whichever device analysed it first (`sound.rs`), and short claims so two devices
/// don't work on the same song at once. About songs, not people.
const V3: &str = r#"
CREATE TABLE sounds (
    media_server_id TEXT    NOT NULL,
    song_key        TEXT    NOT NULL,
    version         INTEGER NOT NULL,
    row_json        TEXT    NOT NULL,
    updated_utc_ms  INTEGER NOT NULL,
    PRIMARY KEY (media_server_id, song_key)
);
CREATE TABLE sound_claims (
    media_server_id TEXT    NOT NULL,
    song_key        TEXT    NOT NULL,
    device_id       TEXT    NOT NULL,
    until_utc_ms    INTEGER NOT NULL,
    PRIMARY KEY (media_server_id, song_key)
);
"#;

/// Smart picks on the server (Phase 5; docs/adr/core-0013): the song list a
/// device sends (the server has no media-server token of its own), today's mix
/// set, and per-profile state (when the history was last cleared).
const V2: &str = r#"
CREATE TABLE catalogs (
    profile_id      INTEGER PRIMARY KEY REFERENCES profiles(id) ON DELETE CASCADE,
    hash            TEXT    NOT NULL,
    songs           TEXT    NOT NULL,
    updated_utc_ms  INTEGER NOT NULL
);
CREATE TABLE mix_sets (
    profile_id      INTEGER PRIMARY KEY REFERENCES profiles(id) ON DELETE CASCADE,
    set_json        TEXT    NOT NULL
);
CREATE TABLE profile_state (
    profile_id      INTEGER NOT NULL REFERENCES profiles(id) ON DELETE CASCADE,
    key             TEXT    NOT NULL,
    value           TEXT    NOT NULL,
    PRIMARY KEY (profile_id, key)
);
"#;

const V1: &str = r#"
-- One row per media-server account: a profile is (media server, user ID), plan
-- section 5. The user name is shown on the admin page only.
CREATE TABLE profiles (
    id               INTEGER PRIMARY KEY,
    media_server_id  TEXT    NOT NULL,
    media_user_id    TEXT    NOT NULL,
    user_name        TEXT    NOT NULL,
    created_utc_ms   INTEGER NOT NULL,
    UNIQUE (media_server_id, media_user_id)
);
-- A device signed in to a profile. `client_device_id` is the app's own stable ID.
CREATE TABLE devices (
    id               TEXT    PRIMARY KEY,
    profile_id       INTEGER NOT NULL REFERENCES profiles(id) ON DELETE CASCADE,
    client_device_id TEXT    NOT NULL,
    name             TEXT    NOT NULL,
    platform         TEXT    NOT NULL,
    created_utc_ms   INTEGER NOT NULL,
    last_seen_utc_ms INTEGER NOT NULL,
    revoked_utc_ms   INTEGER,
    UNIQUE (profile_id, client_device_id)
);
CREATE TABLE access_tokens (
    hash             TEXT    PRIMARY KEY,
    device_id        TEXT    NOT NULL REFERENCES devices(id) ON DELETE CASCADE,
    expires_utc_ms   INTEGER NOT NULL
);
-- Refresh tokens rotate: each is used once. A used one coming back means it was
-- copied, so the device is revoked (stolen-token detection), except a retry: the
-- same token again while its replacement is still unused (the app lost the reply,
-- say, or crashed before saving the new token), within RETRY_WINDOW_MS.
CREATE TABLE refresh_tokens (
    hash             TEXT    PRIMARY KEY,
    device_id        TEXT    NOT NULL REFERENCES devices(id) ON DELETE CASCADE,
    expires_utc_ms   INTEGER NOT NULL,
    used_utc_ms      INTEGER,
    replaced_by      TEXT
);
-- The synced event log. `seq` is the pull cursor. An event is unique per profile
-- by its ULID; a newer `version` of the same event (a play that has since ended)
-- replaces it and gets a new `seq`, so devices that already pulled it see the end.
CREATE TABLE events (
    seq              INTEGER PRIMARY KEY AUTOINCREMENT,
    profile_id       INTEGER NOT NULL REFERENCES profiles(id) ON DELETE CASCADE,
    id               TEXT    NOT NULL,
    device_id        TEXT    NOT NULL,
    kind             TEXT    NOT NULL,
    hlc              TEXT    NOT NULL,
    version          INTEGER NOT NULL,
    payload          TEXT    NOT NULL,
    created_utc_ms   INTEGER NOT NULL,
    received_utc_ms  INTEGER NOT NULL,
    UNIQUE (profile_id, id)
);
CREATE INDEX events_by_profile ON events (profile_id, seq);
"#;

pub(crate) type Result<T> = std::result::Result<T, rusqlite::Error>;

/// When the profile's listening history was last cleared (UTC ms), in profile_state.
pub(crate) const CLEARED_KEY: &str = "clearedBeforeUtcMs";
/// The profile's learned ranker and what it was trained from (`encore_recs::learn::Trained` as
/// JSON; docs/adr/core-0020), in profile_state. Cleared with the listening history.
pub(crate) const RANKER_KEY: &str = "trainedRanker";

/// How long the same refresh token may be retried while its replacement is unused.
/// A week: a phone that lost a reply may be away from the server for days, and must
/// not find itself signed out when it returns. A replacement that a retry supersedes
/// counts as used from then on, so whoever still holds it gets the device revoked.
pub(crate) const RETRY_WINDOW_MS: i64 = 7 * 24 * 60 * 60 * 1000;

/// A refresh token's device, expiry, use, the device's revocation, profile, app
/// device ID and platform.
type RefreshRow = (String, i64, Option<i64>, Option<i64>, i64, String, String);

/// Lower-case hex SHA-256 of a token.
pub(crate) fn hash(token: &str) -> String {
    Sha256::digest(token.as_bytes())
        .iter()
        .map(|b| format!("{b:02x}"))
        .collect()
}

/// A new random token: a prefix and 32 random bytes in hex.
pub(crate) fn new_token(prefix: &str) -> String {
    let mut bytes = [0u8; 32];
    getrandom::fill(&mut bytes).expect("the operating system's random source");
    let hex: String = bytes.iter().map(|b| format!("{b:02x}")).collect();
    format!("{prefix}{hex}")
}

/// A new device ID: a ULID from the time and 80 random bits.
fn new_device_id(now: i64) -> String {
    let mut r = [0u8; 16];
    getrandom::fill(&mut r).expect("the operating system's random source");
    ulid::Ulid::from_parts(now.max(0) as u64, u128::from_le_bytes(r)).to_string()
}

/// A token pair as handed to a device.
#[derive(Clone, PartialEq, Eq)]
pub(crate) struct Tokens {
    pub access: String,
    pub access_expires_utc_ms: i64,
    pub refresh: String,
}

impl std::fmt::Debug for Tokens {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        f.debug_struct("Tokens")
            .field("access_expires_utc_ms", &self.access_expires_utc_ms)
            .finish_non_exhaustive()
    }
}

/// The device an access token belongs to.
#[derive(Debug, Clone, PartialEq, Eq)]
pub(crate) struct Authed {
    pub profile_id: i64,
    pub device_id: String,
    pub client_device_id: String,
    /// As the device declared it at its last sign-in.
    pub platform: String,
}

#[derive(Debug)]
pub(crate) enum Refreshed {
    Ok {
        tokens: Tokens,
        authed: Authed,
    },
    /// Unknown, expired, or its device revoked.
    Invalid,
    /// Used before: the device has now been revoked.
    Reused,
}

#[derive(Debug, Clone, Serialize, PartialEq, Eq)]
pub struct DeviceRow {
    pub id: String,
    pub name: String,
    pub platform: String,
    pub created_utc_ms: i64,
    pub last_seen_utc_ms: i64,
    pub revoked: bool,
}

/// One event as devices push and pull it.
#[derive(Debug, Clone, Serialize, Deserialize, PartialEq)]
pub struct Event {
    pub id: String,
    /// The device that wrote it (the app's own device ID). Ignored on push: the
    /// server uses the signed-in device's.
    #[serde(default)]
    pub device_id: String,
    pub kind: String,
    pub hlc: String,
    /// Grows when the same event changes (a play that ended). 0 for most.
    #[serde(default)]
    pub version: i64,
    pub payload: serde_json::Value,
    pub created_utc_ms: i64,
}

#[derive(Debug, Clone, Copy, Serialize, PartialEq, Eq)]
pub struct Status {
    pub profiles: i64,
    pub devices: i64,
    pub events: i64,
}

#[derive(Debug)]
pub(crate) struct Db {
    conn: Mutex<Connection>,
}

fn migrate(conn: &mut Connection) -> Result<()> {
    let current: u32 = conn.query_row("PRAGMA user_version", [], |r| r.get(0))?;
    if current as usize > MIGRATIONS.len() {
        return Err(rusqlite::Error::InvalidParameterName(format!(
            "this database is from a newer server (schema {current}); this one knows {}",
            MIGRATIONS.len()
        )));
    }
    for (i, m) in MIGRATIONS.iter().enumerate().skip(current as usize) {
        let tx = conn.transaction()?;
        tx.execute_batch(m)?;
        tx.pragma_update(None, "user_version", (i + 1) as u32)?;
        tx.commit()?;
    }
    Ok(())
}

/// What every copy made before an upgrade is called: the database's name, this, the
/// schema it holds and `.sqlite`.
const COPY_MARK: &str = ".before-upgrade-v";

/// Where the copy of the database at `path` as schema `version` goes: beside it.
fn upgrade_copy_path(path: &Path, version: u32) -> PathBuf {
    let stem = path.file_stem().unwrap_or_default().to_string_lossy();
    path.with_file_name(format!("{stem}{COPY_MARK}{version}.sqlite"))
}

/// Copies a database an older server made, before it is upgraded (an older server refuses
/// an upgraded one, so this is the way back). A new or current database is left alone. The
/// copy is made under another name first, so one cut short never passes for a whole one.
fn copy_before_upgrade(conn: &Connection, path: &Path) -> Result<Option<PathBuf>> {
    let current: u32 = conn.query_row("PRAGMA user_version", [], |r| r.get(0))?;
    if current == 0 || current as usize >= MIGRATIONS.len() {
        return Ok(None);
    }
    let dest = upgrade_copy_path(path, current);
    let part = dest.with_extension("part");
    let failed = |e: String| {
        rusqlite::Error::InvalidParameterName(format!(
            "can't copy the database to {} before upgrading it, so it is left as it was: {e}",
            dest.display()
        ))
    };
    match std::fs::remove_file(&part) {
        Err(e) if e.kind() != std::io::ErrorKind::NotFound => return Err(failed(e.to_string())),
        _ => {}
    }
    copy_into(conn, &part).map_err(|e| failed(e.to_string()))?;
    std::fs::rename(&part, &dest).map_err(|e| failed(e.to_string()))?;
    Ok(Some(dest))
}

/// Removes the copies earlier upgrades left, once `keep` has done its job: one is kept.
fn remove_older_copies(path: &Path, keep: &Path) {
    for version in 1..MIGRATIONS.len() as u32 {
        let copy = upgrade_copy_path(path, version);
        if copy != keep {
            // Not there, or not removable: nothing depends on it.
            let _ = std::fs::remove_file(copy);
        }
    }
}

/// SQLite's online backup of `conn` into the file at `dest`.
fn copy_into(conn: &Connection, dest: &Path) -> Result<()> {
    let mut out = Connection::open(dest)?;
    let backup = rusqlite::backup::Backup::new(conn, &mut out)?;
    backup.run_to_completion(256, std::time::Duration::from_millis(0), None)
}

impl Db {
    pub(crate) fn open(path: &Path) -> Result<Db> {
        let mut conn = Connection::open(path)?;
        conn.pragma_update(None, "journal_mode", "WAL")?;
        conn.pragma_update(None, "synchronous", "NORMAL")?;
        conn.pragma_update(None, "foreign_keys", "ON")?;
        conn.busy_timeout(std::time::Duration::from_secs(5))?;
        let copy = copy_before_upgrade(&conn, path)?;
        if let Some(copy) = &copy {
            eprintln!(
                "encore-server: upgrading the database; a copy of it as it was is in {}",
                copy.display()
            );
        }
        migrate(&mut conn)?;
        if let Some(copy) = &copy {
            remove_older_copies(path, copy);
        }
        Ok(Db {
            conn: Mutex::new(conn),
        })
    }

    #[cfg(test)]
    pub(crate) fn open_in_memory() -> Db {
        let mut conn = Connection::open_in_memory().unwrap();
        conn.pragma_update(None, "foreign_keys", "ON").unwrap();
        migrate(&mut conn).unwrap();
        Db {
            conn: Mutex::new(conn),
        }
    }

    fn conn(&self) -> std::sync::MutexGuard<'_, Connection> {
        // A panic while holding the lock leaves SQLite consistent (each write is
        // one transaction), so a poisoned lock is still usable.
        self.conn.lock().unwrap_or_else(|p| p.into_inner())
    }

    /// The profile for a media-server account, made on first sign-in.
    pub(crate) fn upsert_profile(
        &self,
        server_id: &str,
        user_id: &str,
        user_name: &str,
        now: i64,
    ) -> Result<i64> {
        let c = self.conn();
        c.execute(
            "INSERT INTO profiles (media_server_id, media_user_id, user_name, created_utc_ms)
             VALUES (?1, ?2, ?3, ?4)
             ON CONFLICT (media_server_id, media_user_id) DO UPDATE SET user_name = excluded.user_name",
            params![server_id, user_id, user_name, now],
        )?;
        c.query_row(
            "SELECT id FROM profiles WHERE media_server_id = ?1 AND media_user_id = ?2",
            params![server_id, user_id],
            |r| r.get(0),
        )
    }

    /// Sign a device in (again): its row is made or un-revoked, its old tokens go,
    /// and it gets a new pair.
    pub(crate) fn sign_in_device(
        &self,
        profile_id: i64,
        client_device_id: &str,
        name: &str,
        platform: &str,
        now: i64,
        ttl: (i64, i64),
    ) -> Result<(String, Tokens)> {
        let mut c = self.conn();
        let tx = c.transaction()?;
        let existing: Option<String> = tx
            .query_row(
                "SELECT id FROM devices WHERE profile_id = ?1 AND client_device_id = ?2",
                params![profile_id, client_device_id],
                |r| r.get(0),
            )
            .optional()?;
        let id = match existing {
            Some(id) => {
                tx.execute(
                    "UPDATE devices SET name = ?2, platform = ?3, last_seen_utc_ms = ?4,
                         revoked_utc_ms = NULL WHERE id = ?1",
                    params![id, name, platform, now],
                )?;
                tx.execute("DELETE FROM access_tokens WHERE device_id = ?1", [&id])?;
                tx.execute("DELETE FROM refresh_tokens WHERE device_id = ?1", [&id])?;
                id
            }
            None => {
                let id = new_device_id(now);
                tx.execute(
                    "INSERT INTO devices (id, profile_id, client_device_id, name, platform,
                         created_utc_ms, last_seen_utc_ms)
                     VALUES (?1, ?2, ?3, ?4, ?5, ?6, ?6)",
                    params![id, profile_id, client_device_id, name, platform, now],
                )?;
                id
            }
        };
        let tokens = issue(&tx, &id, now, ttl)?;
        tx.commit()?;
        Ok((id, tokens))
    }

    /// The device an access token belongs to, if it is valid now.
    pub(crate) fn authed(&self, access_token: &str, now: i64) -> Result<Option<Authed>> {
        let c = self.conn();
        let found = c
            .query_row(
                "SELECT d.profile_id, d.id, d.client_device_id, d.platform, d.last_seen_utc_ms
                 FROM access_tokens t JOIN devices d ON d.id = t.device_id
                 WHERE t.hash = ?1 AND t.expires_utc_ms > ?2 AND d.revoked_utc_ms IS NULL",
                params![hash(access_token), now],
                |r| {
                    Ok((
                        Authed {
                            profile_id: r.get(0)?,
                            device_id: r.get(1)?,
                            client_device_id: r.get(2)?,
                            platform: r.get(3)?,
                        },
                        r.get::<_, i64>(4)?,
                    ))
                },
            )
            .optional()?;
        let Some((authed, last_seen)) = found else {
            return Ok(None);
        };
        // "Last seen" to the minute is enough, and spares a write per request.
        if now - last_seen > 60_000 {
            c.execute(
                "UPDATE devices SET last_seen_utc_ms = ?2 WHERE id = ?1",
                params![authed.device_id, now],
            )?;
        }
        Ok(Some(authed))
    }

    /// Swap a refresh token for a new pair.
    pub(crate) fn refresh(
        &self,
        refresh_token: &str,
        now: i64,
        ttl: (i64, i64),
    ) -> Result<Refreshed> {
        let mut c = self.conn();
        let tx = c.transaction()?;
        let found: Option<RefreshRow> = tx
            .query_row(
                "SELECT t.device_id, t.expires_utc_ms, t.used_utc_ms, d.revoked_utc_ms,
                        d.profile_id, d.client_device_id, d.platform
                 FROM refresh_tokens t JOIN devices d ON d.id = t.device_id WHERE t.hash = ?1",
                [hash(refresh_token)],
                |r| {
                    Ok((
                        r.get(0)?,
                        r.get(1)?,
                        r.get(2)?,
                        r.get(3)?,
                        r.get(4)?,
                        r.get(5)?,
                        r.get(6)?,
                    ))
                },
            )
            .optional()?;
        let Some((device, expires, used, revoked, profile_id, client_device_id, platform)) = found
        else {
            return Ok(Refreshed::Invalid);
        };
        if let Some(used_at) = used {
            // A retry: its replacement was never used, and it's soon after.
            let replacement_unused: bool = tx.query_row(
                "SELECT count(*) > 0 FROM refresh_tokens r JOIN refresh_tokens o ON o.replaced_by = r.hash
                 WHERE o.hash = ?1 AND r.used_utc_ms IS NULL",
                [hash(refresh_token)],
                |r| r.get(0),
            )?;
            if !(replacement_unused && now - used_at <= RETRY_WINDOW_MS && revoked.is_none()) {
                revoke(&tx, &device, now)?;
                tx.commit()?;
                return Ok(Refreshed::Reused);
            }
            // The replacement that never arrived is spent: anyone presenting it later
            // is told apart from the device that retried.
            tx.execute(
                "UPDATE refresh_tokens SET used_utc_ms = ?2
                 WHERE hash = (SELECT replaced_by FROM refresh_tokens WHERE hash = ?1)",
                params![hash(refresh_token), now],
            )?;
        }
        if revoked.is_some() || expires <= now {
            return Ok(Refreshed::Invalid);
        }
        // Old access tokens of this device stop working with the new pair.
        tx.execute("DELETE FROM access_tokens WHERE device_id = ?1", [&device])?;
        let tokens = issue(&tx, &device, now, ttl)?;
        tx.execute(
            "UPDATE refresh_tokens SET used_utc_ms = coalesce(used_utc_ms, ?2), replaced_by = ?3
             WHERE hash = ?1",
            params![hash(refresh_token), now, hash(&tokens.refresh)],
        )?;
        tx.commit()?;
        Ok(Refreshed::Ok {
            tokens,
            authed: Authed {
                profile_id,
                device_id: device,
                client_device_id,
                platform,
            },
        })
    }

    /// Whether a signed-in device is still signed in (not revoked, profile kept):
    /// checked again after a long-poll wait.
    pub(crate) fn authed_device_exists(&self, a: &Authed) -> Result<bool> {
        self.conn().query_row(
            "SELECT count(*) > 0 FROM devices WHERE id = ?1 AND revoked_utc_ms IS NULL",
            [&a.device_id],
            |r| r.get(0),
        )
    }

    pub(crate) fn devices(&self, profile_id: i64) -> Result<Vec<DeviceRow>> {
        let c = self.conn();
        let mut st = c.prepare(
            "SELECT id, name, platform, created_utc_ms, last_seen_utc_ms, revoked_utc_ms IS NOT NULL
             FROM devices WHERE profile_id = ?1 ORDER BY created_utc_ms, id",
        )?;
        st.query_map([profile_id], |r| {
            Ok(DeviceRow {
                id: r.get(0)?,
                name: r.get(1)?,
                platform: r.get(2)?,
                created_utc_ms: r.get(3)?,
                last_seen_utc_ms: r.get(4)?,
                revoked: r.get(5)?,
            })
        })?
        .collect()
    }

    /// When a live link opens or closes: the device was seen now.
    pub(crate) fn touch_device(&self, device_id: &str, now: i64) -> Result<()> {
        self.conn().execute(
            "UPDATE devices SET last_seen_utc_ms = max(last_seen_utc_ms, ?2) WHERE id = ?1",
            params![device_id, now],
        )?;
        Ok(())
    }

    /// Rename one of the profile's devices. False when it isn't the profile's.
    pub(crate) fn rename_device(
        &self,
        profile_id: i64,
        device_id: &str,
        name: &str,
    ) -> Result<bool> {
        let n = self.conn().execute(
            "UPDATE devices SET name = ?3 WHERE id = ?1 AND profile_id = ?2 AND revoked_utc_ms IS NULL",
            params![device_id, profile_id, name],
        )?;
        Ok(n > 0)
    }

    /// Revoke one of the profile's devices. False when it isn't the profile's.
    pub(crate) fn revoke_device(&self, profile_id: i64, device_id: &str, now: i64) -> Result<bool> {
        let mut c = self.conn();
        let tx = c.transaction()?;
        let mine: bool = tx.query_row(
            "SELECT count(*) > 0 FROM devices WHERE id = ?1 AND profile_id = ?2",
            params![device_id, profile_id],
            |r| r.get(0),
        )?;
        if mine {
            revoke(&tx, device_id, now)?;
        }
        tx.commit()?;
        Ok(mine)
    }

    /// Set a value in profile_state.
    pub(crate) fn set_profile_value(&self, profile_id: i64, key: &str, value: &str) -> Result<()> {
        self.conn().execute(
            "INSERT INTO profile_state (profile_id, key, value) VALUES (?1, ?2, ?3)
             ON CONFLICT (profile_id, key) DO UPDATE SET value = excluded.value",
            params![profile_id, key, value],
        )?;
        Ok(())
    }

    /// The other profiles of this one's media server whose `key` is "1", oldest first;
    /// none unless this profile's is too.
    pub(crate) fn household_others(&self, profile_id: i64, key: &str) -> Result<Vec<i64>> {
        let c = self.conn();
        let mut st = c.prepare(
            "SELECT p.id FROM profiles me
             JOIN profile_state mine ON mine.profile_id = me.id AND mine.key = ?2
                 AND mine.value = '1'
             JOIN profiles p ON p.media_server_id = me.media_server_id AND p.id <> me.id
             JOIN profile_state s ON s.profile_id = p.id AND s.key = ?2 AND s.value = '1'
             WHERE me.id = ?1 ORDER BY p.id",
        )?;
        st.query_map(params![profile_id, key], |r| r.get(0))?
            .collect()
    }

    /// The profiles with this value set.
    pub(crate) fn profiles_with(&self, key: &str) -> Result<Vec<i64>> {
        let c = self.conn();
        let mut st = c.prepare("SELECT profile_id FROM profile_state WHERE key = ?1 ORDER BY 1")?;
        st.query_map([key], |r| r.get(0))?.collect()
    }

    /// The newest play event the profile has (its `seq`; 0 for none): a recap that saw
    /// less is built again in the final run.
    pub(crate) fn play_watermark(&self, profile_id: i64) -> Result<i64> {
        self.conn().query_row(
            "SELECT coalesce(max(seq), 0) FROM events WHERE profile_id = ?1 AND kind = 'play'",
            [profile_id],
            |r| r.get(0),
        )
    }

    pub(crate) fn recap(&self, profile_id: i64, year: i32) -> Result<Option<RecapRow>> {
        self.conn()
            .query_row(
                "SELECT document, locked, built_utc_ms, events_seen FROM recap_archive
                 WHERE profile_id = ?1 AND year = ?2",
                params![profile_id, year],
                |r| {
                    Ok(RecapRow {
                        document: r.get(0)?,
                        locked: r.get(1)?,
                        built_utc_ms: r.get(2)?,
                        events_seen: r.get(3)?,
                    })
                },
            )
            .optional()
    }

    /// The profile's events of one kind, oldest first.
    pub(crate) fn events_of(&self, profile_id: i64, kind: &str) -> Result<Vec<Event>> {
        let c = self.conn();
        let mut st = c.prepare(
            "SELECT id, device_id, kind, hlc, version, payload, created_utc_ms
             FROM events WHERE profile_id = ?1 AND kind = ?2 ORDER BY seq",
        )?;
        st.query_map(params![profile_id, kind], event_row)?
            .collect()
    }

    /// Delete past recaps: the kept documents up to `year` go.
    pub(crate) fn delete_recaps_through(&self, profile_id: i64, year: i32) -> Result<()> {
        self.conn().execute(
            "DELETE FROM recap_archive WHERE profile_id = ?1 AND year <= ?2",
            params![profile_id, year],
        )?;
        Ok(())
    }

    /// Every kept year's document, oldest first.
    pub(crate) fn recaps(&self, profile_id: i64) -> Result<Vec<(i32, String)>> {
        let c = self.conn();
        let mut st = c.prepare(
            "SELECT year, document FROM recap_archive WHERE profile_id = ?1 ORDER BY year",
        )?;
        st.query_map([profile_id], |r| Ok((r.get(0)?, r.get(1)?)))?
            .collect()
    }

    /// Keep a year's document; a locked one is never replaced.
    pub(crate) fn put_recap(
        &self,
        profile_id: i64,
        year: i32,
        document: &str,
        locked: bool,
        built_utc_ms: i64,
        events_seen: i64,
    ) -> Result<()> {
        self.conn().execute(
            "INSERT INTO recap_archive (profile_id, year, document, locked, built_utc_ms, events_seen)
             VALUES (?1, ?2, ?3, ?4, ?5, ?6)
             ON CONFLICT (profile_id, year) DO UPDATE SET document = excluded.document,
                 locked = excluded.locked, built_utc_ms = excluded.built_utc_ms,
                 events_seen = excluded.events_seen
             WHERE recap_archive.locked = 0",
            params![profile_id, year, document, locked, built_utc_ms, events_seen],
        )?;
        Ok(())
    }

    /// A kept LRCLIB answer for this song, while it is fresh.
    pub(crate) fn cached_lyrics(&self, key: &str, now: i64) -> Result<Option<String>> {
        self.conn()
            .query_row(
                "SELECT reply_json FROM lyrics_cache WHERE key = ?1 AND expires_utc_ms > ?2",
                params![key, now],
                |r| r.get(0),
            )
            .optional()
    }

    /// Keep an LRCLIB answer; answers past their time go.
    pub(crate) fn put_lyrics(&self, key: &str, json: &str, now: i64, expires: i64) -> Result<()> {
        let c = self.conn();
        c.execute(
            "INSERT INTO lyrics_cache (key, reply_json, fetched_utc_ms, expires_utc_ms)
             VALUES (?1, ?2, ?3, ?4)
             ON CONFLICT (key) DO UPDATE SET reply_json = excluded.reply_json,
                 fetched_utc_ms = excluded.fetched_utc_ms, expires_utc_ms = excluded.expires_utc_ms",
            params![key, json, now, expires],
        )?;
        c.execute("DELETE FROM lyrics_cache WHERE expires_utc_ms <= ?1", [now])?;
        Ok(())
    }

    /// Whether this app install was signed out of the profile (revoked). It can't sign
    /// itself in again: a lost phone still holds a media-server token, so signing in
    /// again would undo the revocation. Forgetting the device (`forget_device`) allows it.
    pub(crate) fn is_revoked(&self, profile_id: i64, client_device_id: &str) -> Result<bool> {
        Ok(self
            .conn()
            .query_row(
                "SELECT revoked_utc_ms IS NOT NULL FROM devices
                 WHERE profile_id = ?1 AND client_device_id = ?2",
                params![profile_id, client_device_id],
                |r| r.get(0),
            )
            .optional()?
            .unwrap_or(false))
    }

    /// Remove a signed-out device's record, so that install may sign in again. Only a
    /// revoked device of this profile (`profile_id` None: any profile, for the server's
    /// owner). False when there is no such revoked device.
    pub(crate) fn forget_device(&self, profile_id: Option<i64>, device_id: &str) -> Result<bool> {
        let n = self.conn().execute(
            "DELETE FROM devices WHERE id = ?1 AND revoked_utc_ms IS NOT NULL
                 AND (?2 IS NULL OR profile_id = ?2)",
            params![device_id, profile_id],
        )?;
        Ok(n > 0)
    }

    /// Every device of every profile, for the server's owner (`encore-server devices`):
    /// (profile ID, the profile's user name, the device).
    pub(crate) fn all_devices(&self) -> Result<Vec<(i64, String, DeviceRow)>> {
        let c = self.conn();
        let mut st = c.prepare(
            "SELECT p.id, p.user_name, d.id, d.name, d.platform, d.created_utc_ms,
                    d.last_seen_utc_ms, d.revoked_utc_ms IS NOT NULL
             FROM devices d JOIN profiles p ON p.id = d.profile_id
             ORDER BY p.id, d.created_utc_ms, d.id",
        )?;
        st.query_map([], |r| {
            Ok((
                r.get(0)?,
                r.get(1)?,
                DeviceRow {
                    id: r.get(2)?,
                    name: r.get(3)?,
                    platform: r.get(4)?,
                    created_utc_ms: r.get(5)?,
                    last_seen_utc_ms: r.get(6)?,
                    revoked: r.get(7)?,
                },
            ))
        })?
        .collect()
    }

    /// Revoke any device, for the server's owner. False when there is no such device.
    pub(crate) fn revoke_any_device(&self, device_id: &str, now: i64) -> Result<bool> {
        let mut c = self.conn();
        let tx = c.transaction()?;
        let found: bool = tx.query_row(
            "SELECT count(*) > 0 FROM devices WHERE id = ?1",
            [device_id],
            |r| r.get(0),
        )?;
        if found {
            revoke(&tx, device_id, now)?;
        }
        tx.commit()?;
        Ok(found)
    }

    /// Board 19: delete the profile and everything synced for it, on the server.
    pub(crate) fn delete_profile(&self, profile_id: i64) -> Result<()> {
        self.conn()
            .execute("DELETE FROM profiles WHERE id = ?1", [profile_id])?;
        Ok(())
    }

    /// Store pushed events; returns the IDs now held (new, updated, or already
    /// there), so the device can mark them sent. An older or equal version of an
    /// event already held is accepted and ignored.
    pub(crate) fn push(
        &self,
        authed: &Authed,
        events: &[Event],
        now: i64,
    ) -> Result<(Vec<String>, bool)> {
        let mut c = self.conn();
        let tx = c.transaction()?;
        let mut accepted = Vec::with_capacity(events.len());
        let mut changed = false;
        let state = |tx: &rusqlite::Transaction<'_>, key: &str| -> Result<Option<i64>> {
            Ok(tx
                .query_row(
                    "SELECT value FROM profile_state WHERE profile_id = ?1 AND key = ?2",
                    params![authed.profile_id, key],
                    |r| r.get::<_, String>(0),
                )
                .optional()?
                .and_then(|v| v.parse().ok()))
        };
        let mut cleared_before = state(&tx, CLEARED_KEY)?.unwrap_or(i64::MIN);
        for e in events {
            // Clear listening history: plays before it go, and stay gone (an older
            // play pushed later is accepted and dropped, so the device stops sending).
            if e.kind == "clearHistory"
                && let Some(t) = e.payload["beforeUtcMs"].as_i64()
                && t > cleared_before
            {
                cleared_before = t;
                tx.execute(
                    "INSERT INTO profile_state (profile_id, key, value) VALUES (?1, ?2, ?3)
                     ON CONFLICT (profile_id, key) DO UPDATE SET value = excluded.value",
                    params![authed.profile_id, CLEARED_KEY, t.to_string()],
                )?;
                tx.execute(
                    "DELETE FROM events WHERE profile_id = ?1 AND kind IN ('play', 'lyricJump')
                         AND created_utc_ms < ?2",
                    params![authed.profile_id, t],
                )?;
                tx.execute(
                    "DELETE FROM mix_sets WHERE profile_id = ?1",
                    [authed.profile_id],
                )?;
                // A ranker learned from the cleared plays goes with them.
                tx.execute(
                    "DELETE FROM profile_state WHERE profile_id = ?1 AND key = ?2",
                    params![authed.profile_id, RANKER_KEY],
                )?;
            }
            // Delete sound analysis: the shared copy for this profile's media server goes as
            // well, so every device starts over. Only rows stored before the delete, so the
            // same event pushed again later never takes newer analysis with it. The rows
            // describe songs, not people, and are made again by analysing.
            if e.kind == "soundDelete"
                && let Some(t) = e.payload["beforeUtcMs"].as_i64()
            {
                tx.execute(
                    "DELETE FROM sounds WHERE updated_utc_ms < ?2 AND media_server_id =
                         (SELECT media_server_id FROM profiles WHERE id = ?1)",
                    params![authed.profile_id, t],
                )?;
                tx.execute(
                    "DELETE FROM sound_claims WHERE media_server_id =
                         (SELECT media_server_id FROM profiles WHERE id = ?1)",
                    [authed.profile_id],
                )?;
            }
            if matches!(e.kind.as_str(), "play" | "lyricJump") && e.created_utc_ms < cleared_before
            {
                accepted.push(e.id.clone());
                continue;
            }
            let held: Option<i64> = tx
                .query_row(
                    "SELECT version FROM events WHERE profile_id = ?1 AND id = ?2",
                    params![authed.profile_id, e.id],
                    |r| r.get(0),
                )
                .optional()?;
            match held {
                Some(v) if v >= e.version => {}
                held => {
                    if held.is_some() {
                        tx.execute(
                            "DELETE FROM events WHERE profile_id = ?1 AND id = ?2",
                            params![authed.profile_id, e.id],
                        )?;
                    }
                    tx.execute(
                        "INSERT INTO events (profile_id, id, device_id, kind, hlc, version, payload,
                             created_utc_ms, received_utc_ms)
                         VALUES (?1, ?2, ?3, ?4, ?5, ?6, ?7, ?8, ?9)",
                        params![
                            authed.profile_id,
                            e.id,
                            authed.client_device_id,
                            e.kind,
                            e.hlc,
                            e.version,
                            e.payload.to_string(),
                            e.created_utc_ms,
                            now
                        ],
                    )?;
                    changed = true;
                }
            }
            accepted.push(e.id.clone());
        }
        tx.commit()?;
        Ok((accepted, changed))
    }

    /// A new run of the log begins: the server is starting (not a command that only
    /// reads or copies the database, which may happen while it runs).
    pub(crate) fn begin_log_run(&self, now: i64) -> Result<()> {
        let mut bytes = [0u8; 16];
        getrandom::fill(&mut bytes).expect("the operating system's random source");
        let id: String = bytes.iter().map(|b| format!("{b:02x}")).collect();
        let c = self.conn();
        let highest = highest_seq(&c)?;
        c.execute(
            "INSERT INTO log_runs (id, after_seq, started_utc_ms) VALUES (?1, ?2, ?3)",
            params![id, highest, now],
        )?;
        Ok(())
    }

    /// The current run's ID (none before the first start) and the log's highest
    /// sequence number.
    pub(crate) fn log_position(&self) -> Result<(Option<String>, i64)> {
        let c = self.conn();
        let id = c
            .query_row("SELECT id FROM log_runs ORDER BY n DESC LIMIT 1", [], |r| {
                r.get(0)
            })
            .optional()?;
        Ok((id, highest_seq(&c)?))
    }

    /// Whether this log holds everything up to `seen` as it was during run `id`. Not so
    /// when it never had that run (an older backup, or a new database), or the run ended
    /// here before `seen` (a backup taken during it).
    pub(crate) fn log_holds(&self, id: &str, seen: i64) -> Result<bool> {
        let c = self.conn();
        // A run ended where the next one began; the current one, at the highest.
        let end: Option<Option<i64>> = c
            .query_row(
                "SELECT (SELECT after_seq FROM log_runs WHERE n > r.n ORDER BY n LIMIT 1)
                 FROM log_runs r WHERE id = ?1",
                [id],
                |r| r.get(0),
            )
            .optional()?;
        Ok(match end {
            None => false,
            Some(Some(end)) => seen <= end,
            Some(None) => seen <= highest_seq(&c)?,
        })
    }

    /// Events after `cursor` written by other devices, oldest first, at most
    /// `limit`; and the new cursor (past this device's own events too) and whether
    /// more are waiting.
    pub(crate) fn pull(
        &self,
        authed: &Authed,
        cursor: i64,
        limit: u32,
    ) -> Result<(Vec<Event>, i64, bool)> {
        let c = self.conn();
        // A cursor past anything this log ever held comes from before it was restored
        // from a backup or set up anew: start over, and the device sees it went back.
        let highest = highest_seq(&c)?;
        let cursor = if cursor > highest { 0 } else { cursor };
        let mut st = c.prepare_cached(
            "SELECT seq, id, device_id, kind, hlc, version, payload, created_utc_ms
             FROM events WHERE profile_id = ?1 AND seq > ?2 ORDER BY seq LIMIT ?3",
        )?;
        let rows: Vec<(i64, Event)> = st
            .query_map(params![authed.profile_id, cursor, limit + 1], |r| {
                let payload: String = r.get(6)?;
                Ok((
                    r.get(0)?,
                    Event {
                        id: r.get(1)?,
                        device_id: r.get(2)?,
                        kind: r.get(3)?,
                        hlc: r.get(4)?,
                        version: r.get(5)?,
                        payload: serde_json::from_str(&payload).unwrap_or(serde_json::Value::Null),
                        created_utc_ms: r.get(7)?,
                    },
                ))
            })?
            .collect::<Result<_>>()?;
        let more = rows.len() > limit as usize;
        let mut next = cursor;
        let mut out = Vec::new();
        for (seq, e) in rows.into_iter().take(limit as usize) {
            next = seq;
            if e.device_id != authed.client_device_id {
                out.push(e);
            }
        }
        Ok((out, next, more))
    }

    /// The profile's song list (smart picks): replaced whole.
    pub(crate) fn put_catalog(
        &self,
        profile_id: i64,
        hash: &str,
        songs: &str,
        now: i64,
    ) -> Result<()> {
        self.conn().execute(
            "INSERT INTO catalogs (profile_id, hash, songs, updated_utc_ms) VALUES (?1, ?2, ?3, ?4)
             ON CONFLICT (profile_id) DO UPDATE SET hash = excluded.hash, songs = excluded.songs,
                 updated_utc_ms = excluded.updated_utc_ms",
            params![profile_id, hash, songs, now],
        )?;
        Ok(())
    }

    /// (hash, songs JSON).
    pub(crate) fn catalog(&self, profile_id: i64) -> Result<Option<(String, String)>> {
        self.conn()
            .query_row(
                "SELECT hash, songs FROM catalogs WHERE profile_id = ?1",
                [profile_id],
                |r| Ok((r.get(0)?, r.get(1)?)),
            )
            .optional()
    }

    /// Every event of the profile, oldest first (what smart picks learns from).
    pub(crate) fn all_events(&self, profile_id: i64) -> Result<Vec<Event>> {
        let c = self.conn();
        let mut st = c.prepare(
            "SELECT id, device_id, kind, hlc, version, payload, created_utc_ms
             FROM events WHERE profile_id = ?1 ORDER BY seq",
        )?;
        st.query_map([profile_id], event_row)?.collect()
    }

    /// The app's own IDs (what events are written under) of the devices still signed in,
    /// leaving out those of `platforms`.
    pub(crate) fn signed_in_clients_but(
        &self,
        profile_id: i64,
        platforms: &[&str],
    ) -> Result<Vec<String>> {
        let c = self.conn();
        let mut st = c.prepare(
            "SELECT client_device_id, platform FROM devices
             WHERE profile_id = ?1 AND revoked_utc_ms IS NULL",
        )?;
        let rows = st
            .query_map(params![profile_id], |r| {
                Ok((r.get::<_, String>(0)?, r.get::<_, String>(1)?))
            })?
            .collect::<Result<Vec<_>>>()?;
        Ok(rows
            .into_iter()
            .filter(|(_, platform)| !platforms.contains(&platform.as_str()))
            .map(|(id, _)| id)
            .collect())
    }

    /// The media server this profile belongs to.
    pub(crate) fn media_server_id(&self, profile_id: i64) -> Result<String> {
        self.conn().query_row(
            "SELECT media_server_id FROM profiles WHERE id = ?1",
            [profile_id],
            |r| r.get(0),
        )
    }

    pub(crate) fn mix_set(&self, profile_id: i64) -> Result<Option<String>> {
        self.conn()
            .query_row(
                "SELECT set_json FROM mix_sets WHERE profile_id = ?1",
                [profile_id],
                |r| r.get(0),
            )
            .optional()
    }

    /// The media server a profile belongs to (what shared sound rows are scoped to).
    pub(crate) fn media_server_of(&self, profile_id: i64) -> Result<Option<String>> {
        self.conn()
            .query_row(
                "SELECT media_server_id FROM profiles WHERE id = ?1",
                [profile_id],
                |r| r.get(0),
            )
            .optional()
    }

    /// The shared sound rows held for these keys (JSON as stored).
    pub(crate) fn sounds(&self, server: &str, keys: &[String]) -> Result<Vec<String>> {
        let c = self.conn();
        let mut st = c.prepare_cached(
            "SELECT row_json FROM sounds WHERE media_server_id = ?1 AND song_key = ?2",
        )?;
        let mut out = Vec::new();
        for k in keys {
            if let Some(j) = st.query_row(params![server, k], |r| r.get(0)).optional()? {
                out.push(j);
            }
        }
        Ok(out)
    }

    /// Grant this device the keys no row is held for and no other device holds a live claim on.
    pub(crate) fn claim_sounds(
        &self,
        server: &str,
        device_id: &str,
        keys: &[String],
        now: i64,
    ) -> Result<Vec<String>> {
        let mut c = self.conn();
        let tx = c.transaction()?;
        let mut granted = Vec::new();
        for k in keys {
            let held: bool = tx
                .query_row(
                    "SELECT 1 FROM sounds WHERE media_server_id = ?1 AND song_key = ?2",
                    params![server, k],
                    |_| Ok(()),
                )
                .optional()?
                .is_some();
            if held {
                continue;
            }
            let other: Option<String> = tx
                .query_row(
                    "SELECT device_id FROM sound_claims
                     WHERE media_server_id = ?1 AND song_key = ?2 AND until_utc_ms > ?3",
                    params![server, k, now],
                    |r| r.get(0),
                )
                .optional()?;
            if other.as_deref().is_some_and(|d| d != device_id) {
                continue;
            }
            tx.execute(
                "INSERT INTO sound_claims (media_server_id, song_key, device_id, until_utc_ms)
                 VALUES (?1, ?2, ?3, ?4)
                 ON CONFLICT (media_server_id, song_key) DO UPDATE
                 SET device_id = excluded.device_id, until_utc_ms = excluded.until_utc_ms",
                params![server, k, device_id, now + crate::sound::CLAIM_MS],
            )?;
            granted.push(k.clone());
        }
        // Old claims are of no use to anyone.
        tx.execute("DELETE FROM sound_claims WHERE until_utc_ms <= ?1", [now])?;
        tx.commit()?;
        Ok(granted)
    }

    /// Keep rows a device made: a row replaces one of an older version, never a newer one.
    /// Returns how many were stored.
    pub(crate) fn put_sounds(
        &self,
        server: &str,
        rows: &[(String, u32, String)],
        now: i64,
    ) -> Result<u32> {
        let mut c = self.conn();
        let tx = c.transaction()?;
        let mut stored = 0;
        for (key, version, json) in rows {
            stored += tx.execute(
                "INSERT INTO sounds (media_server_id, song_key, version, row_json, updated_utc_ms)
                 VALUES (?1, ?2, ?3, ?4, ?5)
                 ON CONFLICT (media_server_id, song_key) DO UPDATE
                 SET version = excluded.version, row_json = excluded.row_json,
                     updated_utc_ms = excluded.updated_utc_ms
                 WHERE excluded.version > sounds.version",
                params![server, key, version, json, now],
            )? as u32;
            tx.execute(
                "DELETE FROM sound_claims WHERE media_server_id = ?1 AND song_key = ?2",
                params![server, key],
            )?;
        }
        tx.commit()?;
        Ok(stored)
    }

    /// A value in profile_state.
    pub(crate) fn profile_value(&self, profile_id: i64, key: &str) -> Result<Option<String>> {
        self.conn()
            .query_row(
                "SELECT value FROM profile_state WHERE profile_id = ?1 AND key = ?2",
                params![profile_id, key],
                |r| r.get(0),
            )
            .optional()
    }

    /// When the profile's listening history was last cleared, as stored. A job that
    /// learns from the history reads it first and writes its result only if it is
    /// unchanged ([`Db::put_unless_cleared`]).
    pub(crate) fn cleared_mark(&self, profile_id: i64) -> Result<Option<String>> {
        self.conn()
            .query_row(
                "SELECT value FROM profile_state WHERE profile_id = ?1 AND key = ?2",
                params![profile_id, CLEARED_KEY],
                |r| r.get::<_, String>(0),
            )
            .optional()
    }

    /// Store a mix set (`key` None) or a profile value built from the history, unless
    /// the history was cleared after `mark` was read: what was learned from cleared plays
    /// must not come back (security review, 27 November 2026). True when stored.
    pub(crate) fn put_unless_cleared(
        &self,
        profile_id: i64,
        key: Option<&str>,
        value: &str,
        mark: &Option<String>,
    ) -> Result<bool> {
        let c = self.conn();
        let now: Option<String> = c
            .query_row(
                "SELECT value FROM profile_state WHERE profile_id = ?1 AND key = ?2",
                params![profile_id, CLEARED_KEY],
                |r| r.get(0),
            )
            .optional()?;
        if &now != mark {
            return Ok(false);
        }
        match key {
            None => c.execute(
                "INSERT INTO mix_sets (profile_id, set_json) VALUES (?1, ?2)
                 ON CONFLICT (profile_id) DO UPDATE SET set_json = excluded.set_json",
                params![profile_id, value],
            )?,
            Some(key) => c.execute(
                "INSERT INTO profile_state (profile_id, key, value) VALUES (?1, ?2, ?3)
                 ON CONFLICT (profile_id, key) DO UPDATE SET value = excluded.value",
                params![profile_id, key, value],
            )?,
        };
        Ok(true)
    }

    /// Whether this app install is one of the profile's devices already.
    pub(crate) fn has_device(&self, profile_id: i64, client_device_id: &str) -> Result<bool> {
        Ok(self
            .conn()
            .query_row(
                "SELECT 1 FROM devices WHERE profile_id = ?1 AND client_device_id = ?2",
                params![profile_id, client_device_id],
                |_| Ok(()),
            )
            .optional()?
            .is_some())
    }

    /// Devices signed in to a profile now (not signed out).
    pub(crate) fn active_devices(&self, profile_id: i64) -> Result<i64> {
        self.conn().query_row(
            "SELECT count(*) FROM devices WHERE profile_id = ?1 AND revoked_utc_ms IS NULL",
            [profile_id],
            |r| r.get(0),
        )
    }

    /// Every profile's ID and user name, for the status page.
    pub(crate) fn profile_names(&self) -> Result<Vec<(i64, String)>> {
        let c = self.conn();
        let mut st = c.prepare("SELECT id, user_name FROM profiles ORDER BY id")?;
        st.query_map([], |r| Ok((r.get(0)?, r.get(1)?)))?.collect()
    }

    /// The profile a device belongs to.
    pub(crate) fn profile_of_device(&self, device_id: &str) -> Result<Option<i64>> {
        self.conn()
            .query_row(
                "SELECT profile_id FROM devices WHERE id = ?1",
                [device_id],
                |r| r.get(0),
            )
            .optional()
    }

    /// What the server keeps: shared sound analyses, cached lyrics, and per profile its
    /// events, song list and recaps.
    pub(crate) fn storage(&self) -> Result<(i64, i64, Vec<crate::admin::ProfileStorage>)> {
        let c = self.conn();
        let (sounds, lyrics) = c.query_row(
            "SELECT (SELECT count(*) FROM sounds), (SELECT count(*) FROM lyrics_cache)",
            [],
            |r| Ok((r.get(0)?, r.get(1)?)),
        )?;
        let mut st = c.prepare(
            "SELECT p.user_name,
                    (SELECT count(*) FROM events e WHERE e.profile_id = p.id),
                    (SELECT coalesce(sum(length(CAST(e.payload AS BLOB))), 0) FROM events e
                     WHERE e.profile_id = p.id),
                    (SELECT coalesce(sum(length(CAST(k.songs AS BLOB))), 0) FROM catalogs k
                     WHERE k.profile_id = p.id),
                    (SELECT count(*) FROM recap_archive r WHERE r.profile_id = p.id)
             FROM profiles p ORDER BY p.id",
        )?;
        let profiles = st
            .query_map([], |r| {
                Ok(crate::admin::ProfileStorage {
                    user_name: r.get(0)?,
                    events: r.get(1)?,
                    event_bytes: r.get(2)?,
                    song_list_bytes: r.get(3)?,
                    recaps: r.get(4)?,
                })
            })?
            .collect::<Result<_>>()?;
        Ok((sounds, lyrics, profiles))
    }

    pub(crate) fn status(&self) -> Result<Status> {
        self.conn().query_row(
            "SELECT (SELECT count(*) FROM profiles), (SELECT count(*) FROM devices
                 WHERE revoked_utc_ms IS NULL), (SELECT count(*) FROM events)",
            [],
            |r| {
                Ok(Status {
                    profiles: r.get(0)?,
                    devices: r.get(1)?,
                    events: r.get(2)?,
                })
            },
        )
    }

    /// A consistent copy while the server runs (SQLite's online backup).
    pub(crate) fn backup_to(&self, dest: &Path) -> Result<()> {
        copy_into(&self.conn(), dest)
    }
}

fn issue(
    tx: &rusqlite::Transaction<'_>,
    device: &str,
    now: i64,
    ttl: (i64, i64),
) -> Result<Tokens> {
    let access = new_token("eat_");
    let refresh = new_token("ert_");
    let access_expires_utc_ms = now + ttl.0;
    tx.execute(
        "INSERT INTO access_tokens (hash, device_id, expires_utc_ms) VALUES (?1, ?2, ?3)",
        params![hash(&access), device, access_expires_utc_ms],
    )?;
    tx.execute(
        "INSERT INTO refresh_tokens (hash, device_id, expires_utc_ms) VALUES (?1, ?2, ?3)",
        params![hash(&refresh), device, now + ttl.1],
    )?;
    // Used refresh tokens are kept a while to catch reuse, then pruned.
    tx.execute(
        "DELETE FROM refresh_tokens WHERE expires_utc_ms <= ?1",
        [now],
    )?;
    Ok(Tokens {
        access,
        access_expires_utc_ms,
        refresh,
    })
}

fn revoke(tx: &rusqlite::Transaction<'_>, device: &str, now: i64) -> Result<()> {
    tx.execute(
        "UPDATE devices SET revoked_utc_ms = ?2 WHERE id = ?1 AND revoked_utc_ms IS NULL",
        params![device, now],
    )?;
    tx.execute("DELETE FROM access_tokens WHERE device_id = ?1", [device])?;
    tx.execute("DELETE FROM refresh_tokens WHERE device_id = ?1", [device])?;
    Ok(())
}

#[cfg(test)]
mod tests {
    use super::*;

    const TTL: (i64, i64) = (3_600_000, 86_400_000);

    fn signed_in(db: &Db, device: &str) -> (Authed, Tokens) {
        let p = db.upsert_profile("srv", "user-1", "Sam", 0).unwrap();
        let (_, t) = db
            .sign_in_device(p, device, "Phone", "ios", 0, TTL)
            .unwrap();
        (db.authed(&t.access, 1).unwrap().unwrap(), t)
    }

    fn event(id: &str, version: i64) -> Event {
        Event {
            id: id.into(),
            device_id: String::new(),
            kind: "like".into(),
            hlc: "0000000000001-0000".into(),
            version,
            payload: serde_json::json!({"songKey": "k"}),
            created_utc_ms: 5,
        }
    }

    /// Asked for by an earlier review: a database made by the first release, holding a
    /// profile, a device, its token and events, comes forward to today's schema with all
    /// of it, and what was added since works on it.
    #[test]
    fn a_version_1_database_with_data_migrates_forward() {
        let file =
            std::env::temp_dir().join(format!("encore-server-v1-{}.sqlite", std::process::id()));
        let _ = std::fs::remove_file(&file);
        let _ = std::fs::remove_file(upgrade_copy_path(&file, 1));
        let access = "eat_from-version-1";
        {
            let c = Connection::open(&file).unwrap();
            c.execute_batch(V1).unwrap();
            c.pragma_update(None, "user_version", 1).unwrap();
            c.execute_batch(
                "INSERT INTO profiles VALUES (1, 'srv', 'user-1', 'Sam', 10);
                 INSERT INTO devices VALUES ('dev-1', 1, 'phone', 'Phone', 'ios', 10, 20, NULL);
                 INSERT INTO events (profile_id, id, device_id, kind, hlc, version, payload,
                     created_utc_ms, received_utc_ms)
                 VALUES (1, 'e1', 'dev-1', 'like', '0000000000001-0000', 0,
                         '{\"songKey\":\"k\"}', 5, 6),
                        (1, 'e2', 'dev-1', 'play', '0000000000002-0000', 1,
                         '{\"songKey\":\"k\"}', 7, 8);",
            )
            .unwrap();
            c.execute(
                "INSERT INTO access_tokens VALUES (?1, 'dev-1', 1000000)",
                [hash(access)],
            )
            .unwrap();
        }
        let db = Db::open(&file).unwrap();
        let version: u32 = db
            .conn()
            .query_row("PRAGMA user_version", [], |r| r.get(0))
            .unwrap();
        assert_eq!(version as usize, MIGRATIONS.len());
        let authed = db.authed(access, 100).unwrap().expect("still signed in");
        assert_eq!(authed.profile_id, 1);
        let events = db.all_events(1).unwrap();
        assert_eq!(
            events.iter().map(|e| e.id.as_str()).collect::<Vec<_>>(),
            ["e1", "e2"]
        );
        assert_eq!(events[0].payload["songKey"], "k");
        assert_eq!(db.play_watermark(1).unwrap(), 2);
        // The tables added since version 1.
        db.set_profile_value(1, "householdLearning", "1").unwrap();
        assert!(db.catalog(1).unwrap().is_none());
        assert!(db.recap(1, 2025).unwrap().is_none());
        let (sounds, lyrics, profiles) = db.storage().unwrap();
        assert_eq!((sounds, lyrics, profiles.len()), (0, 0, 1));
        assert_eq!(profiles[0].events, 2);
        drop(db);
        // Opening again changes nothing.
        assert_eq!(Db::open(&file).unwrap().status().unwrap().events, 2);
        for suffix in ["", "-wal", "-shm"] {
            let _ = std::fs::remove_file(format!("{}{suffix}", file.display()));
        }
    }

    #[test]
    fn tokens_are_kept_only_as_hashes() {
        let db = Db::open_in_memory();
        let (_, t) = signed_in(&db, "d1");
        assert!(t.access.starts_with("eat_") && t.access.len() == 68);
        assert_ne!(t.access, t.refresh);
        let c = db.conn();
        let stored: Vec<String> = c
            .prepare("SELECT hash FROM access_tokens UNION ALL SELECT hash FROM refresh_tokens")
            .unwrap()
            .query_map([], |r| r.get(0))
            .unwrap()
            .collect::<Result<_>>()
            .unwrap();
        assert_eq!(stored.len(), 2);
        assert!(
            stored
                .iter()
                .all(|h| h.len() == 64 && *h != t.access && *h != t.refresh)
        );
    }

    #[test]
    fn an_access_token_expires_and_refresh_rotates_once() {
        let db = Db::open_in_memory();
        let (_, t) = signed_in(&db, "d1");
        assert!(
            db.authed(&t.access, TTL.0 + 1).unwrap().is_none(),
            "expired"
        );
        assert!(db.authed("eat_nope", 1).unwrap().is_none());

        let Refreshed::Ok { tokens: t2, .. } = db.refresh(&t.refresh, 10, TTL).unwrap() else {
            panic!("refresh")
        };
        assert!(
            db.authed(&t.access, 11).unwrap().is_none(),
            "the old access token stops"
        );
        assert!(db.authed(&t2.access, 11).unwrap().is_some());

        // The same token again, its replacement unused: a retry (the app lost the
        // reply), so a new pair, and the unused replacement is spent.
        let Refreshed::Ok { tokens: t3, .. } = db.refresh(&t.refresh, 12, TTL).unwrap() else {
            panic!("a retry")
        };
        let Refreshed::Ok { tokens: t4, .. } = db.refresh(&t3.refresh, 14, TTL).unwrap() else {
            panic!("refresh")
        };
        // The first token once more, now that its replacement was used: someone
        // copied it, so the device is revoked.
        assert!(matches!(
            db.refresh(&t.refresh, 15, TTL).unwrap(),
            Refreshed::Reused
        ));
        assert!(db.authed(&t4.access, 16).unwrap().is_none());
        assert!(matches!(
            db.refresh(&t4.refresh, 17, TTL).unwrap(),
            Refreshed::Invalid
        ));
        assert!(matches!(
            db.refresh(&t2.refresh, 18, TTL).unwrap(),
            Refreshed::Invalid
        ));

        // The replacement a retry spent, presented by someone: two hold this device's
        // sign-in, so it is revoked.
        let db = Db::open_in_memory();
        let (_, t) = signed_in(&db, "d1");
        let Refreshed::Ok { tokens: lost, .. } = db.refresh(&t.refresh, 10, TTL).unwrap() else {
            panic!("refresh")
        };
        db.refresh(&t.refresh, 11, TTL).unwrap();
        assert!(matches!(
            db.refresh(&lost.refresh, 12, TTL).unwrap(),
            Refreshed::Reused
        ));
        assert!(db.devices(1).unwrap()[0].revoked);

        // A phone that comes back hours later with the old token still gets in.
        let long = (TTL.0, 30 * 24 * 60 * 60 * 1000);
        let db = Db::open_in_memory();
        let p = db.upsert_profile("srv", "user-1", "Sam", 0).unwrap();
        let (_, t) = db.sign_in_device(p, "d1", "Phone", "ios", 0, long).unwrap();
        db.refresh(&t.refresh, 10, long).unwrap();
        assert!(matches!(
            db.refresh(&t.refresh, 10 + 3 * 60 * 60 * 1000, long)
                .unwrap(),
            Refreshed::Ok { .. }
        ));

        // A retry after the window is theft too.
        let long = (TTL.0, 30 * 24 * 60 * 60 * 1000);
        let db = Db::open_in_memory();
        let p = db.upsert_profile("srv", "user-1", "Sam", 0).unwrap();
        let (_, t) = db.sign_in_device(p, "d1", "Phone", "ios", 0, long).unwrap();
        db.refresh(&t.refresh, 10, long).unwrap();
        assert!(matches!(
            db.refresh(&t.refresh, 10 + RETRY_WINDOW_MS + 1, long)
                .unwrap(),
            Refreshed::Reused
        ));
        assert!(db.devices(1).unwrap()[0].revoked);
    }

    #[test]
    fn signing_in_again_un_revokes_and_replaces_tokens() {
        let db = Db::open_in_memory();
        let (a, t) = signed_in(&db, "d1");
        assert!(db.revoke_device(a.profile_id, &a.device_id, 5).unwrap());
        assert!(db.authed(&t.access, 6).unwrap().is_none());
        assert!(
            !db.revoke_device(a.profile_id + 1, &a.device_id, 5).unwrap(),
            "not yours"
        );
        let (id, t2) = db
            .sign_in_device(a.profile_id, "d1", "Phone 2", "ios", 7, TTL)
            .unwrap();
        assert_eq!(id, a.device_id, "the same device row");
        assert!(db.authed(&t2.access, 8).unwrap().is_some());
        assert_eq!(db.devices(a.profile_id).unwrap()[0].name, "Phone 2");
    }

    #[test]
    fn events_push_once_update_by_version_and_pull_from_other_devices() {
        let db = Db::open_in_memory();
        let (phone, _) = signed_in(&db, "phone");
        let (mac, _) = signed_in(&db, "mac");
        let (ids, changed) = db
            .push(&phone, &[event("e1", 0), event("e2", 0)], 1)
            .unwrap();
        assert_eq!((ids.len(), changed), (2, true));
        // Pushed again (a retry): accepted, nothing changes.
        let (ids, changed) = db.push(&phone, &[event("e1", 0)], 2).unwrap();
        assert_eq!((ids, changed), (vec!["e1".to_owned()], false));

        let (got, cursor, more) = db.pull(&mac, 0, 100).unwrap();
        assert_eq!(got.len(), 2);
        assert_eq!(got[0].device_id, "phone");
        assert!(!more);
        // The phone doesn't get its own events back, but its cursor moves past them.
        let (own, phone_cursor, _) = db.pull(&phone, 0, 100).unwrap();
        assert!(own.is_empty());
        assert_eq!(phone_cursor, cursor);

        // A newer version (the play ended) comes again after the cursor.
        db.push(&phone, &[event("e1", 3)], 3).unwrap();
        let (got, _, _) = db.pull(&mac, cursor, 100).unwrap();
        assert_eq!((got.len(), got[0].version), (1, 3));
        // A cursor from before the log was restored or made anew starts over.
        let (got, restored, _) = db.pull(&mac, cursor + 1_000, 100).unwrap();
        assert_eq!(got.len(), 2);
        assert!(restored < cursor + 1_000);
        let empty = Db::open_in_memory();
        let (someone, _) = signed_in(&empty, "mac");
        assert_eq!(
            empty.pull(&someone, 50, 100).unwrap(),
            (Vec::new(), 0, false)
        );
        // Paging.
        let (got, c1, more) = db.pull(&mac, 0, 1).unwrap();
        assert_eq!((got.len(), more), (1, true));
        assert!(c1 > 0);
    }

    #[test]
    fn profiles_never_see_each_others_events_and_delete_removes_everything() {
        let db = Db::open_in_memory();
        let (sam, _) = signed_in(&db, "ipad");
        let alex_p = db.upsert_profile("srv", "user-2", "Alex", 0).unwrap();
        let (_, t) = db
            .sign_in_device(alex_p, "ipad", "iPad", "ios", 0, TTL)
            .unwrap();
        let alex = db.authed(&t.access, 1).unwrap().unwrap();
        assert_ne!(sam.profile_id, alex.profile_id);
        db.push(&sam, &[event("sam-play", 0)], 1).unwrap();
        // Same physical device, other profile: nothing of Sam's.
        let (got, _, _) = db.pull(&alex, 0, 100).unwrap();
        assert!(got.is_empty());

        db.delete_profile(sam.profile_id).unwrap();
        let s = db.status().unwrap();
        assert_eq!((s.profiles, s.devices, s.events), (1, 1, 0));
        assert!(db.authed("anything", 1).unwrap().is_none());
    }

    #[test]
    fn a_log_restored_from_a_backup_no_longer_holds_what_devices_saw() {
        let dir = std::env::temp_dir().join(format!("encore-server-log-{}", std::process::id()));
        let _ = std::fs::remove_dir_all(&dir);
        std::fs::create_dir_all(&dir).unwrap();
        let file = dir.join("encore-server.sqlite");
        let backup = dir.join("backup.sqlite");

        let db = Db::open(&file).unwrap();
        assert_eq!(db.log_position().unwrap(), (None, 0));
        db.begin_log_run(1).unwrap();
        let (phone, _) = signed_in(&db, "phone");
        db.push(&phone, &[event("e1", 0)], 1).unwrap();
        db.backup_to(&backup).unwrap();
        let (run, at_backup) = db.log_position().unwrap();
        let run = run.unwrap();
        db.push(&phone, &[event("e2", 0)], 2).unwrap();
        let (_, seen) = db.log_position().unwrap();
        assert!(db.log_holds(&run, seen).unwrap());
        assert!(!db.log_holds(&run, seen + 1).unwrap());
        drop(db);

        // A plain restart keeps everything, however far the new run gets.
        let db = Db::open(&file).unwrap();
        db.begin_log_run(3).unwrap();
        assert!(db.log_holds(&run, seen).unwrap());
        let later = db.log_position().unwrap().0.unwrap();
        assert_ne!(later, run);
        drop(db);

        // Restored: another device pushes past the phone's cursor before it looks.
        let db = Db::open(&backup).unwrap();
        db.begin_log_run(4).unwrap();
        let (mac, _) = signed_in(&db, "mac");
        db.push(&mac, &[event("m1", 0), event("m2", 0), event("m3", 0)], 5)
            .unwrap();
        assert!(db.log_position().unwrap().1 > seen);
        assert!(!db.log_holds(&run, seen).unwrap(), "e2 is gone");
        assert!(db.log_holds(&run, at_backup).unwrap(), "nothing lost");
        assert!(!db.log_holds(&later, at_backup).unwrap(), "never had it");

        // A new database holds nothing of another's.
        let fresh = Db::open_in_memory();
        fresh.begin_log_run(6).unwrap();
        assert!(!fresh.log_holds(&run, 0).unwrap());
        drop(db);
        std::fs::remove_dir_all(&dir).unwrap();
    }

    #[test]
    fn a_backup_restores_every_row() {
        let db = Db::open_in_memory();
        let (sam, _) = signed_in(&db, "phone");
        db.push(&sam, &[event("e1", 0)], 1).unwrap();
        let dir = std::env::temp_dir().join(format!("encore-server-backup-{}", std::process::id()));
        std::fs::create_dir_all(&dir).unwrap();
        let file = dir.join("backup.sqlite");
        let _ = std::fs::remove_file(&file);
        db.backup_to(&file).unwrap();
        let restored = Db::open(&file).unwrap();
        assert_eq!(restored.status().unwrap(), db.status().unwrap());
        drop(restored);
        std::fs::remove_dir_all(&dir).unwrap();
    }

    #[test]
    fn an_older_database_is_copied_before_it_is_upgraded() {
        let dir =
            std::env::temp_dir().join(format!("encore-server-upgrade-{}", std::process::id()));
        let _ = std::fs::remove_dir_all(&dir);
        std::fs::create_dir_all(&dir).unwrap();
        let file = dir.join("encore-server.sqlite");
        let copy = dir.join("encore-server.before-upgrade-v1.sqlite");
        let version = |p: &Path| -> u32 {
            Connection::open(p)
                .unwrap()
                .query_row("PRAGMA user_version", [], |r| r.get(0))
                .unwrap()
        };
        let copies = || {
            std::fs::read_dir(&dir)
                .unwrap()
                .filter(|e| {
                    let name = e.as_ref().unwrap().file_name();
                    name.to_string_lossy().contains(COPY_MARK)
                })
                .count()
        };

        // A new database has nothing to keep.
        drop(Db::open(&file).unwrap());
        assert_eq!(copies(), 0);
        std::fs::remove_file(&file).unwrap();

        // The first release's database, with a profile in it, and what an earlier
        // upgrade and a copy cut short left behind.
        {
            let c = Connection::open(&file).unwrap();
            c.execute_batch(V1).unwrap();
            c.pragma_update(None, "user_version", 1).unwrap();
            c.execute_batch("INSERT INTO profiles VALUES (1, 'srv', 'user-1', 'Sam', 10);")
                .unwrap();
        }
        std::fs::write(dir.join("encore-server.before-upgrade-v2.sqlite"), b"older").unwrap();
        std::fs::write(
            dir.join("encore-server.before-upgrade-v1.part"),
            b"cut short",
        )
        .unwrap();
        drop(Db::open(&file).unwrap());
        assert_eq!(version(&file) as usize, MIGRATIONS.len());
        assert_eq!(version(&copy), 1);
        let name: String = Connection::open(&copy)
            .unwrap()
            .query_row("SELECT user_name FROM profiles", [], |r| r.get(0))
            .unwrap();
        assert_eq!(name, "Sam");
        assert_eq!(copies(), 1);

        // Opening the upgraded database again leaves the copy as it is.
        drop(Db::open(&file).unwrap());
        assert_eq!(version(&copy), 1);
        std::fs::remove_dir_all(&dir).unwrap();
    }

    #[test]
    fn a_database_that_cannot_be_copied_is_not_upgraded() {
        let dir = std::env::temp_dir().join(format!("encore-server-nocopy-{}", std::process::id()));
        let _ = std::fs::remove_dir_all(&dir);
        std::fs::create_dir_all(&dir).unwrap();
        let file = dir.join("encore-server.sqlite");
        {
            let c = Connection::open(&file).unwrap();
            c.execute_batch(V1).unwrap();
            c.pragma_update(None, "user_version", 1).unwrap();
        }
        // A folder where the copy would go.
        std::fs::create_dir_all(dir.join("encore-server.before-upgrade-v1.sqlite/x")).unwrap();
        assert!(Db::open(&file).is_err());
        let v: u32 = Connection::open(&file)
            .unwrap()
            .query_row("PRAGMA user_version", [], |r| r.get(0))
            .unwrap();
        assert_eq!(v, 1);
        std::fs::remove_dir_all(&dir).unwrap();
    }

    #[test]
    fn a_database_from_a_newer_server_is_refused() {
        let mut conn = Connection::open_in_memory().unwrap();
        conn.pragma_update(None, "user_version", 99).unwrap();
        assert!(migrate(&mut conn).is_err());
    }
}
