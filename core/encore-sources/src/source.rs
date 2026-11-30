//! The `MediaSource` trait (plan section 4). The core only talks to sources through
//! it, so a new server type is a new adapter and no UI change.
//!
//! Signing in is not part of the trait: every server type asks for different
//! credentials, so each adapter has its own connect flow and then hands the core a
//! `MediaSource` for the signed-in account.

use std::collections::HashSet;
use std::fmt;

use crate::error::Result;
use crate::jellyfin::{
    self, ArtworkInfo, Flavor, JellyfinClient, RawLyrics, StreamInfo, StreamRequest, SyncProgress,
};
use crate::model::{
    Capabilities, Cursor, EditOutcome, LibraryDelta, PlaylistEntry, ServerEdit, SourceKind,
    SourceLibrary,
};
use crate::plex::{self, PlexClient};
use crate::subsonic::{self, SubsonicClient};
use crate::transport::{BoxFuture, Downloaded, Progress};

pub trait MediaSource: Send + Sync + fmt::Debug {
    fn kind(&self) -> SourceKind;
    fn capabilities(&self) -> Capabilities;
    /// Everything new or changed since `since` (everything when None), and what was
    /// removed among `known_ids`.
    fn sync_library<'a>(
        &'a self,
        since: Option<&'a Cursor>,
        known_ids: &'a HashSet<String>,
        page_size: u32,
        progress: &'a (dyn Fn(SyncProgress) + Send + Sync),
    ) -> BoxFuture<'a, Result<LibraryDelta>>;
    /// The server's music libraries, for choosing which to include. Empty for a source
    /// that has none to choose between (the device's own music).
    fn libraries<'a>(&'a self) -> BoxFuture<'a, Result<Vec<SourceLibrary>>> {
        Box::pin(async { Ok(Vec::new()) })
    }
    /// [`MediaSource::sync_library`] leaving out the libraries in `excluded` (their IDs;
    /// empty: everything, with the same requests as `sync_library`).
    fn sync_selected<'a>(
        &'a self,
        since: Option<&'a Cursor>,
        known_ids: &'a HashSet<String>,
        page_size: u32,
        excluded: &'a HashSet<String>,
        progress: &'a (dyn Fn(SyncProgress) + Send + Sync),
    ) -> BoxFuture<'a, Result<LibraryDelta>> {
        let _ = excluded;
        self.sync_library(since, known_ids, page_size, progress)
    }
    fn stream_info(&self, item_id: &str, req: &StreamRequest) -> Result<StreamInfo>;
    fn artwork(&self, item_id: &str, size_px: u32) -> Result<ArtworkInfo>;
    fn lyrics<'a>(&'a self, item_id: &'a str) -> BoxFuture<'a, Result<Option<RawLyrics>>>;
    /// The cover as PNG for colour sampling, at most size_px on its longer side;
    /// None when there is no cover.
    fn cover_png<'a>(
        &'a self,
        item_id: &'a str,
        size_px: u32,
        tag: Option<&'a str>,
    ) -> BoxFuture<'a, Result<Option<Vec<u8>>>>;
    /// Send one playlist or favourite write.
    fn edit<'a>(&'a self, edit: &'a ServerEdit) -> BoxFuture<'a, Result<EditOutcome>>;
    /// A playlist's songs as the server has them now, with their entry IDs.
    fn playlist_entries<'a>(
        &'a self,
        playlist_id: &'a str,
    ) -> BoxFuture<'a, Result<Vec<PlaylistEntry>>>;
    /// Save a song to a file (Phase 8), resuming a kept part where possible.
    fn download<'a>(
        &'a self,
        item_id: &'a str,
        req: &'a StreamRequest,
        to: &'a std::path::Path,
        resume_from: u64,
        progress: Progress<'a>,
        cancel: &'a std::sync::atomic::AtomicBool,
    ) -> BoxFuture<'a, Result<Downloaded>>;
    /// The cover's bytes at a size, for showing a downloaded album offline.
    fn artwork_bytes<'a>(
        &'a self,
        item_id: &'a str,
        size_px: u32,
    ) -> BoxFuture<'a, Result<Option<Vec<u8>>>>;
}

