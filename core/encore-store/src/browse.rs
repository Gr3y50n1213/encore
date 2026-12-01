//! Browse queries over the mirror: paged, sorted and offline (plan section 4).

use rusqlite::{OptionalExtension, Row, params};

use crate::{Result, Store};

#[derive(Debug, Clone, PartialEq)]
pub struct TrackRow {
    pub id: i64,
    pub source_id: i64,
    pub source_item_id: String,
    pub title: String,
    pub artist: String,
    pub album_artist: String,
    pub album_id: Option<i64>,
    pub album_title: Option<String>,
    pub disc_number: Option<u32>,
    pub track_number: Option<u32>,
    pub duration_ms: u64,
    pub year: Option<i32>,
    pub container: Option<String>,
    pub bitrate: Option<u32>,
    pub has_lyrics: bool,
    pub song_key: String,
    pub track_gain_db: Option<f64>,
    pub album_gain_db: Option<f64>,
    /// Its source marks it explicit (ADR core-0026).
    pub explicit: bool,
    /// For a song with no ReplayGain: its sound analysis's stored profile, when it has one.
    pub measured_profile: Option<Vec<u8>>,
    /// And the profiles of every song of its album, in hex and comma-separated, when all
    /// of them have one.
    pub measured_album: Option<String>,
}

