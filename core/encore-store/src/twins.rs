//! Several media servers in one profile (ADR core-0031): the same song, album or artist on
//! two servers is listed once. The earlier-added server's row is the listed one; a later
//! server's copy is marked as standing behind it (`twin_of`) and stays in the mirror, so its
//! server's playlists keep it, it can play when the listed one can't, and it comes forward
//! the moment the listed one goes. The device's own files keep their own rule
//! (`drop_device_twins`, ADR core-0024).

use encore_sources::song_key::DURATION_TOLERANCE_SECONDS;
use rusqlite::params;

use crate::{Result, Store, TrackRow};

/// One copy of a song, for choosing which to play.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct SongCopy {
    pub track_id: i64,
    pub source_id: i64,
    pub source_item_id: String,
    pub container: Option<String>,
    pub bitrate: Option<u32>,
    /// The copy the library lists.
    pub listed: bool,
}

impl Store {
    /// Whether any song, album or artist stands behind another's.
    pub fn merges_servers(&self) -> bool {
        self.merged.get()
    }

    /// Read whether anything is marked (on opening).
    pub(crate) fn read_merged(&self) -> Result<()> {
        let any: bool = self.conn.query_row(
            "SELECT EXISTS (SELECT 1 FROM tracks WHERE twin_of IS NOT NULL)
                 OR EXISTS (SELECT 1 FROM albums WHERE twin_of IS NOT NULL)
                 OR EXISTS (SELECT 1 FROM artists WHERE twin_of IS NOT NULL)",
            [],
            |r| r.get(0),
        )?;
        self.merged.set(any);
        Ok(())
    }