/// A signed-in Jellyfin account, or an Emby one: the client's `Flavor` says which
/// (ADR core-0022), and the kind and capabilities follow it.
#[derive(Debug)]
pub struct JellyfinSource {
    pub client: JellyfinClient,
    pub quick_connect: bool,
}

impl MediaSource for JellyfinSource {
    fn kind(&self) -> SourceKind {
        match self.client.flavor() {
            Flavor::Jellyfin => SourceKind::Jellyfin,
            Flavor::Emby => SourceKind::Emby,
        }
    }

    fn capabilities(&self) -> Capabilities {
        match self.client.flavor() {
            Flavor::Jellyfin => jellyfin::capabilities(self.quick_connect),
            Flavor::Emby => jellyfin::emby_capabilities(),
        }
    }

    fn sync_library<'a>(
        &'a self,
        since: Option<&'a Cursor>,
        known_ids: &'a HashSet<String>,
        page_size: u32,
        progress: &'a (dyn Fn(SyncProgress) + Send + Sync),
    ) -> BoxFuture<'a, Result<LibraryDelta>> {
        Box::pin(jellyfin::sync_library(
            &self.client,
            since,
            known_ids,
            page_size,
            progress,
        ))
    }

    fn libraries<'a>(&'a self) -> BoxFuture<'a, Result<Vec<SourceLibrary>>> {
        Box::pin(jellyfin::libraries(&self.client))
    }

    fn sync_selected<'a>(
        &'a self,
        since: Option<&'a Cursor>,
        known_ids: &'a HashSet<String>,
        page_size: u32,
        excluded: &'a HashSet<String>,
        progress: &'a (dyn Fn(SyncProgress) + Send + Sync),
    ) -> BoxFuture<'a, Result<LibraryDelta>> {
        Box::pin(jellyfin::sync_selected(
            &self.client,
            since,
            known_ids,
            page_size,
            excluded,
            progress,
        ))
    }

    fn stream_info(&self, item_id: &str, req: &StreamRequest) -> Result<StreamInfo> {
        self.client.stream(item_id, req)
    }

    fn artwork(&self, item_id: &str, size_px: u32) -> Result<ArtworkInfo> {
        self.client.artwork(item_id, size_px)
    }

    fn lyrics<'a>(&'a self, item_id: &'a str) -> BoxFuture<'a, Result<Option<RawLyrics>>> {
        Box::pin(self.client.lyrics(item_id))
    }

    fn cover_png<'a>(
        &'a self,
        item_id: &'a str,
        size_px: u32,
        tag: Option<&'a str>,
    ) -> BoxFuture<'a, Result<Option<Vec<u8>>>> {
        Box::pin(self.client.cover_png(item_id, size_px, tag))
    }

    fn edit<'a>(&'a self, edit: &'a ServerEdit) -> BoxFuture<'a, Result<EditOutcome>> {
        Box::pin(self.client.edit(edit))
    }

    fn playlist_entries<'a>(
        &'a self,
        playlist_id: &'a str,
    ) -> BoxFuture<'a, Result<Vec<PlaylistEntry>>> {
        Box::pin(async move {
            if self.client.flavor() == Flavor::Emby {
                return self.client.emby_playlist_entries(playlist_id).await;
            }
            let page = self.client.playlist_items(playlist_id).await?;
            Ok(page
                .items
                .unwrap_or_default()
                .iter()
                .filter_map(jellyfin::map::to_playlist_entry)
                .collect())
        })
    }

    fn download<'a>(
        &'a self,
        item_id: &'a str,
        req: &'a StreamRequest,
        to: &'a std::path::Path,
        resume_from: u64,
        progress: Progress<'a>,
        cancel: &'a std::sync::atomic::AtomicBool,
    ) -> BoxFuture<'a, Result<Downloaded>> {
        Box::pin(
            self.client
                .download(item_id, req, to, resume_from, progress, cancel),
        )
    }

    fn artwork_bytes<'a>(
        &'a self,
        item_id: &'a str,
        size_px: u32,
    ) -> BoxFuture<'a, Result<Option<Vec<u8>>>> {
        Box::pin(self.client.artwork_bytes(item_id, size_px))
    }
}