#[derive(Debug, Clone, PartialEq)]
pub struct AlbumRow {
    pub id: i64,
    pub source_id: i64,
    pub source_item_id: String,
    pub title: String,
    pub artist: String,
    pub year: Option<i32>,
    pub track_count: u32,
    pub duration_ms: u64,
    pub date_added_utc_ms: Option<i64>,
    pub has_artwork: bool,
    /// From the device's own music (ADR core-0024): only on this device.
    pub on_device: bool,
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct ArtistRow {
    pub id: i64,
    pub source_id: i64,
    pub source_item_id: String,
    pub name: String,
    pub album_count: u32,
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct PlaylistRow {
    pub id: i64,
    pub source_id: i64,
    pub source_item_id: String,
    pub name: String,
    pub track_count: u32,
    pub duration_ms: u64,
}

/// One entry of a playlist. `track` is None when the song has left the library;
/// the entry stays so nothing vanishes silently (board 20, item 5).
#[derive(Debug, Clone, PartialEq)]
pub struct PlaylistEntryRow {
    pub position: u32,
    pub track_item_id: String,
    pub track: Option<TrackRow>,
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct GenreRow {
    pub name: String,
    pub track_count: u32,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum AlbumSort {
    Title,
    Artist,
    Year,
    RecentlyAdded,
    /// Most plays in this profile's play log first; ties by title.
    MostPlayed,
    /// Fewest skips in this profile's play log first; ties by title.
    FewestSkips,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum TrackSort {
    Title,
    Artist,
    Album,
    RecentlyAdded,
    /// Most plays in this profile's play log first; ties by title.
    MostPlayed,
    /// Fewest skips in this profile's play log first; ties by title.
    FewestSkips,
}

/// What the play log says about each song: a play is one heard for 30 seconds or to its
/// end; a skip is one the log reads as "less like this" (never an accident or an
/// interruption).
const HEARD: &str = "heard AS (SELECT song_key,
     sum(listened_ms >= 30000 OR coalesce(signal, '') = 'finished') AS plays,
     sum(coalesce(signal, '') IN ('skippedEarly', 'skippedMid', 'skippedUserPick')) AS skips
     FROM play_events WHERE end_reason <> 'inProgress' GROUP BY song_key)";

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct Page {
    pub offset: u32,
    pub limit: u32,
}

const TRACK_COLS: &str =
    "t.id, t.source_id, t.source_item_id, t.title, t.artist_display, t.album_artist_display,
     t.album_id, t.album_title, t.disc_number, t.track_number, t.duration_ms, t.year, t.container,
     t.bitrate, t.has_lyrics, t.song_key, t.track_gain_db, t.album_gain_db, t.explicit,
     CASE WHEN t.track_gain_db IS NULL AND t.album_gain_db IS NULL THEN
         (SELECT p.profile FROM sound_profiles p
          WHERE p.song_key = t.song_key AND p.state = 'ok') END,
     CASE WHEN t.track_gain_db IS NULL AND t.album_gain_db IS NULL AND t.album_id IS NOT NULL
               AND EXISTS (SELECT 1 FROM sound_profiles p
                           WHERE p.song_key = t.song_key AND p.state = 'ok') THEN
         (SELECT CASE WHEN count(*) = count(p.profile) THEN group_concat(hex(p.profile)) END
          FROM tracks a LEFT JOIN sound_profiles p
              ON p.song_key = a.song_key AND p.state = 'ok'
          WHERE a.album_id = t.album_id) END";

fn track_row(r: &Row<'_>) -> rusqlite::Result<TrackRow> {
    Ok(TrackRow {
        id: r.get(0)?,
        source_id: r.get(1)?,
        source_item_id: r.get(2)?,
        title: r.get(3)?,
        artist: r.get(4)?,
        album_artist: r.get(5)?,
        album_id: r.get(6)?,
        album_title: r.get(7)?,
        disc_number: r.get(8)?,
        track_number: r.get(9)?,
        duration_ms: r.get::<_, i64>(10)? as u64,
        year: r.get(11)?,
        container: r.get(12)?,
        bitrate: r.get(13)?,
        has_lyrics: r.get(14)?,
        song_key: r.get(15)?,
        track_gain_db: r.get(16)?,
        album_gain_db: r.get(17)?,
        explicit: r.get(18)?,
        measured_profile: r.get(19)?,
        measured_album: r.get(20)?,
    })
}

/// The songs of album `of` (a column or a parameter): its own and, with several servers
/// merged (ADR core-0031), those of the albums merged into it.
fn in_album(store: &Store, of: &str) -> String {
    if store.merges_servers() {
        format!(
            "(t.album_id = {of} OR t.album_id IN
              (SELECT m.id FROM albums m WHERE m.twin_of = {of}))"
        )
    } else {
        format!("t.album_id = {of}")
    }
}

/// An album's columns; its song count and length count only the songs listed.
fn album_cols(store: &Store) -> String {
    let clean = store.clean("t");
    let songs = in_album(store, "a.id");
    format!(
        "a.id, a.source_id, a.source_item_id, a.title, a.artist_display, a.year,
     (SELECT count(*) FROM tracks t WHERE {songs}{clean}),
     (SELECT coalesce(sum(t.duration_ms), 0) FROM tracks t WHERE {songs}{clean}),
     a.date_added_utc_ms, a.has_artwork,
     (SELECT s.kind = 'local' FROM sources s WHERE s.id = a.source_id)"
    )
}

fn album_row(r: &Row<'_>) -> rusqlite::Result<AlbumRow> {
    Ok(AlbumRow {
        id: r.get(0)?,
        source_id: r.get(1)?,
        source_item_id: r.get(2)?,
        title: r.get(3)?,
        artist: r.get(4)?,
        year: r.get(5)?,
        track_count: r.get(6)?,
        duration_ms: r.get::<_, i64>(7)? as u64,
        date_added_utc_ms: r.get(8)?,
        has_artwork: r.get(9)?,
        on_device: r.get::<_, Option<bool>>(10)?.unwrap_or(false),
    })
}

/// An artist and the artists of other servers merged into them, as `g`.
fn artist_group(of: &str) -> String {
    format!("(g.id = {of} OR g.twin_of = {of})")
}

fn artist_cols(store: &Store) -> String {
    let albums = if store.merges_servers() {
        format!(
            "(SELECT count(DISTINCT al.id) FROM artists g
              JOIN album_artists aa ON aa.source_item_id = g.source_item_id
              JOIN albums al ON al.id = aa.album_id AND al.source_id = g.source_id
              WHERE {} AND al.twin_of IS NULL)",
            artist_group("ar.id")
        )
    } else {
        "(SELECT count(DISTINCT aa.album_id) FROM album_artists aa
          JOIN albums al ON al.id = aa.album_id
          WHERE aa.source_item_id = ar.source_item_id AND al.source_id = ar.source_id)"
            .to_owned()
    };
    format!("ar.id, ar.source_id, ar.source_item_id, ar.name, {albums}")
}

fn artist_row(r: &Row<'_>) -> rusqlite::Result<ArtistRow> {
    Ok(ArtistRow {
        id: r.get(0)?,
        source_id: r.get(1)?,
        source_item_id: r.get(2)?,
        name: r.get(3)?,
        album_count: r.get(4)?,
    })
}

/// A playlist's columns; while explicit songs are hidden, its count and length leave
/// them out.
fn playlist_cols(hide: bool) -> String {
    let (count_clean, clean) = if hide {
        (
            " AND NOT EXISTS (SELECT 1 FROM tracks t WHERE t.source_id = p.source_id
               AND t.source_item_id = i.track_item_id AND t.explicit = 1)",
            " AND t.explicit = 0",
        )
    } else {
        ("", "")
    };
    format!(
        "p.id, p.source_id, p.source_item_id, p.name,
     (SELECT count(*) FROM playlist_items i WHERE i.playlist_id = p.id{count_clean}),
     (SELECT coalesce(sum(t.duration_ms), 0) FROM playlist_items i
      JOIN tracks t ON t.source_id = p.source_id AND t.source_item_id = i.track_item_id
      WHERE i.playlist_id = p.id{clean})"
    )
}

/// While explicit songs are hidden or servers are merged: an album shows only when it is
/// not merged into another and has a song that shows.
fn album_shown(store: &Store) -> String {
    if !store.leaves_songs_out() && !store.merges_servers() {
        return String::new();
    }
    let merged = if store.merges_servers() {
        " AND a.twin_of IS NULL"
    } else {
        ""
    };
    format!(
        "{merged} AND EXISTS (SELECT 1 FROM tracks t WHERE {}{})",
        in_album(store, "a.id"),
        store.clean("t")
    )
}

/// An artist merged into another doesn't show; while explicit songs are hidden, an artist
/// shows only when a song that shows credits them, or they are the album artist of an
/// album that has one.
fn artist_shown(store: &Store) -> String {
    let mut out = String::new();
    if store.merges_servers() {
        out.push_str(" AND ar.twin_of IS NULL");
    }
    if store.leaves_songs_out() {
        let (group, clean) = (artist_group("ar.id"), store.clean("t"));
        out.push_str(&format!(
            " AND (EXISTS (SELECT 1 FROM artists g
                    JOIN track_artists ta ON ta.source_item_id = g.source_item_id
                    JOIN tracks t ON t.id = ta.track_id AND t.source_id = g.source_id
                    WHERE {group}{clean})
                   OR EXISTS (SELECT 1 FROM artists g
                    JOIN album_artists aa ON aa.source_item_id = g.source_item_id
                    JOIN tracks t ON t.album_id = aa.album_id AND t.source_id = g.source_id
                    WHERE {group}{clean}))"
        ));
    }
    out
}

