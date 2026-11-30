//! Remove from Library (boards 06 and 13; ADR core-0033): songs a profile took out of its
//! library. The media server and its files are never touched: the song is left out of this
//! profile's lists, search, smart picks and widgets, on every device of the profile, until
//! it is restored. Kept by song key, so it survives a resync, a move and another server.

use rusqlite::params;

use crate::{Result, Store};

/// One removal or restore, as it is kept and synced.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct RemovedRow {
    pub song_key: String,
    pub title: String,
    pub artist: String,
    pub album: Option<String>,
    /// False once restored.
    pub removed: bool,
    pub at_utc_ms: i64,
    pub hlc: String,
    pub device_id: String,
}

impl Store {
    /// Keep a decision if it is newer than the one held (by clock, then device). Call
    /// `refresh_removed` after the last one. Returns whether it was kept.
    pub fn put_removed(&self, row: &RemovedRow) -> Result<bool> {
        let n = self.conn.execute(
            "INSERT INTO removed_songs
                 (song_key, title, artist, album, removed, at_utc_ms, hlc, device_id)
             VALUES (?1, ?2, ?3, ?4, ?5, ?6, ?7, ?8)
             ON CONFLICT (song_key) DO UPDATE SET title = excluded.title,
                 artist = excluded.artist, album = excluded.album, removed = excluded.removed,
                 at_utc_ms = excluded.at_utc_ms, hlc = excluded.hlc,
                 device_id = excluded.device_id
             WHERE (excluded.hlc, excluded.device_id) > (removed_songs.hlc,
                 removed_songs.device_id)",
            params![
                row.song_key,
                row.title,
                row.artist,
                row.album,
                row.removed,
                row.at_utc_ms,
                row.hlc,
                row.device_id
            ],
        )?;
        Ok(n > 0)
    }

    /// Mark the library's songs from the decisions held. Called after every sync and
    /// change.
    pub fn refresh_removed(&self) -> Result<()> {
        self.conn.execute(
            "UPDATE tracks SET removed = 0 WHERE removed = 1
               AND song_key NOT IN (SELECT song_key FROM removed_songs WHERE removed = 1)",
            [],
        )?;
        self.conn.execute(
            "UPDATE tracks SET removed = 1 WHERE removed = 0
               AND song_key IN (SELECT song_key FROM removed_songs WHERE removed = 1)",
            [],
        )?;
        self.read_removed()
    }

    /// Read whether any song is marked (on opening).
    pub(crate) fn read_removed(&self) -> Result<()> {
        let any: bool = self.conn.query_row(
            "SELECT EXISTS (SELECT 1 FROM tracks WHERE removed = 1)",
            [],
            |r| r.get(0),
        )?;
        self.any_removed.set(any);
        Ok(())
    }

    /// The songs removed now, the latest first.
    pub fn removed_songs(&self) -> Result<Vec<RemovedRow>> {
        let mut st = self.conn.prepare(
            "SELECT song_key, title, artist, album, removed, at_utc_ms, hlc, device_id
             FROM removed_songs WHERE removed = 1 ORDER BY at_utc_ms DESC, title, song_key",
        )?;
        let rows = st.query_map([], |r| {
            Ok(RemovedRow {
                song_key: r.get(0)?,
                title: r.get(1)?,
                artist: r.get(2)?,
                album: r.get(3)?,
                removed: r.get(4)?,
                at_utc_ms: r.get(5)?,
                hlc: r.get(6)?,
                device_id: r.get(7)?,
            })
        })?;
        Ok(rows.collect::<rusqlite::Result<_>>()?)
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::mirror::tests::sample_delta;
    use crate::test_support::store_with_source;
    use crate::{AlbumSort, Page, TrackSort};

    const ALL: Page = Page {
        offset: 0,
        limit: 100,
    };

    #[test]
    fn removed_songs_leave_every_list_until_restored() {
        let (store, src) = store_with_source();
        store.apply_delta(src, &sample_delta()).unwrap();
        let songs = store.tracks(TrackSort::Title, ALL).unwrap();
        let row = |key: &str, removed: bool, hlc: &str| RemovedRow {
            song_key: key.into(),
            title: "t".into(),
            artist: "a".into(),
            album: None,
            removed,
            at_utc_ms: 1,
            hlc: hlc.into(),
            device_id: "d".into(),
        };
        for s in &songs {
            assert!(store.put_removed(&row(&s.song_key, true, "2")).unwrap());
        }
        // An older decision changes nothing.
        assert!(
            !store
                .put_removed(&row(&songs[0].song_key, false, "1"))
                .unwrap()
        );
        store.refresh_removed().unwrap();
        assert!(store.tracks(TrackSort::Title, ALL).unwrap().is_empty());
        assert!(store.albums(AlbumSort::Title, ALL).unwrap().is_empty());
        assert!(store.artists(ALL).unwrap().is_empty());
        assert!(store.genres().unwrap().is_empty());
        assert!(store.recs_songs().unwrap().is_empty());
        assert_eq!(store.removed_songs().unwrap().len(), 3);
        // A resync keeps them out.
        store.apply_delta(src, &sample_delta()).unwrap();
        assert!(store.tracks(TrackSort::Title, ALL).unwrap().is_empty());
        store
            .put_removed(&row(&songs[0].song_key, false, "3"))
            .unwrap();
        store.refresh_removed().unwrap();
        assert_eq!(store.tracks(TrackSort::Title, ALL).unwrap().len(), 1);
        assert_eq!(
            store.albums(AlbumSort::Title, ALL).unwrap()[0].track_count,
            1
        );
        assert_eq!(store.artists(ALL).unwrap().len(), 1);
    }
}