/// A signed-in Subsonic account (Navidrome, gonic, Airsonic...; ADR core-0021).
#[derive(Debug)]
pub struct SubsonicSource {
    pub client: SubsonicClient,
}

impl SubsonicSource {
    /// Whether the library changed since the sync that returned `since` (the
    /// server's `lastModified`); a full sync is only worth running when it did, or on
    /// a pull to refresh.
    pub async fn library_changed(&self, since: Option<&Cursor>) -> Result<bool> {
        subsonic::library_changed(&self.client, since).await
    }
}

impl MediaSource for SubsonicSource {
    fn kind(&self) -> SourceKind {
        SourceKind::Subsonic
    }

    fn capabilities(&self) -> Capabilities {
        subsonic::capabilities()
    }

    fn sync_library<'a>(
        &'a self,
        since: Option<&'a Cursor>,
        known_ids: &'a HashSet<String>,
        page_size: u32,
        progress: &'a (dyn Fn(SyncProgress) + Send + Sync),
    ) -> BoxFuture<'a, Result<LibraryDelta>> {
        Box::pin(subsonic::sync_library(
            &self.client,
            since,
            known_ids,
            page_size,
            progress,
        ))
    }

    fn libraries<'a>(&'a self) -> BoxFuture<'a, Result<Vec<SourceLibrary>>> {
        Box::pin(subsonic::libraries(&self.client))
    }

    fn sync_selected<'a>(
        &'a self,
        since: Option<&'a Cursor>,
        known_ids: &'a HashSet<String>,
        page_size: u32,
        excluded: &'a HashSet<String>,
        progress: &'a (dyn Fn(SyncProgress) + Send + Sync),
    ) -> BoxFuture<'a, Result<LibraryDelta>> {
        Box::pin(subsonic::sync_selected(
            &self.client,
            since,
            known_ids,
            page_size,
            excluded,
            progress,
        ))
    }

    fn stream_info(&self, item_id: &str, req: &StreamRequest) -> Result<StreamInfo> {
        self.client.stream(item_id, req)
    }

    fn artwork(&self, item_id: &str, size_px: u32) -> Result<ArtworkInfo> {
        self.client.artwork(item_id, size_px)
    }

    fn lyrics<'a>(&'a self, item_id: &'a str) -> BoxFuture<'a, Result<Option<RawLyrics>>> {
        Box::pin(self.client.lyrics(item_id))
    }

    fn cover_png<'a>(
        &'a self,
        item_id: &'a str,
        size_px: u32,
        tag: Option<&'a str>,
    ) -> BoxFuture<'a, Result<Option<Vec<u8>>>> {
        Box::pin(self.client.cover_png(item_id, size_px, tag))
    }

    fn edit<'a>(&'a self, edit: &'a ServerEdit) -> BoxFuture<'a, Result<EditOutcome>> {
        Box::pin(self.client.edit(edit))
    }

    fn playlist_entries<'a>(
        &'a self,
        playlist_id: &'a str,
    ) -> BoxFuture<'a, Result<Vec<PlaylistEntry>>> {
        Box::pin(self.client.playlist_entries(playlist_id))
    }

    fn download<'a>(
        &'a self,
        item_id: &'a str,
        req: &'a StreamRequest,
        to: &'a std::path::Path,
        resume_from: u64,
        progress: Progress<'a>,
        cancel: &'a std::sync::atomic::AtomicBool,
    ) -> BoxFuture<'a, Result<Downloaded>> {
        Box::pin(
            self.client
                .download(item_id, req, to, resume_from, progress, cancel),
        )
    }

    fn artwork_bytes<'a>(
        &'a self,
        item_id: &'a str,
        size_px: u32,
    ) -> BoxFuture<'a, Result<Option<Vec<u8>>>> {
        Box::pin(self.client.artwork_bytes(item_id, size_px))
    }
}