fn playlist_row(r: &Row<'_>) -> rusqlite::Result<PlaylistRow> {
    Ok(PlaylistRow {
        id: r.get(0)?,
        source_id: r.get(1)?,
        source_item_id: r.get(2)?,
        name: r.get(3)?,
        track_count: r.get(4)?,
        duration_ms: r.get::<_, i64>(5)? as u64,
    })
}

impl Store {
    /// A song by ID only if it shows (not hidden as explicit), for lists built from IDs.
    pub(crate) fn shown_track_row(&self, id: i64) -> Result<Option<TrackRow>> {
        Ok(self
            .conn
            .prepare_cached(&format!(
                "SELECT {TRACK_COLS} FROM tracks t WHERE t.id = ?1{}",
                self.clean("t")
            ))?
            .query_row([id], track_row)
            .optional()?)
    }

    /// An album by ID only if it shows.
    pub(crate) fn shown_album_row(&self, id: i64) -> Result<Option<AlbumRow>> {
        Ok(self
            .conn
            .prepare_cached(&format!(
                "SELECT {} FROM albums a WHERE a.id = ?1{}",
                album_cols(self),
                album_shown(self)
            ))?
            .query_row([id], album_row)
            .optional()?)
    }

    /// An artist by ID only if they show.
    pub(crate) fn shown_artist_row(&self, id: i64) -> Result<Option<ArtistRow>> {
        Ok(self
            .conn
            .prepare_cached(&format!(
                "SELECT {} FROM artists ar WHERE ar.id = ?1{}",
                artist_cols(self),
                artist_shown(self)
            ))?
            .query_row([id], artist_row)
            .optional()?)
    }

    pub(crate) fn track_row(&self, id: i64) -> Result<Option<TrackRow>> {
        Ok(self
            .conn
            .prepare_cached(&format!(
                "SELECT {TRACK_COLS} FROM tracks t WHERE t.id = ?1"
            ))?
            .query_row([id], track_row)
            .optional()?)
    }

    pub(crate) fn album_row(&self, id: i64) -> Result<Option<AlbumRow>> {
        Ok(self
            .conn
            .prepare_cached(&format!(
                "SELECT {} FROM albums a WHERE a.id = ?1",
                album_cols(self)
            ))?
            .query_row([id], album_row)
            .optional()?)
    }

    pub(crate) fn artist_row(&self, id: i64) -> Result<Option<ArtistRow>> {
        Ok(self
            .conn
            .prepare_cached(&format!(
                "SELECT {} FROM artists ar WHERE ar.id = ?1",
                artist_cols(self)
            ))?
            .query_row([id], artist_row)
            .optional()?)
    }

    pub(crate) fn playlist_row(&self, id: i64) -> Result<Option<PlaylistRow>> {
        Ok(self
            .conn
            .prepare_cached(&format!(
                "SELECT {} FROM playlists p WHERE p.id = ?1",
                playlist_cols(self.hides_explicit())
            ))?
            .query_row([id], playlist_row)
            .optional()?)
    }

    pub fn track(&self, id: i64) -> Result<TrackRow> {
        self.track_row(id)?
            .ok_or_else(|| crate::StoreError::NotFound(format!("song {id}")))
    }

    /// An album; one merged into another server's (ADR core-0031) opens as that one.
    pub fn album(&self, id: i64) -> Result<AlbumRow> {
        self.album_row(self.listed_album_id(id)?)?
            .ok_or_else(|| crate::StoreError::NotFound(format!("album {id}")))
    }

    /// An artist; one merged into another server's opens as that one.
    pub fn artist(&self, id: i64) -> Result<ArtistRow> {
        self.artist_row(self.listed_artist_id(id)?)?
            .ok_or_else(|| crate::StoreError::NotFound(format!("artist {id}")))
    }

    pub fn playlist(&self, id: i64) -> Result<PlaylistRow> {
        self.playlist_row(id)?
            .ok_or_else(|| crate::StoreError::NotFound(format!("playlist {id}")))
    }

    /// A song by its source and the source's ID (the queue and the play log use this).
    pub fn track_by_item(&self, source_id: i64, source_item_id: &str) -> Result<Option<TrackRow>> {
        Ok(self
            .conn
            .prepare_cached(&format!(
                "SELECT {TRACK_COLS} FROM tracks t WHERE t.source_id = ?1 AND t.source_item_id = ?2"
            ))?
            .query_row(params![source_id, source_item_id], track_row)
            .optional()?)
    }