    /// Work out again what stands behind what, over every server in the order they were
    /// added. Called after every sync and when a source goes. With one server nothing is
    /// marked.
    pub fn refresh_twins(&self) -> Result<()> {
        {
            let s = self;
            for table in ["tracks", "albums", "artists"] {
                s.conn.execute(
                    &format!("UPDATE {table} SET twin_of = NULL WHERE twin_of IS NOT NULL"),
                    [],
                )?;
            }
            let servers: Vec<i64> = {
                let mut st = s.conn.prepare(
                    "SELECT id FROM sources WHERE kind <> 'local' ORDER BY created_utc_ms, id",
                )?;
                st.query_map([], |r| r.get(0))?
                    .collect::<rusqlite::Result<_>>()?
            };
            for (n, &source) in servers.iter().enumerate().skip(1) {
                // IDs are this database's own integers.
                let earlier = servers[..n]
                    .iter()
                    .map(i64::to_string)
                    .collect::<Vec<_>>()
                    .join(",");
                // The same key first (an index lookup), then the same artist and title
                // with lengths within the key's tolerance.
                s.conn.execute(
                    &format!(
                        "UPDATE tracks SET twin_of = (
                             SELECT o.id FROM tracks o WHERE o.song_key = tracks.song_key
                               AND o.source_id IN ({earlier}) AND o.twin_of IS NULL
                             ORDER BY o.id LIMIT 1)
                         WHERE source_id = ?1"
                    ),
                    [source],
                )?;
                s.conn.execute(
                    &format!(
                        "UPDATE tracks SET twin_of = (
                             SELECT o.id FROM tracks o
                             WHERE o.song_key >= substr(tracks.song_key, 1, 36)
                               AND o.song_key < substr(tracks.song_key, 1, 36) || '~'
                               AND abs(CAST(substr(o.song_key, 37) AS INTEGER)
                                       - CAST(substr(tracks.song_key, 37) AS INTEGER)) <= ?2
                               AND o.source_id IN ({earlier}) AND o.twin_of IS NULL
                             ORDER BY o.id LIMIT 1)
                         WHERE source_id = ?1 AND twin_of IS NULL
                           AND substr(song_key, 1, 3) = 't1:'"
                    ),
                    params![source, DURATION_TOLERANCE_SECONDS as i64],
                )?;
                s.conn.execute(
                    &format!(
                        "UPDATE albums SET twin_of = (
                             SELECT o.id FROM albums o
                             WHERE o.artist_display = albums.artist_display COLLATE NOCASE
                               AND o.sort_title = albums.sort_title COLLATE NOCASE
                               AND o.source_id IN ({earlier}) AND o.twin_of IS NULL
                             ORDER BY o.id LIMIT 1)
                         WHERE source_id = ?1"
                    ),
                    [source],
                )?;
                s.conn.execute(
                    &format!(
                        "UPDATE artists SET twin_of = (
                             SELECT o.id FROM artists o
                             WHERE o.sort_name = artists.sort_name COLLATE NOCASE
                               AND o.source_id IN ({earlier}) AND o.twin_of IS NULL
                             ORDER BY o.id LIMIT 1)
                         WHERE source_id = ?1"
                    ),
                    [source],
                )?;
            }
        }
        self.read_merged()
    }

    /// The listed song a song stands behind, or itself.
    pub fn listed_track_id(&self, track_id: i64) -> Result<i64> {
        Ok(self.conn.query_row(
            "SELECT coalesce((SELECT twin_of FROM tracks WHERE id = ?1), ?1)",
            [track_id],
            |r| r.get(0),
        )?)
    }

    /// The album an album is merged into, or itself.
    pub(crate) fn listed_album_id(&self, album_id: i64) -> Result<i64> {
        if !self.merges_servers() {
            return Ok(album_id);
        }
        Ok(self.conn.query_row(
            "SELECT coalesce((SELECT twin_of FROM albums WHERE id = ?1), ?1)",
            [album_id],
            |r| r.get(0),
        )?)
    }

    /// The artist an artist is merged into, or itself.
    pub(crate) fn listed_artist_id(&self, artist_id: i64) -> Result<i64> {
        if !self.merges_servers() {
            return Ok(artist_id);
        }
        Ok(self.conn.query_row(
            "SELECT coalesce((SELECT twin_of FROM artists WHERE id = ?1), ?1)",
            [artist_id],
            |r| r.get(0),
        )?)
    }

    /// Every server copy of a song, the listed one first. A song with no twin gives
    /// itself.
    pub fn song_copies(&self, track_id: i64) -> Result<Vec<SongCopy>> {
        let listed = self.listed_track_id(track_id)?;
        let mut st = self.conn.prepare_cached(
            "SELECT id, source_id, source_item_id, container, bitrate, twin_of IS NULL
             FROM tracks WHERE id = ?1 OR twin_of = ?1 ORDER BY twin_of IS NOT NULL, id",
        )?;
        let rows = st.query_map([listed], |r| {
            Ok(SongCopy {
                track_id: r.get(0)?,
                source_id: r.get(1)?,
                source_item_id: r.get(2)?,
                container: r.get(3)?,
                bitrate: r.get(4)?,
                listed: r.get(5)?,
            })
        })?;
        Ok(rows.collect::<rusqlite::Result<_>>()?)
    }

    /// The listed songs of the servers in `down` that no server outside `down` has a
    /// copy of: nothing can stream them now (board 18, item 3).
    pub fn songs_only_on(&self, down: &[i64]) -> Result<Vec<i64>> {
        if down.is_empty() {
            return Ok(Vec::new());
        }
        // The IDs are the store's own numbers, so they are safe inside the statement.
        let list = down
            .iter()
            .map(i64::to_string)
            .collect::<Vec<_>>()
            .join(",");
        let mut st = self.conn.prepare(&format!(
            "SELECT t.id FROM tracks t
             WHERE t.twin_of IS NULL AND t.source_id IN ({list})
               AND NOT EXISTS (SELECT 1 FROM tracks c
                   WHERE c.twin_of = t.id AND c.source_id NOT IN ({list}))
             ORDER BY t.id"
        ))?;
        let rows = st.query_map([], |r| r.get(0))?;
        Ok(rows.collect::<rusqlite::Result<_>>()?)
    }

    /// This song as `source_id` has it: itself, a twin, or a copy with the same key.
    pub fn copy_on(&self, track: &TrackRow, source_id: i64) -> Result<Option<TrackRow>> {
        if track.source_id == source_id {
            return Ok(Some(track.clone()));
        }
        let listed = self.listed_track_id(track.id)?;
        let found: Option<i64> = {
            use rusqlite::OptionalExtension;
            self.conn
                .prepare_cached(
                    "SELECT id FROM tracks WHERE source_id = ?1
                       AND (id = ?2 OR twin_of = ?2 OR song_key = ?3)
                     ORDER BY id = ?2 DESC, twin_of IS ?2 DESC, id LIMIT 1",
                )?
                .query_row(params![source_id, listed, track.song_key], |r| r.get(0))
                .optional()?
        };
        found.map(|id| self.track(id)).transpose()
    }
}

#[cfg(test)]
mod tests {
    use encore_sources::{Album, Artist, ArtistCredit, LibraryDelta, Track};

    use super::*;
    use crate::{AlbumSort, NewSource, Page, TrackSort};

    const ALL: Page = Page {
        offset: 0,
        limit: 100,
    };

    fn source(store: &Store, name: &str, at: i64) -> i64 {
        store
            .add_source(&NewSource {
                kind: "jellyfin",
                name,
                base_url: "https://music.example/",
                server_id: name,
                server_version: None,
                user_id: "u",
                user_name: "u",
                pinned_cert_sha256: None,
                created_utc_ms: at,
            })
            .unwrap()
    }