/// A signed-in Plex Media Server (ADR core-0023).
#[derive(Debug)]
pub struct PlexSource {
    pub client: PlexClient,
}

impl PlexSource {
    /// Whether any music library changed since the sync that returned `since`.
    pub async fn library_changed(&self, since: Option<&Cursor>) -> Result<bool> {
        plex::library_changed(&self.client, since).await
    }
}

impl MediaSource for PlexSource {
    fn kind(&self) -> SourceKind {
        SourceKind::Plex
    }

    fn capabilities(&self) -> Capabilities {
        plex::capabilities()
    }

    fn sync_library<'a>(
        &'a self,
        since: Option<&'a Cursor>,
        known_ids: &'a HashSet<String>,
        page_size: u32,
        progress: &'a (dyn Fn(SyncProgress) + Send + Sync),
    ) -> BoxFuture<'a, Result<LibraryDelta>> {
        Box::pin(plex::sync_library(
            &self.client,
            since,
            known_ids,
            page_size,
            progress,
        ))
    }

    fn libraries<'a>(&'a self) -> BoxFuture<'a, Result<Vec<SourceLibrary>>> {
        Box::pin(plex::libraries(&self.client))
    }

    fn sync_selected<'a>(
        &'a self,
        since: Option<&'a Cursor>,
        known_ids: &'a HashSet<String>,
        page_size: u32,
        excluded: &'a HashSet<String>,
        progress: &'a (dyn Fn(SyncProgress) + Send + Sync),
    ) -> BoxFuture<'a, Result<LibraryDelta>> {
        Box::pin(plex::sync_selected(
            &self.client,
            since,
            known_ids,
            page_size,
            excluded,
            progress,
        ))
    }

    fn stream_info(&self, item_id: &str, req: &StreamRequest) -> Result<StreamInfo> {
        self.client.stream(item_id, req)
    }

    fn artwork(&self, item_id: &str, size_px: u32) -> Result<ArtworkInfo> {
        self.client.artwork(item_id, size_px)
    }

    fn lyrics<'a>(&'a self, item_id: &'a str) -> BoxFuture<'a, Result<Option<RawLyrics>>> {
        Box::pin(self.client.lyrics(item_id))
    }

    fn cover_png<'a>(
        &'a self,
        item_id: &'a str,
        size_px: u32,
        tag: Option<&'a str>,
    ) -> BoxFuture<'a, Result<Option<Vec<u8>>>> {
        Box::pin(self.client.cover_png(item_id, size_px, tag))
    }

    fn edit<'a>(&'a self, edit: &'a ServerEdit) -> BoxFuture<'a, Result<EditOutcome>> {
        Box::pin(self.client.edit(edit))
    }

    fn playlist_entries<'a>(
        &'a self,
        playlist_id: &'a str,
    ) -> BoxFuture<'a, Result<Vec<PlaylistEntry>>> {
        Box::pin(self.client.playlist_entries(playlist_id))
    }

    fn download<'a>(
        &'a self,
        item_id: &'a str,
        req: &'a StreamRequest,
        to: &'a std::path::Path,
        resume_from: u64,
        progress: Progress<'a>,
        cancel: &'a std::sync::atomic::AtomicBool,
    ) -> BoxFuture<'a, Result<Downloaded>> {
        Box::pin(
            self.client
                .download(item_id, req, to, resume_from, progress, cancel),
        )
    }

    fn artwork_bytes<'a>(
        &'a self,
        item_id: &'a str,
        size_px: u32,
    ) -> BoxFuture<'a, Result<Option<Vec<u8>>>> {
        Box::pin(self.client.artwork_bytes(item_id, size_px))
    }
}