    pub fn albums(&self, sort: AlbumSort, page: Page) -> Result<Vec<AlbumRow>> {
        let by_listening = match sort {
            AlbumSort::MostPlayed => Some("coalesce(h.plays, 0) DESC"),
            AlbumSort::FewestSkips => Some("coalesce(h.skips, 0)"),
            _ => None,
        };
        if let Some(first) = by_listening {
            let clean = self.clean("t");
            // A merged album's songs count for the album that is listed.
            let listed = if self.merges_servers() {
                "coalesce((SELECT al.twin_of FROM albums al WHERE al.id = t.album_id), t.album_id)"
            } else {
                "t.album_id"
            };
            let mut st = self.conn.prepare_cached(&format!(
                "WITH {HEARD},
                 by_album AS (SELECT {listed} AS album_id, sum(heard.plays) AS plays,
                     sum(heard.skips) AS skips
                     FROM tracks t JOIN heard ON heard.song_key = t.song_key
                     WHERE t.album_id IS NOT NULL{clean} GROUP BY 1)
                 SELECT {} FROM albums a LEFT JOIN by_album h ON h.album_id = a.id WHERE 1{}
                 ORDER BY {first}, a.sort_title COLLATE NOCASE, a.id LIMIT ?1 OFFSET ?2",
                album_cols(self),
                album_shown(self)
            ))?;
            let rows = st.query_map(params![page.limit, page.offset], album_row)?;
            return Ok(rows.collect::<rusqlite::Result<_>>()?);
        }
        let order = match sort {
            AlbumSort::Title => "a.sort_title COLLATE NOCASE, a.id",
            AlbumSort::Artist => {
                "a.artist_display COLLATE NOCASE, a.year, a.sort_title COLLATE NOCASE, a.id"
            }
            AlbumSort::Year => "a.year DESC NULLS LAST, a.sort_title COLLATE NOCASE, a.id",
            AlbumSort::RecentlyAdded => "a.date_added_utc_ms DESC NULLS LAST, a.id DESC",
            // Handled above, from the play log.
            AlbumSort::MostPlayed | AlbumSort::FewestSkips => "a.sort_title COLLATE NOCASE, a.id",
        };
        let mut st = self.conn.prepare_cached(&format!(
            "SELECT {} FROM albums a WHERE 1{} ORDER BY {order} LIMIT ?1 OFFSET ?2",
            album_cols(self),
            album_shown(self)
        ))?;
        let rows = st.query_map(params![page.limit, page.offset], album_row)?;
        Ok(rows.collect::<rusqlite::Result<_>>()?)
    }

    /// An album's songs in disc and track order.
    pub fn album_tracks(&self, album_id: i64) -> Result<Vec<TrackRow>> {
        let album_id = self.listed_album_id(album_id)?;
        let mut st = self.conn.prepare_cached(&format!(
            "SELECT {TRACK_COLS} FROM tracks t WHERE {}{}
             ORDER BY coalesce(t.disc_number, 1), t.track_number NULLS LAST, t.sort_title COLLATE NOCASE",
            in_album(self, "?1"),
            self.clean("t")
        ))?;
        let rows = st.query_map([album_id], track_row)?;
        Ok(rows.collect::<rusqlite::Result<_>>()?)
    }

    pub fn tracks(&self, sort: TrackSort, page: Page) -> Result<Vec<TrackRow>> {
        let by_listening = match sort {
            TrackSort::MostPlayed => Some("coalesce(h.plays, 0) DESC"),
            TrackSort::FewestSkips => Some("coalesce(h.skips, 0)"),
            _ => None,
        };
        if let Some(first) = by_listening {
            let mut st = self.conn.prepare_cached(&format!(
                "WITH {HEARD}
                 SELECT {TRACK_COLS} FROM tracks t LEFT JOIN heard h ON h.song_key = t.song_key
                 WHERE 1{} ORDER BY {first}, t.sort_title COLLATE NOCASE, t.id LIMIT ?1 OFFSET ?2",
                self.clean("t")
            ))?;
            let rows = st.query_map(params![page.limit, page.offset], track_row)?;
            return Ok(rows.collect::<rusqlite::Result<_>>()?);
        }
        let order = match sort {
            TrackSort::Title => "t.sort_title COLLATE NOCASE, t.id",
            TrackSort::Artist => {
                "t.artist_display COLLATE NOCASE, t.album_title COLLATE NOCASE, t.disc_number, t.track_number, t.id"
            }
            TrackSort::Album => "t.album_title COLLATE NOCASE, t.disc_number, t.track_number, t.id",
            TrackSort::RecentlyAdded => "t.date_added_utc_ms DESC NULLS LAST, t.id DESC",
            // Handled above, from the play log.
            TrackSort::MostPlayed | TrackSort::FewestSkips => "t.sort_title COLLATE NOCASE, t.id",
        };
        let mut st = self.conn.prepare_cached(&format!(
            "SELECT {TRACK_COLS} FROM tracks t WHERE 1{} ORDER BY {order} LIMIT ?1 OFFSET ?2",
            self.clean("t")
        ))?;
        let rows = st.query_map(params![page.limit, page.offset], track_row)?;
        Ok(rows.collect::<rusqlite::Result<_>>()?)
    }

    pub fn artists(&self, page: Page) -> Result<Vec<ArtistRow>> {
        let mut st = self.conn.prepare_cached(&format!(
            "SELECT {} FROM artists ar WHERE 1{}
             ORDER BY ar.sort_name COLLATE NOCASE, ar.id LIMIT ?1 OFFSET ?2",
            artist_cols(self),
            artist_shown(self)
        ))?;
        let rows = st.query_map(params![page.limit, page.offset], artist_row)?;
        Ok(rows.collect::<rusqlite::Result<_>>()?)
    }

