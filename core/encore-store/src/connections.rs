//! The addresses this app contacted, with counts (board 19, item 3: "What this app
//! connects to"), so the claim that it talks only to the listener's servers can be checked.
//! One small database for the device, kept apart from the registry so writing to it never
//! waits on anything else. It holds an address (scheme, host and port: never a path or a
//! query, which can carry tokens), the profile that was open, the day and a count.

use std::path::Path;
use std::sync::Mutex;

use rusqlite::{Connection, params};

use crate::Result;

const DAY_MS: i64 = 86_400_000;
/// Days listed, today included.
pub const CONNECTION_DAYS: i64 = 7;

/// One address and how often it was contacted.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct ContactRow {
    pub address: String,
    pub count: i64,
    pub last_utc_ms: i64,
}

#[derive(Debug)]
pub struct ConnectionLog {
    conn: Mutex<Connection>,
}

impl ConnectionLog {
    pub fn open(path: &Path) -> Result<ConnectionLog> {
        let conn = Connection::open(path)?;
        conn.pragma_update(None, "journal_mode", "WAL")?;
        conn.pragma_update(None, "synchronous", "NORMAL")?;
        conn.busy_timeout(std::time::Duration::from_secs(2))?;
        conn.execute_batch(
            "CREATE TABLE IF NOT EXISTS connections (
                 profile     TEXT    NOT NULL,
                 address     TEXT    NOT NULL,
                 day         INTEGER NOT NULL,
                 count       INTEGER NOT NULL,
                 last_utc_ms INTEGER NOT NULL,
                 PRIMARY KEY (profile, address, day)
             )",
        )?;
        Ok(ConnectionLog {
            conn: Mutex::new(conn),
        })
    }

    fn conn(&self) -> std::sync::MutexGuard<'_, Connection> {
        // Each write is one statement, so a poisoned lock is still usable.
        self.conn.lock().unwrap_or_else(|p| p.into_inner())
    }

    /// Count one contact of `address` by `profile` ("" with none open).
    pub fn record(&self, profile: &str, address: &str, now_utc_ms: i64) -> Result<()> {
        self.conn()
            .prepare_cached(
                "INSERT INTO connections (profile, address, day, count, last_utc_ms)
                 VALUES (?1, ?2, ?3, 1, ?4)
                 ON CONFLICT (profile, address, day) DO UPDATE SET
                     count = count + 1, last_utc_ms = excluded.last_utc_ms",
            )?
            .execute(params![
                profile,
                address,
                now_utc_ms.div_euclid(DAY_MS),
                now_utc_ms
            ])?;
        Ok(())
    }

    /// The last seven days' addresses for `profile`, with those contacted while no
    /// profile was open (checking an address, signing in), most contacted first. Older
    /// days are deleted.
    pub fn list(&self, profile: &str, now_utc_ms: i64) -> Result<Vec<ContactRow>> {
        let from = now_utc_ms.div_euclid(DAY_MS) - (CONNECTION_DAYS - 1);
        let c = self.conn();
        c.execute("DELETE FROM connections WHERE day < ?1", [from])?;
        let mut st = c.prepare(
            "SELECT address, sum(count), max(last_utc_ms) FROM connections
             WHERE profile IN (?1, '') GROUP BY address
             ORDER BY sum(count) DESC, address",
        )?;
        let rows = st.query_map([profile], |r| {
            Ok(ContactRow {
                address: r.get(0)?,
                count: r.get(1)?,
                last_utc_ms: r.get(2)?,
            })
        })?;
        Ok(rows.collect::<rusqlite::Result<_>>()?)
    }

    /// A profile removed from this device takes its list with it.
    pub fn forget(&self, profile: &str) -> Result<()> {
        self.conn()
            .execute("DELETE FROM connections WHERE profile = ?1", [profile])?;
        Ok(())
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn contacts_are_counted_by_profile_for_seven_days() {
        let file =
            std::env::temp_dir().join(format!("encore-connections-{}.sqlite", std::process::id()));
        let _ = std::fs::remove_file(&file);
        let log = ConnectionLog::open(&file).unwrap();
        let now = 100 * DAY_MS;
        log.record("a", "http://music:8096", now - 8 * DAY_MS)
            .unwrap();
        log.record("a", "http://music:8096", now - DAY_MS).unwrap();
        log.record("a", "http://music:8096", now).unwrap();
        log.record("", "https://plex.tv", now).unwrap();
        log.record("b", "http://other:1", now).unwrap();
        let list = log.list("a", now).unwrap();
        assert_eq!(
            list.iter()
                .map(|r| (r.address.as_str(), r.count))
                .collect::<Vec<_>>(),
            [("http://music:8096", 2), ("https://plex.tv", 1)]
        );
        assert_eq!(list[0].last_utc_ms, now);
        log.forget("a").unwrap();
        assert_eq!(log.list("a", now).unwrap().len(), 1);
        drop(log);
        for suffix in ["", "-wal", "-shm"] {
            let _ = std::fs::remove_file(format!("{}{suffix}", file.display()));
        }
    }
}
