//! Library sync for Jellyfin (plan section 4: deltas, not rescans).
//!
//! - First sync: every artist, album, song and playlist, page by page.
//! - Later syncs: only items saved since the cursor (`minDateLastSaved`), plus an
//!   ID-only listing to find what was removed, plus every playlist again (they are
//!   few, and an edit to a playlist's songs is not guaranteed to touch its date).
//! - The cursor is the server's own clock (its HTTP `Date` header) when the sync
//!   began, minus a margin, so a wrong clock on the phone cannot skip changes and
//!   an item saved while the sync ran is fetched again next time. Jellyfin does not
//!   return `DateLastSaved` on items (it is not in BaseItemDto in 12.0), so the
//!   newest-item approach is not available; the recording showed this.

use std::collections::HashSet;

use super::client::JellyfinClient;
use super::dto::BaseItem;
use super::map;
use super::time::format_utc;
use crate::error::Result;
use crate::model::{Cursor, LibraryDelta, SourceLibrary};

/// How far before the server's clock at the start the next delta begins.
pub const CURSOR_MARGIN_MS: i64 = 60_000;

/// Progress for "Indexing 3,200 of 12,480" (board 18).
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct SyncProgress {
    pub done: u64,
    pub total: u64,
}

const FIELDS: &str = "SortName,Genres,ProviderIds,DateCreated";
/// Emby's songs also say where their lyrics are (ADR core-0022): it has no
/// `HasLyrics`.
const EMBY_SONG_FIELDS: &str = "SortName,Genres,ProviderIds,DateCreated,MediaStreams";

struct Pager<'a> {
    client: &'a JellyfinClient,
    page_size: u32,
    /// The server's clock on the first reply of this sync.
    started_at: Option<i64>,
    done: u64,
    total: u64,
}

impl Pager<'_> {
    /// Every item of `kind`, optionally only those saved since `since`, and only those
    /// under the library `parent`.
    async fn all(
        &mut self,
        kind: &str,
        since: Option<&str>,
        parent: Option<&str>,
        progress: &(dyn Fn(SyncProgress) + Send + Sync),
    ) -> Result<Vec<BaseItem>> {
        let mut out = Vec::new();
        let mut start: u64 = 0;
        let limit = self.page_size.to_string();
        let mut counted = false;
        let fields = if self.client.emby() && kind == "Audio" {
            EMBY_SONG_FIELDS
        } else {
            FIELDS
        };
        loop {
            let start_s = start.to_string();
            let mut q: Vec<(&str, &str)> = vec![
                ("includeItemTypes", kind),
                ("recursive", "true"),
                ("fields", fields),
                ("enableImageTypes", "Primary"),
                ("imageTypeLimit", "1"),
                ("enableUserData", "false"),
                ("enableTotalRecordCount", "true"),
                ("sortBy", "SortName"),
                ("sortOrder", "Ascending"),
                ("startIndex", start_s.as_str()),
                ("limit", limit.as_str()),
            ];
            if let Some(s) = since {
                q.push(("minDateLastSaved", s));
            }
            if let Some(p) = parent {
                q.push(("parentId", p));
            }
            let page = self.client.items(&q).await?;
            if self.started_at.is_none() {
                self.started_at = page.server_date_utc_ms;
            }
            if !counted {
                self.total += page.total_record_count.unwrap_or(0).max(0) as u64;
                counted = true;
            }
            let items = page.items.unwrap_or_default();
            let n = items.len() as u64;
            out.extend(items);
            self.done += n;
            progress(SyncProgress {
                done: self.done,
                total: self.total.max(self.done),
            });
            start += n;
            let total = page.total_record_count.unwrap_or(0).max(0) as u64;
            if n == 0 || start >= total {
                break;
            }
        }
        Ok(out)
    }

    /// [`Pager::all`] across the chosen libraries (None: the whole server), each item
    /// once.
    async fn chosen(
        &mut self,
        kind: &str,
        since: Option<&str>,
        parents: Option<&[String]>,
        progress: &(dyn Fn(SyncProgress) + Send + Sync),
    ) -> Result<Vec<BaseItem>> {
        let Some(parents) = parents else {
            return self.all(kind, since, None, progress).await;
        };
        let mut out = Vec::new();
        let mut seen: HashSet<String> = HashSet::new();
        for parent in parents {
            for item in self.all(kind, since, Some(parent), progress).await? {
                if item.id.as_ref().is_some_and(|id| seen.insert(id.clone())) {
                    out.push(item);
                }
            }
        }
        Ok(out)
    }

    /// The IDs of everything of `kinds` on the server now (under `parent`), for finding
    /// removals.
    async fn all_ids(&mut self, kinds: &str, parent: Option<&str>) -> Result<HashSet<String>> {
        let mut ids = HashSet::new();
        let mut start: u64 = 0;
        let limit = (self.page_size * 4).to_string();
        loop {
            let start_s = start.to_string();
            let mut q: Vec<(&str, &str)> = vec![
                ("includeItemTypes", kinds),
                ("recursive", "true"),
                ("enableImages", "false"),
                ("enableUserData", "false"),
                ("enableTotalRecordCount", "true"),
                ("sortBy", "SortName"),
                ("startIndex", start_s.as_str()),
                ("limit", limit.as_str()),
            ];
            if let Some(p) = parent {
                q.push(("parentId", p));
            }
            let page = self.client.items(&q).await?;
            let items = page.items.unwrap_or_default();
            let n = items.len() as u64;
            ids.extend(items.into_iter().filter_map(|i| i.id));
            start += n;
            if n == 0 || start >= page.total_record_count.unwrap_or(0).max(0) as u64 {
                break;
            }
        }
        Ok(ids)
    }
}