    /// Albums an artist is credited on as album artist, newest first.
    pub fn artist_albums(&self, artist_id: i64) -> Result<Vec<AlbumRow>> {
        let artist_id = self.listed_artist_id(artist_id)?;
        let credited = if self.merges_servers() {
            format!(
                "a.id IN (SELECT aa.album_id FROM artists g
                          JOIN album_artists aa ON aa.source_item_id = g.source_item_id
                          JOIN albums al ON al.id = aa.album_id AND al.source_id = g.source_id
                          WHERE {})",
                artist_group("?1")
            )
        } else {
            "a.id IN (SELECT aa.album_id FROM album_artists aa JOIN artists ar
                      ON ar.source_item_id = aa.source_item_id WHERE ar.id = ?1)
             AND a.source_id = (SELECT source_id FROM artists WHERE id = ?1)"
                .to_owned()
        };
        let mut st = self.conn.prepare_cached(&format!(
            "SELECT {} FROM albums a WHERE {credited}{}
             ORDER BY a.year DESC NULLS LAST, a.sort_title COLLATE NOCASE",
            album_cols(self),
            album_shown(self)
        ))?;
        let rows = st.query_map([artist_id], album_row)?;
        Ok(rows.collect::<rusqlite::Result<_>>()?)
    }

    /// SQL: the song `t` credits the artist `?1` (or one merged into them).
    fn credits_artist(&self) -> String {
        if self.merges_servers() {
            format!(
                "t.id IN (SELECT ta.track_id FROM artists g
                          JOIN track_artists ta ON ta.source_item_id = g.source_item_id
                          JOIN tracks tr ON tr.id = ta.track_id AND tr.source_id = g.source_id
                          WHERE {})",
                artist_group("?1")
            )
        } else {
            "t.id IN (SELECT ta.track_id FROM track_artists ta JOIN artists ar
                      ON ar.source_item_id = ta.source_item_id WHERE ar.id = ?1)
             AND t.source_id = (SELECT source_id FROM artists WHERE id = ?1)"
                .to_owned()
        }
    }

    /// An artist's songs, the most played first: this profile's plays, then the media
    /// server's counts, then the newest.
    pub fn artist_top_tracks(&self, artist_id: i64, limit: u32) -> Result<Vec<TrackRow>> {
        let artist_id = self.listed_artist_id(artist_id)?;
        let mut st = self.conn.prepare_cached(&format!(
            "WITH {HEARD}
             SELECT {TRACK_COLS} FROM tracks t LEFT JOIN heard h ON h.song_key = t.song_key
             WHERE {}{}
             ORDER BY coalesce(h.plays, 0) DESC, t.server_play_count DESC,
                 t.date_added_utc_ms DESC NULLS LAST, t.album_title COLLATE NOCASE,
                 t.disc_number, t.track_number, t.id
             LIMIT ?2",
            self.credits_artist(),
            self.clean("t")
        ))?;
        let rows = st.query_map(params![artist_id, limit], track_row)?;
        Ok(rows.collect::<rusqlite::Result<_>>()?)
    }

    /// The listed artist of exactly this name.
    pub fn artist_named(&self, name: &str) -> Result<Option<ArtistRow>> {
        Ok(self
            .conn
            .prepare_cached(&format!(
                "SELECT {} FROM artists ar WHERE ar.name = ?1{} ORDER BY ar.id LIMIT 1",
                artist_cols(self),
                artist_shown(self)
            ))?
            .query_row([name], artist_row)
            .optional()?)
    }

    /// Songs that credit an artist, in album order.
    pub fn artist_tracks(&self, artist_id: i64, page: Page) -> Result<Vec<TrackRow>> {
        let artist_id = self.listed_artist_id(artist_id)?;
        let credited = self.credits_artist();
        let mut st = self.conn.prepare_cached(&format!(
            "SELECT {TRACK_COLS} FROM tracks t WHERE {credited}{}
             ORDER BY t.album_title COLLATE NOCASE, t.disc_number, t.track_number, t.id
             LIMIT ?2 OFFSET ?3",
            self.clean("t")
        ))?;
        let rows = st.query_map(params![artist_id, page.limit, page.offset], track_row)?;
        Ok(rows.collect::<rusqlite::Result<_>>()?)
    }

    pub fn playlists(&self, page: Page) -> Result<Vec<PlaylistRow>> {
        let mut st = self.conn.prepare_cached(&format!(
            "SELECT {} FROM playlists p ORDER BY p.name COLLATE NOCASE, p.id LIMIT ?1 OFFSET ?2",
            playlist_cols(self.hides_explicit())
        ))?;
        let rows = st.query_map(params![page.limit, page.offset], playlist_row)?;
        Ok(rows.collect::<rusqlite::Result<_>>()?)
    }

    /// The first songs of the first four different albums in a playlist, in its order
    /// (a song with no album counts as its own). Explicit songs that are hidden give
    /// no cover.
    pub fn playlist_album_firsts(&self, playlist_id: i64) -> Result<Vec<i64>> {
        let explicit = if self.hides_explicit() {
            " AND t.explicit = 0"
        } else {
            ""
        };
        let mut st = self.conn.prepare_cached(&format!(
            "SELECT t.id, t.album_id FROM playlist_items i
             JOIN playlists p ON p.id = i.playlist_id
             JOIN tracks t ON t.source_id = p.source_id AND t.source_item_id = i.track_item_id
             WHERE i.playlist_id = ?1{explicit} ORDER BY i.position"
        ))?;
        let mut rows = st.query([playlist_id])?;
        let mut albums = Vec::with_capacity(4);
        let mut firsts = Vec::with_capacity(4);
        while firsts.len() < 4
            && let Some(r) = rows.next()?
        {
            let id: i64 = r.get(0)?;
            let album = r.get::<_, Option<i64>>(1)?.unwrap_or(-id);
            if !albums.contains(&album) {
                albums.push(album);
                firsts.push(id);
            }
        }
        Ok(firsts)
    }

    pub fn playlist_entries(&self, playlist_id: i64) -> Result<Vec<PlaylistEntryRow>> {
        let mut st = self.conn.prepare_cached(
            "SELECT i.position, i.track_item_id, t.id FROM playlist_items i
             JOIN playlists p ON p.id = i.playlist_id
             LEFT JOIN tracks t ON t.source_id = p.source_id AND t.source_item_id = i.track_item_id
             WHERE i.playlist_id = ?1 ORDER BY i.position",
        )?;
        let raw: Vec<(u32, String, Option<i64>)> = st
            .query_map([playlist_id], |r| Ok((r.get(0)?, r.get(1)?, r.get(2)?)))?
            .collect::<rusqlite::Result<_>>()?;
        let mut out = Vec::with_capacity(raw.len());
        for (position, track_item_id, id) in raw {
            let track = match id {
                Some(id) => self.track_row(id)?,
                None => None,
            };
            // Hidden as explicit: the entry isn't listed at all (not even as "left the
            // library"); the others keep their positions, so edits still find them.
            if self.hides_explicit() && track.as_ref().is_some_and(|t| t.explicit) {
                continue;
            }
            out.push(PlaylistEntryRow {
                position,
                track_item_id,
                track,
            });
        }
        Ok(out)
    }

    pub fn genres(&self) -> Result<Vec<GenreRow>> {
        let clean = self.clean("t");
        let sql = if clean.is_empty() {
            "SELECT name, count(*) FROM track_genres GROUP BY name COLLATE NOCASE
             ORDER BY name COLLATE NOCASE"
                .to_owned()
        } else {
            format!(
                "SELECT g.name, count(*) FROM track_genres g JOIN tracks t ON t.id = g.track_id
                 WHERE 1{clean} GROUP BY g.name COLLATE NOCASE ORDER BY g.name COLLATE NOCASE"
            )
        };
        let mut st = self.conn.prepare_cached(&sql)?;
        let rows = st.query_map([], |r| {
            Ok(GenreRow {
                name: r.get(0)?,
                track_count: r.get(1)?,
            })
        })?;
        Ok(rows.collect::<rusqlite::Result<_>>()?)
    }

    pub fn genre_tracks(&self, genre: &str, page: Page) -> Result<Vec<TrackRow>> {
        let mut st = self.conn.prepare_cached(&format!(
            // EXISTS, not IN: SQLite then walks tracks_by_artist in order and checks
            // each song's genres by primary key, instead of sorting the whole genre.
            "SELECT {TRACK_COLS} FROM tracks t
             WHERE EXISTS (SELECT 1 FROM track_genres g WHERE g.track_id = t.id AND g.name = ?1 COLLATE NOCASE){}
             ORDER BY t.artist_display COLLATE NOCASE, t.album_title COLLATE NOCASE, t.disc_number, t.track_number, t.id
             LIMIT ?2 OFFSET ?3",
            self.clean("t")
        ))?;
        let rows = st.query_map(params![genre, page.limit, page.offset], track_row)?;
        Ok(rows.collect::<rusqlite::Result<_>>()?)
    }

    /// Songs per source, for the server row on board 18.
    pub fn track_count(&self, source_id: i64) -> Result<u32> {
        Ok(self.conn.query_row(
            "SELECT count(*) FROM tracks WHERE source_id = ?1",
            [source_id],
            |r| r.get(0),
        )?)
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::mirror::tests::sample_delta;
    use crate::test_support::store_with_source;

    const ALL: Page = Page {
        offset: 0,
        limit: 100,
    };

    fn store() -> (Store, i64) {
        let (store, src) = store_with_source();
        store.apply_delta(src, &sample_delta()).unwrap();
        (store, src)
    }

    #[test]
    fn albums_list_with_counts_and_durations() {
        let (s, _) = store();
        let albums = s.albums(AlbumSort::Title, ALL).unwrap();
        assert_eq!(albums.len(), 1);
        assert_eq!(albums[0].title, "Golden Hour Static");
        assert_eq!(albums[0].artist, "Ember Cove");
        assert_eq!(albums[0].track_count, 3);
        assert_eq!(albums[0].duration_ms, 201_000 + 202_000 + 203_000);
    }

    /// ADR core-0026: a song marked explicit leaves every list while the profile hides
    /// them, counts included; a mark on a full sync that no longer says so goes.
    #[test]
    fn songs_marked_explicit_are_left_out_of_every_list() {
        let (s, src) = store();
        let mut d = crate::mirror::tests::sample_delta();
        d.full = true;
        for t in &mut d.tracks {
            t.explicit = t.source_item_id == "t3";
        }
        s.apply_delta(src, &d).unwrap();
        let marked = s.track_by_item(src, "t3").unwrap().unwrap();
        assert!(marked.explicit);
        assert_eq!(s.explicit_track_ids().unwrap().len(), 1);
        // Shown while the profile doesn't hide them.
        assert_eq!(s.tracks(TrackSort::Title, ALL).unwrap().len(), 3);
        s.set_hide_explicit(true);
        let album = &s.albums(AlbumSort::Title, ALL).unwrap()[0];
        assert_eq!(album.track_count, 2);
        let titles = |rows: Vec<TrackRow>| rows.into_iter().map(|t| t.id).collect::<Vec<_>>();
        assert!(!titles(s.album_tracks(album.id).unwrap()).contains(&marked.id));
        assert!(!titles(s.tracks(TrackSort::Title, ALL).unwrap()).contains(&marked.id));
        assert!(!titles(s.genre_tracks("Ambient", ALL).unwrap()).contains(&marked.id));
        assert_eq!(s.genres().unwrap()[0].track_count, 2);
        let pl = &s.playlists(ALL).unwrap()[0];
        assert!(
            s.playlist_entries(pl.id)
                .unwrap()
                .iter()
                .all(|e| e.track.as_ref().is_none_or(|t| t.id != marked.id))
        );
        let found = s
            .search(
                "count the",
                &crate::SearchLimits {
                    songs: 5,
                    albums: 5,
                    artists: 5,
                    playlists: 5,
                    lyrics: 5,
                },
                2,
            )
            .unwrap();
        assert!(found.songs.iter().all(|t| t.id != marked.id));
        s.like(&marked.song_key, 1).unwrap();
        assert!(s.liked_songs(0, 10).unwrap().is_empty());
        // A full sync that no longer marks it: shown again.
        for t in &mut d.tracks {
            t.explicit = false;
        }
        s.apply_delta(src, &d).unwrap();
        assert!(s.explicit_track_ids().unwrap().is_empty());
        assert_eq!(s.liked_songs(0, 10).unwrap().len(), 1);
    }

    #[test]
    fn an_album_plays_in_track_order() {
        let (s, _) = store();
        let album = &s.albums(AlbumSort::Title, ALL).unwrap()[0];
        let titles: Vec<String> = s
            .album_tracks(album.id)
            .unwrap()
            .into_iter()
            .map(|t| t.title)
            .collect();
        assert_eq!(titles, ["Slow Tide", "Paper Lanterns", "Count the Hours"]);
    }

    #[test]
    fn songs_page_and_sort() {
        let (s, _) = store();
        let first_two: Vec<String> = s
            .tracks(
                TrackSort::Title,
                Page {
                    offset: 0,
                    limit: 2,
                },
            )
            .unwrap()
            .into_iter()
            .map(|t| t.title)
            .collect();
        assert_eq!(first_two, ["Count the Hours", "Paper Lanterns"]);
        let recent = s.tracks(TrackSort::RecentlyAdded, ALL).unwrap();
        assert_eq!(recent[0].title, "Count the Hours");
    }

    /// Plan section 8: a song its source gives no ReplayGain comes with its sound
    /// analysis, and with its album's once every song of the album has one.
    #[test]
    fn a_song_without_replay_gain_comes_with_its_measured_loudness() {
        let (s, src) = store_with_source();
        let mut delta = sample_delta();
        for t in &mut delta.tracks {
            t.track_gain_db = None;
            t.album_gain_db = None;
        }
        // One song keeps its source's gain.
        delta.tracks[0].track_gain_db = Some(-6.5);
        s.apply_delta(src, &delta).unwrap();
        let all = s.tracks(TrackSort::Title, ALL).unwrap();
        assert!(
            all.iter()
                .all(|t| t.measured_profile.is_none() && t.measured_album.is_none())
        );
        let album = all[0].album_id.unwrap();
        let songs = s.album_tracks(album).unwrap();
        assert!(songs.len() > 1);
        let measure = |key: &str, state: &str, byte: u8| {
            s.put_sound(&crate::SoundRow {
                song_key: key.into(),
                version: 1,
                state: state.into(),
                reason: None,
                profile: (state == "ok").then(|| vec![byte, 0xab]),
                model: None,
                embedding: None,
                analysed_utc_ms: 1,
            })
            .unwrap();
        };
        let tagged = delta.tracks[0].source_item_id.as_str();
        let (last, first): (Vec<_>, Vec<_>) = songs
            .iter()
            .partition(|t| t.source_item_id != tagged && t.id == songs.last().unwrap().id);
        // Every song but the last: each has its own measure, the album none yet.
        for t in &first {
            measure(&t.song_key, "ok", 1);
        }
        measure(&last[0].song_key, "unavailable", 0);
        for t in s.album_tracks(album).unwrap() {
            let untagged = t.source_item_id != tagged;
            let measured = untagged && t.id != last[0].id;
            assert_eq!(t.measured_profile.is_some(), measured, "{}", t.title);
            assert_eq!(t.measured_album, None, "{}", t.title);
        }
        // All of them: the album's too, from every song, the tagged one included.
        measure(&last[0].song_key, "ok", 1);
        for t in s.album_tracks(album).unwrap() {
            if t.source_item_id == tagged {
                assert_eq!((t.measured_profile, t.measured_album), (None, None));
            } else {
                assert_eq!(t.measured_profile, Some(vec![1, 0xab]));
                let profiles = t.measured_album.expect("every song is measured");
                assert_eq!(profiles.split(',').count(), songs.len());
                assert!(profiles.split(',').all(|p| p == "01AB"), "{profiles}");
            }
        }
    }

    /// Request android-0001: Most played and Fewest skips come from the play log, ties
    /// by title; a play still going counts for nothing.
    #[test]
    fn songs_and_albums_sort_by_listening() {
        let (s, src) = store();
        let key = |item: &str| s.track_by_item(src, item).unwrap().unwrap().song_key;
        // Slow Tide: two plays. Paper Lanterns: one play and one early skip.
        for (n, item, listened, signal) in [
            (1, "t1", 200_000, "finished"),
            (2, "t1", 40_000, "skippedLate"),
            (3, "t2", 200_000, "finished"),
            (4, "t2", 5_000, "skippedEarly"),
            (5, "t3", 5_000, "accident"),
        ] {
            let mut e = crate::playlog::tests::event(&format!("e{n}"), &format!("{n}"));
            e.song_key = key(item);
            e.listened_ms = listened;
            e.end_reason = "skipped".into();
            e.signal = Some(signal.into());
            s.insert_play_event(&e).unwrap();
        }
        let mut going = crate::playlog::tests::event("e6", "6");
        going.song_key = key("t3");
        going.listened_ms = 100_000;
        s.insert_play_event(&going).unwrap();

        let titles = |sort| -> Vec<String> {
            s.tracks(sort, ALL)
                .unwrap()
                .into_iter()
                .map(|t| t.title)
                .collect()
        };
        assert_eq!(
            titles(TrackSort::MostPlayed),
            ["Slow Tide", "Paper Lanterns", "Count the Hours"]
        );
        assert_eq!(
            titles(TrackSort::FewestSkips),
            ["Count the Hours", "Slow Tide", "Paper Lanterns"]
        );
        for sort in [AlbumSort::MostPlayed, AlbumSort::FewestSkips] {
            let albums = s.albums(sort, ALL).unwrap();
            assert_eq!(albums.len(), 1);
            assert_eq!(albums[0].track_count, 3);
        }
    }

    #[test]
    fn artist_pages_show_their_albums_and_songs() {
        let (s, _) = store();
        let artist = &s.artists(ALL).unwrap()[0];
        assert_eq!(artist.name, "Ember Cove");
        assert_eq!(artist.album_count, 1);
        assert_eq!(s.artist_albums(artist.id).unwrap().len(), 1);
        assert_eq!(s.artist_tracks(artist.id, ALL).unwrap().len(), 3);
    }

    #[test]
    fn playlists_keep_order_and_show_missing_songs() {
        let (s, src) = store();
        let pl = &s.playlists(ALL).unwrap()[0];
        assert_eq!(pl.name, "Evening Drive");
        assert_eq!(pl.track_count, 2);
        let entries = s.playlist_entries(pl.id).unwrap();
        assert_eq!(entries[0].track.as_ref().unwrap().title, "Count the Hours");
        s.apply_delta(
            src,
            &encore_sources::LibraryDelta {
                removed_item_ids: vec!["t3".into()],
                favorite_item_ids: None,
                play_counts: None,
                ..Default::default()
            },
        )
        .unwrap();
        let entries = s.playlist_entries(pl.id).unwrap();
        assert_eq!(entries.len(), 2);
        assert!(entries[0].track.is_none());
        assert_eq!(entries[0].track_item_id, "t3");
    }

    #[test]
    fn a_playlist_cover_takes_the_first_song_of_each_album() {
        let (s, src) = store();
        let pl = s.playlists(ALL).unwrap()[0].id;
        let entries = s.playlist_entries(pl).unwrap();
        // t3 and t1 are one album: one cover, the first in the playlist's order.
        let first = entries[0].track.as_ref().unwrap().id;
        assert_eq!(s.playlist_album_firsts(pl).unwrap(), vec![first]);
        // Songs with no album each count as their own.
        s.conn
            .execute("UPDATE tracks SET album_id = NULL", [])
            .unwrap();
        let both: Vec<i64> = entries
            .iter()
            .map(|e| e.track.as_ref().unwrap().id)
            .collect();
        assert_eq!(s.playlist_album_firsts(pl).unwrap(), both);
        // A song that left the library gives no cover.
        s.apply_delta(
            src,
            &encore_sources::LibraryDelta {
                removed_item_ids: vec!["t3".into()],
                favorite_item_ids: None,
                play_counts: None,
                ..Default::default()
            },
        )
        .unwrap();
        assert_eq!(s.playlist_album_firsts(pl).unwrap(), vec![both[1]]);
        assert!(s.playlist_album_firsts(-1).unwrap().is_empty());
    }

    #[test]
    fn genres_count_songs() {
        let (s, _) = store();
        assert_eq!(
            s.genres().unwrap(),
            vec![GenreRow {
                name: "Ambient".into(),
                track_count: 3
            }]
        );
        assert_eq!(s.genre_tracks("ambient", ALL).unwrap().len(), 3);
    }

    #[test]
    fn missing_items_say_not_found() {
        let (s, src) = store();
        assert!(matches!(s.album(999), Err(crate::StoreError::NotFound(_))));
        assert!(s.track_by_item(src, "nope").unwrap().is_none());
        assert_eq!(s.track_count(src).unwrap(), 3);
    }
}