    /// One artist, one album, these songs (ID, title, seconds).
    fn library(prefix: &str, songs: &[(&str, &str, u64)]) -> LibraryDelta {
        let credit = ArtistCredit {
            name: "Ember Cove".into(),
            source_item_id: Some(format!("{prefix}-ar")),
        };
        LibraryDelta {
            full: true,
            artists: vec![Artist {
                source_item_id: format!("{prefix}-ar"),
                name: "Ember Cove".into(),
                sort_name: "Ember Cove".into(),
                mbid: None,
            }],
            albums: vec![Album {
                source_item_id: format!("{prefix}-al"),
                title: "Golden Hour Static".into(),
                sort_title: "Golden Hour Static".into(),
                album_artists: vec![credit.clone()],
                year: Some(2024),
                mbid: None,
                genres: vec![],
                date_added_utc_ms: None,
                has_artwork: false,
                artwork_tag: None,
            }],
            tracks: songs
                .iter()
                .enumerate()
                .map(|(n, (id, title, seconds))| {
                    let mut t = crate::mirror::tests::track(
                        &format!("{prefix}-{id}"),
                        title,
                        &format!("{prefix}-al"),
                        n as u32 + 1,
                    );
                    t.duration_ms = seconds * 1_000;
                    t.artists = vec![credit.clone()];
                    t.album_artists = vec![credit.clone()];
                    t
                })
                .collect::<Vec<Track>>(),
            ..LibraryDelta::default()
        }
    }

    /// Plan section 4 and board 18: two servers list one library; the first added wins,
    /// the other's own songs join its albums, and everything comes forward when it goes.
    #[test]
    fn two_servers_are_listed_as_one_library() {
        let store = Store::open_in_memory().unwrap();
        let a = source(&store, "a", 1);
        let b = source(&store, "b", 2);
        store
            .apply_delta(
                a,
                &library("a", &[("1", "Slow Tide", 200), ("2", "Lanterns", 210)]),
            )
            .unwrap();
        assert!(!store.merges_servers());
        // The same two songs (one a second longer) and one only B has.
        store
            .apply_delta(
                b,
                &library(
                    "b",
                    &[
                        ("1", "Slow Tide", 201),
                        ("2", "Lanterns", 210),
                        ("3", "Count", 220),
                    ],
                ),
            )
            .unwrap();
        assert!(store.merges_servers());
        let songs = store.tracks(TrackSort::Title, ALL).unwrap();
        assert_eq!(
            songs.iter().map(|t| t.source_id).collect::<Vec<_>>(),
            [b, a, a],
            "Count from B; the shared two from A"
        );
        let albums = store.albums(AlbumSort::Title, ALL).unwrap();
        assert_eq!(albums.len(), 1);
        assert_eq!((albums[0].source_id, albums[0].track_count), (a, 3));
        assert_eq!(store.album_tracks(albums[0].id).unwrap().len(), 3);
        // B's own album ID opens the merged one.
        let only_b = &songs[0];
        let opened = store.album(only_b.album_id.unwrap()).unwrap();
        assert_eq!(opened.id, albums[0].id);
        assert_eq!(
            store.album_tracks(only_b.album_id.unwrap()).unwrap().len(),
            3
        );
        let artists = store.artists(ALL).unwrap();
        assert_eq!(artists.len(), 1);
        assert_eq!(artists[0].album_count, 1);
        assert_eq!(store.artist_tracks(artists[0].id, ALL).unwrap().len(), 3);
        assert_eq!(store.artist_albums(artists[0].id).unwrap().len(), 1);

        // Copies, and the same song on the other server.
        let shared = &songs[2];
        let copies = store.song_copies(shared.id).unwrap();
        assert_eq!(copies.len(), 2);
        assert!(copies[0].listed && copies[0].source_id == a);
        let on_b = store.copy_on(shared, b).unwrap().unwrap();
        assert_eq!(on_b.source_id, b);
        assert_eq!(store.song_copies(on_b.id).unwrap(), copies);
        assert!(store.copy_on(only_b, a).unwrap().is_none());

        // The first server goes: B's rows come forward at once.
        store.remove_source(a).unwrap();
        assert!(!store.merges_servers());
        assert_eq!(store.tracks(TrackSort::Title, ALL).unwrap().len(), 3);
        assert_eq!(store.albums(AlbumSort::Title, ALL).unwrap().len(), 1);
        assert_eq!(store.artists(ALL).unwrap().len(), 1);
    }
}