/// The views that can hold music: music libraries, and mixed ones (no collection type).
async fn music_views(client: &JellyfinClient) -> Result<Vec<BaseItem>> {
    Ok(client
        .views()
        .await?
        .items
        .unwrap_or_default()
        .into_iter()
        .filter(|v| {
            v.id.is_some()
                && v.collection_type
                    .as_deref()
                    .is_none_or(|t| t.eq_ignore_ascii_case("music"))
        })
        .collect())
}

/// The user's music libraries with their song counts. A mixed library is listed only
/// when it holds songs.
pub async fn libraries(client: &JellyfinClient) -> Result<Vec<SourceLibrary>> {
    let mut out = Vec::new();
    for view in music_views(client).await? {
        let Some(id) = view.id else { continue };
        // One item asked for: only the total is wanted.
        let count = client
            .items(&[
                ("includeItemTypes", "Audio"),
                ("recursive", "true"),
                ("enableImages", "false"),
                ("enableUserData", "false"),
                ("enableTotalRecordCount", "true"),
                ("limit", "1"),
                ("parentId", id.as_str()),
            ])
            .await?
            .total_record_count
            .map(|n| n.max(0) as u64);
        if view.collection_type.is_none() && count.unwrap_or(0) == 0 {
            continue;
        }
        out.push(SourceLibrary {
            name: view.name.unwrap_or_else(|| "Music".to_owned()),
            id,
            song_count: count,
        });
    }
    Ok(out)
}

/// Run one sync. `known_ids` are the item IDs already mirrored from this server;
/// `page_size` is `library.syncPageSize`.
pub async fn sync_library(
    client: &JellyfinClient,
    since: Option<&Cursor>,
    known_ids: &HashSet<String>,
    page_size: u32,
    progress: &(dyn Fn(SyncProgress) + Send + Sync),
) -> Result<LibraryDelta> {
    sync_selected(
        client,
        since,
        known_ids,
        page_size,
        &HashSet::new(),
        progress,
    )
    .await
}

/// [`sync_library`] leaving out the libraries in `excluded`: albums and songs come
/// library by library, artists whole (the mirror drops those left without a credit).
pub async fn sync_selected(
    client: &JellyfinClient,
    since: Option<&Cursor>,
    known_ids: &HashSet<String>,
    page_size: u32,
    excluded: &HashSet<String>,
    progress: &(dyn Fn(SyncProgress) + Send + Sync),
) -> Result<LibraryDelta> {
    let parents: Option<Vec<String>> = if excluded.is_empty() {
        None
    } else {
        Some(
            music_views(client)
                .await?
                .into_iter()
                .filter_map(|v| v.id)
                .filter(|id| !excluded.contains(id))
                .collect(),
        )
    };
    let parents = parents.as_deref();
    let mut pager = Pager {
        client,
        page_size: page_size.max(1),
        started_at: None,
        done: 0,
        total: 0,
    };
    let since_s = since.map(|c| c.0.as_str());
    // Limited to some libraries, an artist's first album there may come long after the
    // artist did, so all of them are read each time.
    let artists_since = if parents.is_some() { None } else { since_s };
    let artists = pager
        .all("MusicArtist", artists_since, None, progress)
        .await?;
    let albums = pager
        .chosen("MusicAlbum", since_s, parents, progress)
        .await?;
    let tracks = pager.chosen("Audio", since_s, parents, progress).await?;
    // Playlists: always all of them, with their songs.
    let playlist_items = pager.all("Playlist", None, None, progress).await?;
    let mut playlists = Vec::with_capacity(playlist_items.len());
    for p in &playlist_items {
        let Some(id) = p.id.as_deref() else { continue };
        let entries = client.playlist_items(id).await?.items.unwrap_or_default();
        let entries = if client.emby() {
            // Emby's entry IDs are slots that move (the `emby` module).
            super::emby::entries_of(&entries)
        } else {
            entries.iter().filter_map(map::to_playlist_entry).collect()
        };
        if let Some(pl) = map::to_playlist(p, entries) {
            playlists.push(pl);
        }
    }
    let removed_item_ids = if since.is_some() {
        let now = match parents {
            None => {
                pager
                    .all_ids("Audio,MusicAlbum,MusicArtist,Playlist", None)
                    .await?
            }
            Some(parents) => {
                let mut now = pager.all_ids("MusicArtist,Playlist", None).await?;
                for parent in parents {
                    now.extend(pager.all_ids("Audio,MusicAlbum", Some(parent)).await?);
                }
                now
            }
        };
        let mut gone: Vec<String> = known_ids
            .iter()
            .filter(|id| !now.contains(*id))
            .cloned()
            .collect();
        gone.sort();
        gone
    } else {
        Vec::new()
    };
    // Favourites are user data, not part of the delta: the whole set each sync.
    // If they can't be read, likes stay as they are (None), the sync still counts.
    let favorite_item_ids = client.favorite_ids(page_size.max(1) * 4).await.ok();
    // Play counts from other apps: the smart-picks prior. Optional in the same way.
    let play_counts = client.play_counts(page_size.max(1) * 4).await.ok();
    // Without a server clock the next sync is a full one: slower, never wrong.
    let cursor = pager
        .started_at
        .map(|ms| Cursor(format_utc(ms - CURSOR_MARGIN_MS)));
    Ok(LibraryDelta {
        full: since.is_none(),
        playlists_complete: false,
        artists: artists.iter().filter_map(map::to_artist).collect(),
        albums: albums.iter().filter_map(map::to_album).collect(),
        tracks: if client.emby() {
            tracks.iter().filter_map(super::emby::to_track).collect()
        } else {
            tracks.iter().filter_map(map::to_track).collect()
        },
        playlists,
        removed_item_ids,
        favorite_item_ids,
        play_counts,
        cursor,
    })
}
