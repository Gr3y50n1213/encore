//! The Encore core for Dart (Windows and Linux): the same calls as `EncoreCore`
//! in Swift and Kotlin (docs/core/CORE-API.md), wrapped for flutter_rust_bridge.
//!
//! Types are the core's own, re-exported, with `#[frb(mirror)]` placeholders that
//! flutter_rust_bridge reads to generate the Dart classes. A placeholder that does
//! not match its type exactly fails to compile, so the two cannot drift apart.
//! Errors arrive as one `ApiError` with a `kind`, because Dart mirrors cannot carry
//! data inside enum variants.

#![allow(dead_code)] // the mirror placeholders are read by the code generator only

use std::sync::Arc;

use flutter_rust_bridge::frb;

pub use encore_core::api::{
    Adventurousness, ArtworkPalette, CompanionDevice, DropPreview, DropRefusal, DropTarget,
    DropTargetKind, EditResult, ExportSummary, GuestSession, HiddenMix, Home, InterruptionKind,
    LyricBackground, LyricGap, LyricLine, LyricMatch, LyricSide, LyricWord, LyricsFormat,
    LyricsOrigin, LyricsSync, MixKind, MixPage, MixShelf, MixSong, MixState, MixSummary, MoodTile,
    NotInterestedItem, NotInterestedReason, PaletteScheme, PaletteSwatch, PickReason, RadioSeed,
    ReasonKind, SentEdits, ShelfStat, Singer, SingerKind, SkipOrigin, SkipTarget, SongLyrics,
    SuggestionStats, TimeOfDay, WhyThisSong,
};
pub use encore_core::api::{
    AlbumDetail, AlbumSort, AlbumSummary, ArtistDetail, ArtistSummary, ArtworkOf, ArtworkRequest,
    ChosenBy, CoreConfig, CoreEvent, CredentialKey, EncoreError, EndReason, ErrorKind, EventKind,
    GenreSummary, HttpHeader, ListeningMode, Network, PlaylistDetail, PlaylistEntry,
    PlaylistSummary, PreviousResult, ProfileSummary, QueueEntry, QueueState, QuickConnectStart,
    RemoteChange, RepeatMode, ResultKind, SearchResults, ServerCheck, ServerKind, ServerRow,
    SignedIn, Song, SongOrigin, SongSort, SourceToken, StartedFrom, StreamInfo, StreamQuality,
    SyncResult, SyncState, SyncStatus, TopResult, TranscodeCodec,
};
use encore_core::api::{CoreListener, EncoreCore};
pub use encore_core::api::{
    DeviceState, HandoffInfo, OutputDevice, OutputDevices, OutputState, RemoteCommand,
    RemoteCommandKind, RemoteQueue, RemoteQueueItem, RemoteSong,
};
pub use encore_core::api::{
    DownloadKind, DownloadMarks, DownloadProgress, DownloadRun, DownloadSettings, DownloadState,
    DownloadStop, DownloadTarget, DownloadedItem, DownloadsOverview,
};
pub use encore_core::api::{
    MixRef, MixRefKind, WidgetAlbum, WidgetMix, WidgetPalette, WidgetPrivacy, WidgetSnapshot,
    WidgetSong,
};
pub use encore_core::api::{PowerState, SoundRun, SoundSettings, SoundStatus, SoundStop};
// The Plex link (stage D3 of the desktop app).
pub use encore_core::api::{PlexLinkStart, PlexServerChoice};
// API 16.
pub use encore_core::api::FoundCompanion;
pub use encore_core::api::{ContactedAddress, RemovedSong, ServerHealth};
// API 17: Made for you's and the recap's switches (stage D5 of the desktop app).
pub use encore_core::api::MixSettings;

#[frb(mirror(MixSettings))]
pub struct _MixSettings {
    pub enabled: bool,
    pub refresh_hour: u32,
}

#[frb(mirror(RemovedSong))]
pub struct _RemovedSong {
    pub song_key: String,
    pub title: String,
    pub artist: String,
    pub album: Option<String>,
    pub removed_utc_ms: i64,
}

#[frb(mirror(ServerHealth))]
pub struct _ServerHealth {
    pub source_id: i64,
    pub ok: bool,
    pub kind: Option<ErrorKind>,
    pub reason: Option<String>,
    pub checked_utc_ms: i64,
}

#[frb(mirror(ContactedAddress))]
pub struct _ContactedAddress {
    pub address: String,
    pub count: i64,
    pub last_utc_ms: i64,
}
pub use encore_core::api::{HouseholdLearning, MediaLibrary, ServerProblem, WidgetRecap};

#[frb(mirror(FoundCompanion))]
pub struct _FoundCompanion {
    pub url: String,
    pub name: String,
    pub version: String,
}

#[frb(mirror(ServerProblem))]
pub struct _ServerProblem {
    pub source_id: i64,
    pub kind: ErrorKind,
    pub reason: String,
    pub at_utc_ms: i64,
}

#[frb(mirror(HouseholdLearning))]
pub struct _HouseholdLearning {
    pub available: bool,
    pub enabled: bool,
    pub others: u32,
    pub privacy: String,
}

#[frb(mirror(WidgetRecap))]
pub struct _WidgetRecap {
    pub year: i32,
    pub ready: bool,
    pub top_artist: Option<String>,
    pub minutes: i64,
    pub plays: i64,
    pub pack: Option<String>,
    pub colors: Vec<String>,
}
// API 15.
pub use encore_core::api::{
    ExplicitFilter, ExplicitSource, ListeningState, OnlineLyrics, OnlineLyricsState, PendingDelete,
    PendingDeleteState, ProfileDeletion, RecapProgress, RecapSong,
};
pub use encore_core::api::{
    SleepFadeAction, SleepFadePlan, SleepTimer, SleepTimerMode, SleepTimerSpec,
};

use crate::frb_generated::StreamSink;

// ---------------------------------------------------------------- mirrors

#[frb(mirror(CoreConfig))]
pub struct _CoreConfig {
    pub data_dir: String,
    pub device_id: String,
    pub device_name: String,
    pub platform: String,
}

#[frb(mirror(ServerKind))]
pub enum _ServerKind {
    Jellyfin,
    Subsonic,
    Emby,
    Plex,
}

#[frb(mirror(ServerCheck))]
pub struct _ServerCheck {
    pub kind: ServerKind,
    pub base_url: String,
    pub name: String,
    pub version: String,
    pub server_id: String,
    pub plain_http_on_local_network: bool,
}

#[frb(mirror(QuickConnectStart))]
pub struct _QuickConnectStart {
    pub code: String,
    pub expires_in_seconds: u32,
}

#[frb(mirror(PlexLinkStart))]
pub struct _PlexLinkStart {
    pub code: String,
    pub link_url: String,
    pub auth_url: String,
    pub expires_in_seconds: u32,
}

#[frb(mirror(PlexServerChoice))]
pub struct _PlexServerChoice {
    pub server_id: String,
    pub name: String,
    pub version: String,
    pub owned: bool,
}

#[frb(mirror(SignedIn))]
pub struct _SignedIn {
    pub profile_id: String,
    pub source_id: i64,
    pub credential_key: String,
    pub token: String,
    pub user_name: String,
}

#[frb(mirror(SourceToken))]
pub struct _SourceToken {
    pub source_id: i64,
    pub token: String,
}

#[frb(mirror(CredentialKey))]
pub struct _CredentialKey {
    pub source_id: i64,
    pub key: String,
}

#[frb(mirror(ProfileSummary))]
pub struct _ProfileSummary {
    pub profile_id: String,
    pub display_name: String,
    pub credentials: Vec<CredentialKey>,
    pub initials: String,
    pub avatar_url: Option<String>,
    pub locked: bool,
    pub active: bool,
    pub needs_sign_in: bool,
}

#[frb(mirror(Adventurousness))]
pub enum _Adventurousness {
    Familiar,
    Balanced,
    Adventurous,
}

#[frb(mirror(TimeOfDay))]
pub enum _TimeOfDay {
    Night,
    Morning,
    Afternoon,
    Evening,
}

#[frb(mirror(ReasonKind))]
pub enum _ReasonKind {
    FinishedOften,
    PlayedTogether,
    TimeOfDay,
    YouLikedIt,
    Rediscover,
    SameArtist,
    SameGenre,
    PlayedElsewhere,
    NewToYou,
    RecentlyAdded,
}

#[frb(mirror(PickReason))]
pub struct _PickReason {
    pub kind: ReasonKind,
    pub song: Option<Song>,
    pub count: Option<u32>,
    pub of: Option<u32>,
    pub days: Option<u32>,
    pub time_of_day: Option<TimeOfDay>,
    pub artist: Option<String>,
    pub genre: Option<String>,
}

#[frb(mirror(WhyThisSong))]
pub struct _WhyThisSong {
    pub reasons: Vec<PickReason>,
    pub sounds_like: Vec<Song>,
}

#[frb(mirror(NotInterestedReason))]
pub enum _NotInterestedReason {
    NotMyTaste,
    HeardTooMuch,
    WrongMoment,
}

#[frb(mirror(NotInterestedItem))]
pub struct _NotInterestedItem {
    pub song_id: Option<i64>,
    pub artist: Option<String>,
    pub label: String,
    pub reason: NotInterestedReason,
    pub added_utc_ms: i64,
}

#[frb(mirror(MixState))]
pub enum _MixState {
    Fresh,
    OutOfDate,
    NotEnoughPlays,
    LearningOff,
    Private,
}

#[frb(mirror(MixKind))]
pub enum _MixKind {
    Strongest,
    Second,
    TimeOfDay,
    Drift,
    Stretch,
    Family,
    Starter,
    Mood,
    Capsule,
}

#[frb(mirror(MixSummary))]
pub struct _MixSummary {
    pub mix_id: String,
    pub kind: MixKind,
    pub title: String,
    pub subtitle: String,
    pub cover_song_ids: Vec<i64>,
    pub song_count: u32,
    pub pinned: bool,
    pub made_utc_ms: i64,
}

#[frb(mirror(MixShelf))]
pub struct _MixShelf {
    pub state: MixState,
    pub mixes: Vec<MixSummary>,
    pub plays_so_far: u32,
    pub plays_needed: u32,
    pub made_utc_ms: Option<i64>,
    pub from_companion: bool,
}

#[frb(mirror(Home))]
pub struct _Home {
    pub made_for_you: MixShelf,
    pub rediscover: Vec<Song>,
    pub recently_played: Vec<Song>,
    pub deep_cuts: Vec<Song>,
    pub recently_added: Vec<Song>,
    pub most_played: Vec<Song>,
}

#[frb(mirror(MixSong))]
pub struct _MixSong {
    pub song: Song,
    pub reason: Option<PickReason>,
    pub new_to_you: bool,
}

#[frb(mirror(MixPage))]
pub struct _MixPage {
    pub summary: MixSummary,
    pub songs: Vec<MixSong>,
}

#[frb(mirror(HiddenMix))]
pub struct _HiddenMix {
    pub mix_id: String,
    pub title: String,
    pub subtitle: String,
    pub song_count: u32,
}

#[frb(mirror(MoodTile))]
pub struct _MoodTile {
    pub mix_id: String,
    pub title: String,
    pub song_count: u32,
}

#[frb(mirror(ShelfStat))]
pub struct _ShelfStat {
    pub shelf: String,
    pub plays: u32,
    pub early_skips_per_1000: u32,
    pub finished_per_1000: u32,
    pub artists_per_20_x10: u32,
    pub repeats_per_1000: u32,
}

#[frb(mirror(SuggestionStats))]
pub struct _SuggestionStats {
    pub since_utc_ms: i64,
    pub shelves: Vec<ShelfStat>,
}

#[frb(mirror(RadioSeed))]
pub enum _RadioSeed {
    Song,
    Album,
    Artist,
    Playlist,
}

#[frb(mirror(GuestSession))]
pub struct _GuestSession {
    pub started_utc_ms: i64,
    pub ends_if_idle_utc_ms: i64,
}

#[frb(mirror(ServerRow))]
pub struct _ServerRow {
    pub source_id: i64,
    pub kind: String,
    pub name: String,
    pub base_url: String,
    pub version: Option<String>,
    pub user_name: String,
    pub song_count: u32,
    pub last_sync_utc_ms: Option<i64>,
    pub signed_in: bool,
}

#[frb(mirror(SyncResult))]
pub struct _SyncResult {
    pub source_id: i64,
    pub artists: u32,
    pub albums: u32,
    pub songs: u32,
    pub playlists: u32,
    pub removed: u32,
}

#[frb(mirror(Song))]
pub struct _Song {
    pub id: i64,
    pub source_id: i64,
    pub title: String,
    pub artist: String,
    pub album_artist: String,
    pub album_id: Option<i64>,
    pub album_title: Option<String>,
    pub disc_number: Option<u32>,
    pub track_number: Option<u32>,
    pub duration_ms: i64,
    pub year: Option<i32>,
    pub container: Option<String>,
    pub has_lyrics: bool,
    pub track_gain_db: Option<f64>,
    pub album_gain_db: Option<f64>,
}

#[frb(mirror(AlbumSummary))]
pub struct _AlbumSummary {
    pub id: i64,
    pub title: String,
    pub artist: String,
    pub year: Option<i32>,
    pub song_count: u32,
    pub duration_ms: i64,
    pub date_added_utc_ms: Option<i64>,
    pub has_artwork: bool,
    pub on_device: bool,
}

#[frb(mirror(AlbumDetail))]
pub struct _AlbumDetail {
    pub album: AlbumSummary,
    pub songs: Vec<Song>,
}

#[frb(mirror(ArtistSummary))]
pub struct _ArtistSummary {
    pub id: i64,
    pub name: String,
    pub album_count: u32,
}

#[frb(mirror(ArtistDetail))]
pub struct _ArtistDetail {
    pub artist: ArtistSummary,
    pub albums: Vec<AlbumSummary>,
}

#[frb(mirror(PlaylistSummary))]
pub struct _PlaylistSummary {
    pub id: i64,
    pub name: String,
    pub song_count: u32,
    pub duration_ms: i64,
}

#[frb(mirror(PlaylistEntry))]
pub struct _PlaylistEntry {
    pub position: u32,
    pub song: Option<Song>,
}

#[frb(mirror(PlaylistDetail))]
pub struct _PlaylistDetail {
    pub playlist: PlaylistSummary,
    pub entries: Vec<PlaylistEntry>,
}

#[frb(mirror(GenreSummary))]
pub struct _GenreSummary {
    pub name: String,
    pub song_count: u32,
}

#[frb(mirror(TopResult))]
pub struct _TopResult {
    pub kind: ResultKind,
    pub song: Option<Song>,
    pub album: Option<AlbumSummary>,
    pub artist: Option<ArtistSummary>,
    pub playlist: Option<PlaylistSummary>,
}

#[frb(mirror(SearchResults))]
pub struct _SearchResults {
    pub top: Option<TopResult>,
    pub songs: Vec<Song>,
    pub albums: Vec<AlbumSummary>,
    pub artists: Vec<ArtistSummary>,
    pub playlists: Vec<PlaylistSummary>,
    pub lyrics: Vec<LyricMatch>,
}

#[frb(mirror(ExportSummary))]
pub struct _ExportSummary {
    pub plays: u64,
    pub likes: u64,
    pub playlists: u64,
    pub playlist_songs: u64,
    pub bytes: u64,
}

#[frb(mirror(LyricMatch))]
pub struct _LyricMatch {
    pub song: Song,
    pub line: String,
    pub line_index: u32,
    pub start_ms: Option<i64>,
}

#[frb(mirror(SongOrigin))]
pub struct _SongOrigin {
    pub song_id: i64,
    pub server_id: String,
    pub item_id: String,
}

#[frb(mirror(QueueEntry))]
pub struct _QueueEntry {
    pub uid: i64,
    pub song: Song,
    pub chosen_by: ChosenBy,
}

#[frb(mirror(QueueState))]
pub struct _QueueState {
    pub history: Vec<QueueEntry>,
    pub current: Option<QueueEntry>,
    pub up_next: Vec<QueueEntry>,
    pub autoplay: Vec<QueueEntry>,
    pub shuffle: bool,
    pub smart_shuffle: bool,
    pub repeat: RepeatMode,
    pub autoplay_enabled: bool,
    pub can_undo: bool,
}

#[frb(mirror(HttpHeader))]
pub struct _HttpHeader {
    pub name: String,
    pub value: String,
}

#[frb(mirror(StreamInfo))]
pub struct _StreamInfo {
    pub song_id: i64,
    pub url: String,
    pub url_with_api_key: String,
    pub headers: Vec<HttpHeader>,
    pub may_transcode: bool,
    pub local: bool,
    pub cache_key: String,
}

#[frb(mirror(ArtworkRequest))]
pub struct _ArtworkRequest {
    pub url: String,
    pub headers: Vec<HttpHeader>,
}

#[frb(mirror(CoreEvent))]
pub struct _CoreEvent {
    pub kind: EventKind,
    pub queue: Option<QueueState>,
    pub now_playing: Option<QueueEntry>,
    pub preload: Option<QueueEntry>,
    pub sync_source_id: Option<i64>,
    pub sync_done: i64,
    pub sync_total: i64,
    pub sync_status: Option<SyncStatus>,
    pub remote_change: Option<RemoteChange>,
    pub credential: Option<SourceToken>,
    pub output_devices: Option<OutputDevices>,
    pub device: Option<OutputDevice>,
    pub handoff: Option<HandoffInfo>,
    pub remote_command: Option<RemoteCommand>,
    pub download: Option<DownloadProgress>,
    pub widget_profile_id: Option<String>,
    pub sleep_timer: Option<SleepTimer>,
    pub sound: Option<SoundStatus>,
    pub listening: Option<ListeningState>,
}

// API 15: what is recorded.
#[frb(mirror(ListeningState))]
pub struct _ListeningState {
    pub mode: ListeningMode,
    pub learning: bool,
    pub private_listening: bool,
    pub private_ends_if_idle_utc_ms: Option<i64>,
    pub guest: bool,
}

// API 15: hide explicit songs (ADR core-0026).
#[frb(mirror(ExplicitFilter))]
pub struct _ExplicitFilter {
    pub hide_explicit: bool,
    pub pin_needed_to_turn_off: bool,
    pub marked_songs: u32,
    pub sources: Vec<ExplicitSource>,
}

#[frb(mirror(ExplicitSource))]
pub struct _ExplicitSource {
    pub source_id: i64,
    pub name: String,
    pub kind: String,
    pub can_mark: bool,
    pub marked_songs: u32,
    pub note: Option<String>,
}

// API 15: online lyrics (ADR core-0027).
#[frb(mirror(OnlineLyrics))]
pub struct _OnlineLyrics {
    pub enabled: bool,
    pub provider: String,
    pub state: OnlineLyricsState,
    pub privacy: String,
}

#[frb(mirror(OnlineLyricsState))]
pub enum _OnlineLyricsState {
    Off,
    NeedsCompanion,
    Ready,
}

// API 15: a delete that waits for the companion (board 19).
#[frb(mirror(PendingDeleteState))]
pub enum _PendingDeleteState {
    Waiting,
    SignInNeeded,
}

#[frb(mirror(PendingDelete))]
pub struct _PendingDelete {
    pub profile_id: String,
    pub display_name: String,
    pub server_url: String,
    pub credential_key: String,
    pub queued_utc_ms: i64,
    pub last_try_utc_ms: Option<i64>,
    pub reason: Option<String>,
    pub state: PendingDeleteState,
}

#[frb(mirror(ProfileDeletion))]
pub struct _ProfileDeletion {
    pub finished: bool,
    pub waiting: Option<PendingDelete>,
    pub token: Option<String>,
}

// API 15: the year recap (ADR core-0028).
#[frb(mirror(RecapProgress))]
pub struct _RecapProgress {
    pub year: i32,
    pub card: u32,
    pub finished: bool,
    pub updated_utc_ms: i64,
}

#[frb(mirror(RecapSong))]
pub struct _RecapSong {
    pub song_key: String,
    pub song: Option<Song>,
    pub fallback_start_ms: i64,
    pub snippet_ms: i64,
    pub crossfade_ms: i64,
    pub playable_now: bool,
}

// Phase 10: sound analysis.

#[frb(mirror(SoundSettings))]
pub struct _SoundSettings {
    pub enabled: bool,
    pub wifi_only: bool,
    pub charging_only: bool,
}

#[frb(mirror(PowerState))]
pub struct _PowerState {
    pub charging: bool,
    pub battery_saver: bool,
    pub hot: bool,
}

#[frb(mirror(SoundStop))]
pub enum _SoundStop {
    Done,
    Stopped,
    AlreadyRunning,
    NotEnabled,
    NoModel,
    WaitingForWifi,
    WaitingForPower,
    Paused,
    Offline,
    ServerBusy,
    SignInNeeded,
    NoProfile,
}

#[frb(mirror(SoundRun))]
pub struct _SoundRun {
    pub analysed: u32,
    pub unreadable: u32,
    pub remaining: u32,
    pub stop: SoundStop,
}

#[frb(mirror(SoundStatus))]
pub struct _SoundStatus {
    pub settings: SoundSettings,
    pub songs: u32,
    pub analysed: u32,
    pub unavailable: u32,
    pub running: bool,
    pub model_loaded: bool,
    pub bytes_estimate: u64,
    pub minutes_estimate: u32,
    pub last_stop: Option<SoundStop>,
}

// Phase 8: downloads and offline.

#[frb(mirror(DownloadKind))]
pub enum _DownloadKind {
    Song,
    Album,
    Playlist,
    Mix,
    LikedSongs,
    Smart,
}

#[frb(mirror(DownloadTarget))]
pub struct _DownloadTarget {
    pub kind: DownloadKind,
    pub id: i64,
    pub mix_id: Option<String>,
}

#[frb(mirror(DownloadState))]
pub enum _DownloadState {
    Waiting,
    Downloading,
    Saved,
    Paused,
    Failed,
}

#[frb(mirror(DownloadedItem))]
pub struct _DownloadedItem {
    pub target: DownloadTarget,
    pub title: String,
    pub subtitle: String,
    pub state: DownloadState,
    pub saved: u32,
    pub total: u32,
    pub failed: u32,
    pub bytes: u64,
    pub auto: bool,
    pub added_utc_ms: i64,
    pub error: Option<String>,
}

#[frb(mirror(DownloadMarks))]
pub struct _DownloadMarks {
    pub saved_song_ids: Vec<i64>,
    pub pending_song_ids: Vec<i64>,
    pub failed_song_ids: Vec<i64>,
    pub playable_offline_song_ids: Vec<i64>,
    pub items: Vec<DownloadedItem>,
    pub online: bool,
    pub active_song_id: Option<i64>,
}

#[frb(mirror(DownloadStop))]
pub enum _DownloadStop {
    Done,
    Stopped,
    AlreadyRunning,
    WaitingForWifi,
    Offline,
    ServerUnreachable,
    SignInNeeded,
    StorageLimit,
    LowSpace,
    NoProfile,
}

#[frb(mirror(DownloadRun))]
pub struct _DownloadRun {
    pub saved: u32,
    pub failed: u32,
    pub remaining: u32,
    pub stop: DownloadStop,
}

#[frb(mirror(DownloadProgress))]
pub struct _DownloadProgress {
    pub item_title: String,
    pub item_saved: u32,
    pub item_total: u32,
    pub song_id: i64,
    pub song_title: String,
    pub songs_done: u32,
    pub songs_total: u32,
    pub bytes_done: u64,
    pub bytes_total: Option<u64>,
}

#[frb(mirror(DownloadSettings))]
pub struct _DownloadSettings {
    pub quality: StreamQuality,
    pub wifi_only: bool,
    pub limit_bytes: Option<u64>,
    pub remove_unplayed: bool,
    pub liked_songs: bool,
    pub smart_downloads: bool,
    pub cache_limit_bytes: u64,
}

#[frb(mirror(DownloadsOverview))]
pub struct _DownloadsOverview {
    pub used_bytes: u64,
    pub song_count: u32,
    pub items: Vec<DownloadedItem>,
    pub queued: u32,
    pub failed: u32,
    pub active: Option<DownloadProgress>,
    pub stop: Option<DownloadStop>,
    pub settings: DownloadSettings,
}

// Phase 7: handoff and remote control.

#[frb(mirror(DeviceState))]
pub enum _DeviceState {
    Playing,
    Paused,
    Idle,
    Offline,
}

#[frb(mirror(RemoteSong))]
pub struct _RemoteSong {
    pub title: String,
    pub artist: String,
    pub album: Option<String>,
    pub duration_ms: i64,
    pub song_id: Option<i64>,
}

#[frb(mirror(OutputDevice))]
pub struct _OutputDevice {
    pub device_id: String,
    pub name: String,
    pub platform: String,
    pub this_device: bool,
    pub state: DeviceState,
    pub song: Option<RemoteSong>,
    pub position_ms: i64,
    pub volume: f64,
    pub private_listening: bool,
    pub last_seen_utc_ms: i64,
}

#[frb(mirror(OutputState))]
pub enum _OutputState {
    Ready,
    NoOtherDevices,
    Unreachable,
    NoCompanion,
    NotAvailable,
}

#[frb(mirror(OutputDevices))]
pub struct _OutputDevices {
    pub state: OutputState,
    pub reason: Option<String>,
    pub devices: Vec<OutputDevice>,
}

#[frb(mirror(HandoffInfo))]
pub struct _HandoffInfo {
    pub transfer_id: String,
    pub device_id: String,
    pub device_name: String,
    pub entry: Option<QueueEntry>,
    pub position_ms: i64,
    pub playing: bool,
    pub volume: f64,
    pub unknown_songs: u32,
    pub reason: Option<String>,
}

#[frb(mirror(RemoteCommandKind))]
pub enum _RemoteCommandKind {
    Play,
    Pause,
    Next,
    Previous,
    SeekTo,
    SetVolume,
    PlayNext,
    AddToUpNext,
    Remove,
    Move,
    JumpTo,
}

#[frb(mirror(RemoteCommand))]
pub struct _RemoteCommand {
    pub kind: RemoteCommandKind,
    pub position_ms: Option<i64>,
    pub level: Option<f64>,
    pub song_ids: Vec<i64>,
    pub uid: Option<i64>,
    pub to_index: Option<u32>,
    pub swipe: bool,
}

#[frb(mirror(RemoteQueueItem))]
pub struct _RemoteQueueItem {
    pub uid: i64,
    pub song: RemoteSong,
    pub chosen_by: ChosenBy,
}

#[frb(mirror(RemoteQueue))]
pub struct _RemoteQueue {
    pub current: Option<RemoteQueueItem>,
    pub up_next: Vec<RemoteQueueItem>,
    pub autoplay: Vec<RemoteQueueItem>,
}

#[frb(mirror(SyncState))]
pub enum _SyncState {
    NotConnected,
    Idle,
    Syncing,
    Offline,
    SignedOut,
}

#[frb(mirror(SyncStatus))]
pub struct _SyncStatus {
    pub state: SyncState,
    pub pending: u32,
    pub last_synced_utc_ms: Option<i64>,
    pub server_url: Option<String>,
    pub reason: Option<String>,
}

#[frb(mirror(RemoteChange))]
pub struct _RemoteChange {
    pub liked_song_ids: Vec<i64>,
    pub unliked_song_ids: Vec<i64>,
    pub playlist_ids: Vec<i64>,
    pub history: bool,
    pub library_sync_suggested: bool,
}

#[frb(mirror(CompanionDevice))]
pub struct _CompanionDevice {
    pub device_id: String,
    pub name: String,
    pub platform: String,
    pub added_utc_ms: i64,
    pub last_seen_utc_ms: i64,
    pub signed_out: bool,
    pub this_device: bool,
}

#[frb(mirror(AlbumSort))]
pub enum _AlbumSort {
    Title,
    Artist,
    Year,
    RecentlyAdded,
    MostPlayed,
    FewestSkips,
}

#[frb(mirror(SongSort))]
pub enum _SongSort {
    Title,
    Artist,
    Album,
    RecentlyAdded,
    MostPlayed,
    FewestSkips,
}

#[frb(mirror(MediaLibrary))]
pub struct _MediaLibrary {
    pub id: String,
    pub name: String,
    pub song_count: Option<u32>,
    pub included: bool,
}

#[frb(mirror(ResultKind))]
pub enum _ResultKind {
    Song,
    Album,
    Artist,
    Playlist,
}

#[frb(mirror(StartedFrom))]
pub enum _StartedFrom {
    Album,
    Playlist,
    Artist,
    Songs,
    Genre,
    Search,
    Radio,
    Mix,
    Queue,
    History,
    Other,
}

#[frb(mirror(ChosenBy))]
pub enum _ChosenBy {
    User,
    App,
}

#[frb(mirror(RepeatMode))]
pub enum _RepeatMode {
    Off,
    All,
    One,
}

#[frb(mirror(ListeningMode))]
pub enum _ListeningMode {
    Normal,
    Private,
    Guest,
    LearningOff,
}

#[frb(mirror(EndReason))]
pub enum _EndReason {
    Finished,
    PausedAbandoned,
    Interrupted,
    Error,
    EndedBySystem,
}

#[frb(mirror(PreviousResult))]
pub enum _PreviousResult {
    Restarted,
    Moved,
}

#[frb(mirror(Network))]
pub enum _Network {
    Wifi,
    Cellular,
}

#[frb(mirror(StreamQuality))]
pub enum _StreamQuality {
    Original,
    High,
    Normal,
    DataSaver,
}

#[frb(mirror(TranscodeCodec))]
pub enum _TranscodeCodec {
    Aac,
    Opus,
}

#[frb(mirror(ArtworkOf))]
pub enum _ArtworkOf {
    Album,
    Song,
    Artist,
    Playlist,
}

#[frb(mirror(EventKind))]
pub enum _EventKind {
    QueueChanged,
    NowPlaying,
    Preload,
    SyncProgress,
    SyncStatusChanged,
    RemoteChange,
    CredentialChanged,
    DevicesChanged,
    ContinueAvailable,
    HandoffIncoming,
    HandoffConfirmed,
    HandoffFailed,
    RemoteCommand,
    RemoteState,
    DownloadsChanged,
    DownloadProgress,
    WidgetSnapshotChanged,
    SleepTimerChanged,
    SoundAnalysisChanged,
    ListeningChanged,
}

#[frb(mirror(ErrorKind))]
pub enum _ErrorKind {
    InvalidAddress,
    InsecureAddress,
    Unreachable,
    CertificateUntrusted,
    NotJellyfin,
    UnsupportedVersion,
    WrongCredentials,
    SessionExpired,
    QuickConnectDisabled,
    QuickConnectExpired,
    QuickConnectCancelled,
    NotFound,
    Server,
    NoProfile,
    Storage,
    Internal,
    NotAllowed,
}

// Phase 3: skips, lyrics, palettes, playlist writes.

#[frb(mirror(SkipOrigin))]
pub enum _SkipOrigin {
    Button,
    Swipe,
    Headset,
    Car,
    LockScreen,
    Keyboard,
}

#[frb(mirror(InterruptionKind))]
pub enum _InterruptionKind {
    HeadphonesUnplugged,
    OutputChanged,
    Call,
    Assistant,
}

#[frb(mirror(SkipTarget))]
pub struct _SkipTarget {
    pub song: Option<QueueEntry>,
    pub end_of_queue: bool,
}

#[frb(mirror(LyricsSync))]
pub enum _LyricsSync {
    Word,
    Line,
    Unsynced,
}

#[frb(mirror(LyricsOrigin))]
pub enum _LyricsOrigin {
    MediaServer,
    EmbeddedTag,
    Sidecar,
    Provider,
    Generated,
}

#[frb(mirror(LyricsFormat))]
pub enum _LyricsFormat {
    Jellyfin,
    Lrc,
    EnhancedLrc,
    Ttml,
    Plain,
}

#[frb(mirror(LyricSide))]
pub enum _LyricSide {
    Main,
    Opposite,
}

#[frb(mirror(SingerKind))]
pub enum _SingerKind {
    Person,
    Group,
    Other,
}

#[frb(mirror(Singer))]
pub struct _Singer {
    pub id: String,
    pub name: Option<String>,
    pub kind: SingerKind,
}

#[frb(mirror(LyricWord))]
pub struct _LyricWord {
    pub text: String,
    pub start_ms: i64,
    pub end_ms: i64,
    pub space_after: bool,
}

#[frb(mirror(LyricBackground))]
pub struct _LyricBackground {
    pub text: String,
    pub start_ms: Option<i64>,
    pub end_ms: Option<i64>,
    pub words: Vec<LyricWord>,
}

#[frb(mirror(LyricLine))]
pub struct _LyricLine {
    pub text: String,
    pub start_ms: Option<i64>,
    pub end_ms: Option<i64>,
    pub words: Vec<LyricWord>,
    pub singer: Option<u32>,
    pub side: LyricSide,
    pub background: Vec<LyricBackground>,
    pub confidence: f64,
    pub translation: Option<String>,
    pub pronunciation: Option<String>,
}

#[frb(mirror(LyricGap))]
pub struct _LyricGap {
    pub after_line: Option<u32>,
    pub start_ms: i64,
    pub end_ms: i64,
}

#[frb(mirror(SongLyrics))]
pub struct _SongLyrics {
    pub song_id: i64,
    pub sync_level: LyricsSync,
    pub origin: LyricsOrigin,
    pub format: LyricsFormat,
    pub lines: Vec<LyricLine>,
    pub singers: Vec<Singer>,
    pub gaps: Vec<LyricGap>,
    pub instrumental: bool,
    pub language: Option<String>,
    pub fetched_utc_ms: i64,
    pub provider: Option<String>,
}

#[frb(mirror(PaletteScheme))]
pub enum _PaletteScheme {
    Dark,
    Light,
}

#[frb(mirror(PaletteSwatch))]
pub struct _PaletteSwatch {
    pub colour: String,
    pub share: f64,
}

#[frb(mirror(ArtworkPalette))]
pub struct _ArtworkPalette {
    pub scheme: PaletteScheme,
    pub base: String,
    pub stops: Vec<String>,
    pub text: String,
    pub lowest_contrast: f64,
    pub sampled: Vec<PaletteSwatch>,
}

#[frb(mirror(DropTargetKind))]
pub enum _DropTargetKind {
    Playlist,
    NewPlaylist,
    LikedSongs,
    UpNext,
    PlayNext,
    Album,
}

#[frb(mirror(DropTarget))]
pub struct _DropTarget {
    pub kind: DropTargetKind,
    pub id: Option<i64>,
}

#[frb(mirror(DropRefusal))]
pub enum _DropRefusal {
    GuestCannotSave,
    AlbumsTakeNoSongs,
    PlaylistReadOnly,
    NothingToAdd,
}

#[frb(mirror(DropPreview))]
pub struct _DropPreview {
    pub count: u32,
    pub already_there: u32,
    pub needs_confirm: bool,
    pub suggested_name: Option<String>,
    pub refusal: Option<DropRefusal>,
    pub refusal_reason: Option<String>,
}

#[frb(mirror(EditResult))]
pub struct _EditResult {
    pub edit_id: Option<String>,
    pub added: u32,
    pub already_there: u32,
    pub playlist_id: Option<i64>,
    pub undo_until_utc_ms: Option<i64>,
}

#[frb(mirror(SentEdits))]
pub struct _SentEdits {
    pub sent: u32,
    pub refused: u32,
    pub waiting: u32,
}

// Phase 9, WP1: the sleep timer.

#[frb(mirror(SleepTimerMode))]
pub enum _SleepTimerMode {
    Minutes,
    EndOfSong,
    EndOfAlbum,
}

#[frb(mirror(SleepTimerSpec))]
pub struct _SleepTimerSpec {
    pub mode: SleepTimerMode,
    pub minutes: u32,
}

#[frb(mirror(SleepTimer))]
pub struct _SleepTimer {
    pub mode: SleepTimerMode,
    pub set_utc_ms: i64,
    pub ends_at_utc_ms: i64,
    pub stop_after_uid: Option<i64>,
    pub fade_ms: i64,
}

#[frb(mirror(SleepFadeAction))]
pub enum _SleepFadeAction {
    KeepPlaying,
    StopAtSongEnd,
    FadeNow,
}

#[frb(mirror(SleepFadePlan))]
pub struct _SleepFadePlan {
    pub action: SleepFadeAction,
    pub fade_from_ms: i64,
    pub fade_ms: i64,
}

// Phase 9, WP2: widgets and play_mix.

#[frb(mirror(WidgetPrivacy))]
pub enum _WidgetPrivacy {
    Normal,
    Locked,
    Guest,
}

#[frb(mirror(WidgetPalette))]
pub struct _WidgetPalette {
    pub scheme: PaletteScheme,
    pub base: String,
    pub stops: Vec<String>,
    pub text: String,
}

#[frb(mirror(WidgetSong))]
pub struct _WidgetSong {
    pub song_id: Option<i64>,
    pub title: String,
    pub artist: String,
    pub album_id: Option<i64>,
    pub album_title: Option<String>,
    pub cover: Option<String>,
    pub palette: Option<WidgetPalette>,
    pub duration_ms: i64,
    pub now_playing: bool,
}

#[frb(mirror(WidgetMix))]
pub struct _WidgetMix {
    pub mix_id: String,
    pub title: String,
    pub cover: Option<String>,
    pub palette: Option<WidgetPalette>,
    pub pinned: bool,
}

#[frb(mirror(WidgetAlbum))]
pub struct _WidgetAlbum {
    pub album_id: i64,
    pub title: String,
    pub artist: String,
    pub cover: Option<String>,
    pub palette: Option<WidgetPalette>,
}

#[frb(mirror(WidgetSnapshot))]
pub struct _WidgetSnapshot {
    pub schema: u32,
    pub profile_id: String,
    pub privacy: WidgetPrivacy,
    pub song: Option<WidgetSong>,
    pub is_playing: bool,
    pub position_ms: i64,
    pub position_at_utc_ms: i64,
    pub pinned_mixes: Vec<WidgetMix>,
    pub next_up: Option<WidgetMix>,
    pub recent_albums: Vec<WidgetAlbum>,
    pub recap: Option<WidgetRecap>,
    pub reachable: bool,
    pub written_at_utc_ms: i64,
}

#[frb(mirror(MixRefKind))]
pub enum _MixRefKind {
    Id,
    NextUp,
}

#[frb(mirror(MixRef))]
pub struct _MixRef {
    pub kind: MixRefKind,
    pub mix_id: Option<String>,
}

// ---------------------------------------------------------------- errors

/// Every failure, flattened for Dart. `message` is the user-facing sentence;
/// `sha256` is set for CertificateUntrusted, `status` and `detail` for Server.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct ApiError {
    pub kind: ErrorKind,
    pub message: String,
    pub sha256: Option<String>,
    pub status: Option<u16>,
    pub detail: Option<String>,
}

impl From<EncoreError> for ApiError {
    fn from(e: EncoreError) -> Self {
        let kind = e.kind();
        let message = e.message();
        let (sha256, status, detail) = match e {
            EncoreError::CertificateUntrusted { sha256, .. } => (Some(sha256), None, None),
            EncoreError::Server { status, detail, .. } => (None, Some(status), Some(detail)),
            _ => (None, None, None),
        };
        ApiError {
            kind,
            message,
            sha256,
            status,
            detail,
        }
    }
}

struct SinkListener(StreamSink<CoreEvent>);

impl CoreListener for SinkListener {
    fn on_event(&self, event: CoreEvent) {
        // A closed stream (the app stopped listening) is not an error.
        let _ = self.0.add(event);
    }
}

// ---------------------------------------------------------------- the handle

/// One per app. Calls marked sync return at once (they read the on-device mirror);
/// the others are Futures in Dart.
#[frb(opaque)]
pub struct Encore {
    core: Arc<EncoreCore>,
}

impl Encore {
    /// Start the core. `config.data_dir` must be a folder the app can write.
    #[frb(sync)]
    pub fn create(config: CoreConfig) -> Result<Encore, ApiError> {
        Ok(Encore {
            core: EncoreCore::new(config)?,
        })
    }

    /// Events: queue changed, now playing, preload, sync progress. One stream at a
    /// time: calling this again replaces the previous stream.
    pub fn events(&self, sink: StreamSink<CoreEvent>) {
        self.core.set_listener(Arc::new(SinkListener(sink)));
    }

    /// Close the events stream (it reports done). Cancelling a subscription alone
    /// does not end it, because the core still holds the stream's sink.
    #[frb(sync)]
    pub fn stop_events(&self) {
        self.core.clear_listener()
    }

    // connect
    pub async fn check_address(&self, address: String) -> Result<ServerCheck, ApiError> {
        Ok(self.core.check_address(address).await?)
    }
    #[frb(sync)]
    pub fn trust_certificate(&self, address: String, sha256: String) {
        self.core.trust_certificate(address, sha256)
    }
    pub async fn sign_in(
        &self,
        base_url: String,
        username: String,
        password: String,
    ) -> Result<SignedIn, ApiError> {
        Ok(self.core.sign_in(base_url, username, password).await?)
    }
    pub async fn quick_connect_start(
        &self,
        base_url: String,
    ) -> Result<QuickConnectStart, ApiError> {
        Ok(self.core.quick_connect_start(base_url).await?)
    }
    pub async fn quick_connect_wait(&self) -> Result<SignedIn, ApiError> {
        Ok(self.core.quick_connect_wait().await?)
    }
    #[frb(sync)]
    pub fn quick_connect_cancel(&self) {
        self.core.quick_connect_cancel()
    }
    /// "Sign in a TV": approve the six-digit Quick Connect code another device shows.
    pub async fn quick_connect_authorize(&self, code: String) -> Result<(), ApiError> {
        Ok(self.core.quick_connect_authorize(code).await?)
    }

    // Plex (ADR core-0023)
    pub async fn plex_link_start(&self) -> Result<PlexLinkStart, ApiError> {
        Ok(self.core.plex_link_start().await?)
    }
    pub async fn plex_link_wait(&self) -> Result<Vec<PlexServerChoice>, ApiError> {
        Ok(self.core.plex_link_wait().await?)
    }
    pub async fn plex_sign_in(&self, server_id: String) -> Result<SignedIn, ApiError> {
        Ok(self.core.plex_sign_in(server_id).await?)
    }
    #[frb(sync)]
    pub fn plex_link_cancel(&self) {
        self.core.plex_link_cancel()
    }

    // what a platform's own player and image loader need
    #[frb(sync)]
    pub fn trusted_certificate(&self, url: String) -> Option<String> {
        self.core.trusted_certificate(url)
    }
    pub async fn fetch_image(
        &self,
        url: String,
        headers: Vec<HttpHeader>,
    ) -> Result<Vec<u8>, ApiError> {
        Ok(self.core.fetch_image(url, headers).await?)
    }

    // profiles
    #[frb(sync)]
    pub fn profiles(&self) -> Result<Vec<ProfileSummary>, ApiError> {
        Ok(self.core.profiles()?)
    }

    // Phase 5: smart picks
    #[frb(sync)]
    pub fn refresh_autoplay(&self) -> Result<QueueState, ApiError> {
        Ok(self.core.refresh_autoplay()?)
    }
    #[frb(sync)]
    pub fn start_radio(&self, seed: RadioSeed, id: i64) -> Result<QueueState, ApiError> {
        Ok(self.core.start_radio(seed, id)?)
    }
    #[frb(sync)]
    pub fn smart_shuffle(
        &self,
        song_ids: Vec<i64>,
        started_from: StartedFrom,
        context_id: Option<String>,
    ) -> Result<QueueState, ApiError> {
        Ok(self
            .core
            .smart_shuffle(song_ids, started_from, context_id)?)
    }
    #[frb(sync)]
    pub fn why_this_song(&self, song_id: i64) -> Result<WhyThisSong, ApiError> {
        Ok(self.core.why_this_song(song_id)?)
    }
    #[frb(sync)]
    pub fn more_like_this(&self, song_id: i64) -> Result<(), ApiError> {
        Ok(self.core.more_like_this(song_id)?)
    }
    #[frb(sync)]
    pub fn fewer_like_this(&self, song_id: i64) -> Result<(), ApiError> {
        Ok(self.core.fewer_like_this(song_id)?)
    }
    #[frb(sync)]
    pub fn not_interested_song(
        &self,
        song_id: i64,
        reason: NotInterestedReason,
    ) -> Result<NotInterestedItem, ApiError> {
        Ok(self.core.not_interested_song(song_id, reason)?)
    }
    #[frb(sync)]
    pub fn not_interested_artist(
        &self,
        artist: String,
        reason: NotInterestedReason,
    ) -> Result<NotInterestedItem, ApiError> {
        Ok(self.core.not_interested_artist(artist, reason)?)
    }
    #[frb(sync)]
    pub fn remove_not_interested(&self, item: NotInterestedItem) -> Result<(), ApiError> {
        Ok(self.core.remove_not_interested(item)?)
    }
    #[frb(sync)]
    pub fn not_interested_list(&self) -> Result<Vec<NotInterestedItem>, ApiError> {
        Ok(self.core.not_interested_list()?)
    }
    #[frb(sync)]
    pub fn clear_not_interested(&self) -> Result<(), ApiError> {
        Ok(self.core.clear_not_interested()?)
    }
    #[frb(sync)]
    pub fn set_adventurousness(&self, level: Adventurousness) -> Result<(), ApiError> {
        Ok(self.core.set_adventurousness(level)?)
    }
    #[frb(sync)]
    pub fn adventurousness(&self) -> Result<Adventurousness, ApiError> {
        Ok(self.core.adventurousness()?)
    }
    #[frb(sync)]
    pub fn reset_suggestions(&self) -> Result<(), ApiError> {
        Ok(self.core.reset_suggestions()?)
    }
    #[frb(sync)]
    pub fn clear_listening_history(&self) -> Result<u32, ApiError> {
        Ok(self.core.clear_listening_history()?)
    }
    pub async fn home(&self) -> Result<Home, ApiError> {
        Ok(self.core.home().await?)
    }
    pub async fn regenerate_mixes(&self) -> Result<Home, ApiError> {
        Ok(self.core.regenerate_mixes().await?)
    }
    #[frb(sync)]
    pub fn mix(&self, mix_id: String) -> Result<MixPage, ApiError> {
        Ok(self.core.mix(mix_id)?)
    }
    #[frb(sync)]
    pub fn pin_mix(&self, mix_id: String, pinned: bool) -> Result<(), ApiError> {
        Ok(self.core.pin_mix(mix_id, pinned)?)
    }
    #[frb(sync)]
    pub fn hide_mix(&self, mix_id: String) -> Result<(), ApiError> {
        Ok(self.core.hide_mix(mix_id)?)
    }
    #[frb(sync)]
    pub fn hidden_mixes(&self) -> Result<Vec<HiddenMix>, ApiError> {
        Ok(self.core.hidden_mixes()?)
    }
    #[frb(sync)]
    pub fn unhide_mix(&self, mix_id: String) -> Result<(), ApiError> {
        Ok(self.core.unhide_mix(mix_id)?)
    }
    #[frb(sync)]
    pub fn not_in_this_mix(&self, mix_id: String, song_id: i64) -> Result<(), ApiError> {
        Ok(self.core.not_in_this_mix(mix_id, song_id)?)
    }
    #[frb(sync)]
    pub fn save_mix_as_playlist(&self, mix_id: String) -> Result<EditResult, ApiError> {
        Ok(self.core.save_mix_as_playlist(mix_id)?)
    }
    #[frb(sync)]
    pub fn time_capsules(&self, southern: bool) -> Result<Vec<MixSummary>, ApiError> {
        Ok(self.core.time_capsules(southern)?)
    }
    #[frb(sync)]
    pub fn rename_mix(&self, mix_id: String, title: String) -> Result<(), ApiError> {
        Ok(self.core.rename_mix(mix_id, title)?)
    }
    #[frb(sync)]
    pub fn refresh_mix(&self, mix_id: String) -> Result<MixPage, ApiError> {
        Ok(self.core.refresh_mix(mix_id)?)
    }
    #[frb(sync)]
    pub fn suggestion_stats(&self) -> Result<SuggestionStats, ApiError> {
        Ok(self.core.suggestion_stats()?)
    }

    // Phase 9, WP2: widgets
    #[frb(sync)]
    pub fn widget_snapshot(&self) -> Result<WidgetSnapshot, ApiError> {
        Ok(self.core.widget_snapshot()?)
    }
    #[frb(sync)]
    pub fn play_mix(&self, mix: MixRef) -> Result<QueueState, ApiError> {
        Ok(self.core.play_mix(mix)?)
    }

    // Phase 4: profiles on this device (board 14)
    pub async fn switch_profile(
        &self,
        profile_id: String,
        tokens: Vec<SourceToken>,
        keep_playing: bool,
    ) -> Result<QueueState, ApiError> {
        Ok(self
            .core
            .switch_profile(profile_id, tokens, keep_playing)
            .await?)
    }
    #[frb(sync)]
    pub fn unlock_profile(&self, profile_id: String, pin: Option<String>) -> Result<(), ApiError> {
        Ok(self.core.unlock_profile(profile_id, pin)?)
    }
    #[frb(sync)]
    pub fn set_profile_pin(&self, profile_id: String, pin: String) -> Result<(), ApiError> {
        Ok(self.core.set_profile_pin(profile_id, pin)?)
    }
    #[frb(sync)]
    pub fn remove_profile_pin(&self, profile_id: String) -> Result<(), ApiError> {
        Ok(self.core.remove_profile_pin(profile_id)?)
    }
    #[frb(sync)]
    pub fn biometrics_changed(&self) -> Result<(), ApiError> {
        Ok(self.core.biometrics_changed()?)
    }
    #[frb(sync)]
    pub fn rename_profile(&self, profile_id: String, name: Option<String>) -> Result<(), ApiError> {
        Ok(self.core.rename_profile(profile_id, name)?)
    }
    #[frb(sync)]
    pub fn reorder_profiles(&self, profile_ids: Vec<String>) -> Result<(), ApiError> {
        Ok(self.core.reorder_profiles(profile_ids)?)
    }
    pub fn remove_profile_from_device(&self, profile_id: String) -> Result<(), ApiError> {
        Ok(self.core.remove_profile_from_device(profile_id)?)
    }
    #[frb(sync)]
    pub fn last_active_profile(&self) -> Result<Option<String>, ApiError> {
        Ok(self.core.last_active_profile()?)
    }
    #[frb(sync)]
    pub fn start_guest(&self) -> Result<QueueState, ApiError> {
        Ok(self.core.start_guest()?)
    }
    #[frb(sync)]
    pub fn end_guest(&self) -> Result<QueueState, ApiError> {
        Ok(self.core.end_guest()?)
    }
    #[frb(sync)]
    pub fn guest_session(&self) -> Result<Option<GuestSession>, ApiError> {
        Ok(self.core.guest_session()?)
    }
    #[frb(sync)]
    pub fn open_profile(
        &self,
        profile_id: String,
        tokens: Vec<SourceToken>,
    ) -> Result<(), ApiError> {
        Ok(self.core.open_profile(profile_id, tokens)?)
    }
    #[frb(sync)]
    pub fn close_profile(&self) -> Result<(), ApiError> {
        Ok(self.core.close_profile()?)
    }
    #[frb(sync)]
    pub fn current_profile(&self) -> Option<String> {
        self.core.current_profile()
    }

    // servers and sync
    #[frb(sync)]
    pub fn servers(&self) -> Result<Vec<ServerRow>, ApiError> {
        Ok(self.core.servers()?)
    }
    pub async fn sync_library(&self) -> Result<Vec<SyncResult>, ApiError> {
        Ok(self.core.sync_library().await?)
    }

    // Phase 4: the companion server
    pub async fn connect_companion(&self, url: String) -> Result<SyncStatus, ApiError> {
        Ok(self.core.connect_companion(url).await?)
    }
    pub async fn disconnect_companion(&self) -> Result<(), ApiError> {
        Ok(self.core.disconnect_companion().await?)
    }
    #[frb(sync)]
    pub fn sync_status(&self) -> Result<SyncStatus, ApiError> {
        Ok(self.core.sync_status()?)
    }
    pub async fn sync_now(&self) -> Result<SyncStatus, ApiError> {
        Ok(self.core.sync_now().await?)
    }
    pub async fn companion_devices(&self) -> Result<Vec<CompanionDevice>, ApiError> {
        Ok(self.core.companion_devices().await?)
    }
    pub async fn delete_profile_everywhere(
        &self,
        profile_id: String,
        typed_name: String,
    ) -> Result<(), ApiError> {
        Ok(self
            .core
            .delete_profile_everywhere(profile_id, typed_name)
            .await?)
    }
    pub async fn revoke_device(&self, device_id: String) -> Result<(), ApiError> {
        Ok(self.core.revoke_device(device_id).await?)
    }
    pub async fn forget_device(&self, device_id: String) -> Result<(), ApiError> {
        Ok(self.core.forget_device(device_id).await?)
    }
    pub async fn delete_profile_everywhere_or_queue(
        &self,
        profile_id: String,
        typed_name: String,
    ) -> Result<ProfileDeletion, ApiError> {
        Ok(self
            .core
            .delete_profile_everywhere_or_queue(profile_id, typed_name)
            .await?)
    }
    #[frb(sync)]
    pub fn pending_profile_deletes(&self) -> Result<Vec<PendingDelete>, ApiError> {
        Ok(self.core.pending_profile_deletes()?)
    }
    pub async fn finish_profile_delete(
        &self,
        profile_id: String,
        companion_token: String,
    ) -> Result<ProfileDeletion, ApiError> {
        Ok(self
            .core
            .finish_profile_delete(profile_id, companion_token)
            .await?)
    }
    #[frb(sync)]
    pub fn cancel_profile_delete(&self, profile_id: String) -> Result<(), ApiError> {
        Ok(self.core.cancel_profile_delete(profile_id)?)
    }
    pub async fn sign_out(&self, source_id: i64) -> Result<(), ApiError> {
        Ok(self.core.sign_out(source_id).await?)
    }
    #[frb(sync)]
    pub fn remove_server(&self, source_id: i64) -> Result<(), ApiError> {
        Ok(self.core.remove_server(source_id)?)
    }
    pub async fn add_server(
        &self,
        base_url: String,
        username: String,
        password: String,
    ) -> Result<SignedIn, ApiError> {
        Ok(self.core.add_server(base_url, username, password).await?)
    }
    pub async fn add_server_quick_connect_wait(&self) -> Result<SignedIn, ApiError> {
        Ok(self.core.add_server_quick_connect_wait().await?)
    }
    pub async fn add_server_plex(&self, server_id: String) -> Result<SignedIn, ApiError> {
        Ok(self.core.add_server_plex(server_id).await?)
    }
    #[frb(sync)]
    pub fn server_problems(&self) -> Result<Vec<ServerProblem>, ApiError> {
        Ok(self.core.server_problems()?)
    }
    #[frb(sync)]
    pub fn stream_fallbacks(
        &self,
        song_id: i64,
        network: Network,
    ) -> Result<Vec<StreamInfo>, ApiError> {
        Ok(self.core.stream_fallbacks(song_id, network)?)
    }
    pub async fn media_libraries(&self, source_id: i64) -> Result<Vec<MediaLibrary>, ApiError> {
        Ok(self.core.media_libraries(source_id).await?)
    }
    #[frb(sync)]
    pub fn set_included_libraries(&self, source_id: i64, ids: Vec<String>) -> Result<(), ApiError> {
        Ok(self.core.set_included_libraries(source_id, ids)?)
    }

    // browse
    #[frb(sync)]
    pub fn albums(
        &self,
        sort: AlbumSort,
        offset: u32,
        limit: u32,
    ) -> Result<Vec<AlbumSummary>, ApiError> {
        Ok(self.core.albums(sort, offset, limit)?)
    }
    #[frb(sync)]
    pub fn album(&self, album_id: i64) -> Result<AlbumDetail, ApiError> {
        Ok(self.core.album(album_id)?)
    }
    #[frb(sync)]
    pub fn songs(&self, sort: SongSort, offset: u32, limit: u32) -> Result<Vec<Song>, ApiError> {
        Ok(self.core.songs(sort, offset, limit)?)
    }
    #[frb(sync)]
    pub fn artists(&self, offset: u32, limit: u32) -> Result<Vec<ArtistSummary>, ApiError> {
        Ok(self.core.artists(offset, limit)?)
    }
    #[frb(sync)]
    pub fn artist(&self, artist_id: i64) -> Result<ArtistDetail, ApiError> {
        Ok(self.core.artist(artist_id)?)
    }
    #[frb(sync)]
    pub fn artist_songs(
        &self,
        artist_id: i64,
        offset: u32,
        limit: u32,
    ) -> Result<Vec<Song>, ApiError> {
        Ok(self.core.artist_songs(artist_id, offset, limit)?)
    }
    #[frb(sync)]
    pub fn playlists(&self, offset: u32, limit: u32) -> Result<Vec<PlaylistSummary>, ApiError> {
        Ok(self.core.playlists(offset, limit)?)
    }
    #[frb(sync)]
    pub fn playlist(&self, playlist_id: i64) -> Result<PlaylistDetail, ApiError> {
        Ok(self.core.playlist(playlist_id)?)
    }
    /// The cells of a playlist's cover: none, one or four song ids.
    #[frb(sync)]
    pub fn playlist_cover(&self, playlist_id: i64) -> Result<Vec<i64>, ApiError> {
        Ok(self.core.playlist_cover(playlist_id)?)
    }
    #[frb(sync)]
    pub fn genres(&self) -> Result<Vec<GenreSummary>, ApiError> {
        Ok(self.core.genres()?)
    }
    #[frb(sync)]
    pub fn genre_songs(
        &self,
        genre: String,
        offset: u32,
        limit: u32,
    ) -> Result<Vec<Song>, ApiError> {
        Ok(self.core.genre_songs(genre, offset, limit)?)
    }
    #[frb(sync)]
    pub fn song(&self, song_id: i64) -> Result<Song, ApiError> {
        Ok(self.core.song(song_id)?)
    }

    // search
    #[frb(sync)]
    pub fn search(&self, query: String) -> Result<SearchResults, ApiError> {
        Ok(self.core.search(query)?)
    }
    #[frb(sync)]
    pub fn add_recent_search(&self, query: String) -> Result<(), ApiError> {
        Ok(self.core.add_recent_search(query)?)
    }
    #[frb(sync)]
    pub fn recent_searches(&self) -> Result<Vec<String>, ApiError> {
        Ok(self.core.recent_searches()?)
    }
    #[frb(sync)]
    pub fn remove_recent_search(&self, query: String) -> Result<(), ApiError> {
        Ok(self.core.remove_recent_search(query)?)
    }
    #[frb(sync)]
    pub fn clear_recent_searches(&self) -> Result<(), ApiError> {
        Ok(self.core.clear_recent_searches()?)
    }

    // queue
    #[frb(sync)]
    pub fn queue(&self) -> Result<QueueState, ApiError> {
        Ok(self.core.queue()?)
    }
    #[frb(sync)]
    pub fn song_origins(&self, song_ids: Vec<i64>) -> Result<Vec<SongOrigin>, ApiError> {
        Ok(self.core.song_origins(song_ids)?)
    }
    #[frb(sync)]
    pub fn songs_from_server(
        &self,
        server_id: String,
        item_ids: Vec<String>,
    ) -> Result<Vec<Song>, ApiError> {
        Ok(self.core.songs_from_server(server_id, item_ids)?)
    }
    #[frb(sync)]
    pub fn take_over_queue(
        &self,
        server_id: String,
        item_ids: Vec<String>,
        current: u32,
        shuffle: bool,
    ) -> Result<QueueState, ApiError> {
        Ok(self
            .core
            .take_over_queue(server_id, item_ids, current, shuffle)?)
    }
    #[frb(sync)]
    pub fn play(
        &self,
        song_ids: Vec<i64>,
        start_index: u32,
        started_from: StartedFrom,
        context_id: Option<String>,
    ) -> Result<QueueState, ApiError> {
        Ok(self
            .core
            .play(song_ids, start_index, started_from, context_id)?)
    }
    #[frb(sync)]
    pub fn play_next(&self, song_ids: Vec<i64>) -> Result<QueueState, ApiError> {
        Ok(self.core.play_next(song_ids)?)
    }
    #[frb(sync)]
    pub fn add_to_up_next(&self, song_ids: Vec<i64>) -> Result<QueueState, ApiError> {
        Ok(self.core.add_to_up_next(song_ids)?)
    }
    #[frb(sync)]
    pub fn next(&self) -> Result<QueueState, ApiError> {
        Ok(self.core.next()?)
    }
    #[frb(sync)]
    pub fn previous(&self, position_ms: i64, from_swipe: bool) -> Result<PreviousResult, ApiError> {
        Ok(self.core.previous(position_ms, from_swipe)?)
    }
    #[frb(sync)]
    pub fn jump_to(&self, uid: i64) -> Result<QueueState, ApiError> {
        Ok(self.core.jump_to(uid)?)
    }
    #[frb(sync)]
    pub fn replay_from_history(&self, uid: i64) -> Result<QueueState, ApiError> {
        Ok(self.core.replay_from_history(uid)?)
    }
    #[frb(sync)]
    pub fn remove_from_queue(&self, uid: i64) -> Result<QueueState, ApiError> {
        Ok(self.core.remove_from_queue(uid)?)
    }
    #[frb(sync)]
    pub fn move_in_queue(&self, uid: i64, to_index: u32) -> Result<QueueState, ApiError> {
        Ok(self.core.move_in_queue(uid, to_index)?)
    }
    #[frb(sync)]
    pub fn clear_up_next(&self) -> Result<QueueState, ApiError> {
        Ok(self.core.clear_up_next()?)
    }
    #[frb(sync)]
    pub fn undo_queue(&self) -> Result<QueueState, ApiError> {
        Ok(self.core.undo_queue()?)
    }
    #[frb(sync)]
    pub fn set_shuffle(&self, on: bool) -> Result<QueueState, ApiError> {
        Ok(self.core.set_shuffle(on)?)
    }
    #[frb(sync)]
    pub fn set_repeat(&self, mode: RepeatMode) -> Result<QueueState, ApiError> {
        Ok(self.core.set_repeat(mode)?)
    }
    #[frb(sync)]
    pub fn set_autoplay(&self, enabled: bool) -> Result<QueueState, ApiError> {
        Ok(self.core.set_autoplay(enabled)?)
    }

    // Phase 7: handoff and remote control (board 12)
    #[frb(sync)]
    pub fn output_devices(&self) -> Result<OutputDevices, ApiError> {
        Ok(self.core.output_devices()?)
    }
    pub async fn rename_device(&self, device_id: String, name: String) -> Result<(), ApiError> {
        Ok(self.core.rename_device(device_id, name).await?)
    }
    pub async fn hand_off_to(&self, device_id: String) -> Result<(), ApiError> {
        Ok(self.core.hand_off_to(device_id).await?)
    }
    #[frb(sync)]
    pub fn handoff_ready(&self, transfer_id: String) -> Result<i64, ApiError> {
        Ok(self.core.handoff_ready(transfer_id)?)
    }
    #[frb(sync)]
    pub fn handoff_failed(&self, transfer_id: String, reason: String) -> Result<(), ApiError> {
        Ok(self.core.handoff_failed(transfer_id, reason)?)
    }
    pub async fn pull_from(&self, device_id: String) -> Result<(), ApiError> {
        Ok(self.core.pull_from(device_id).await?)
    }
    #[frb(sync)]
    pub fn dismiss_continue(&self, device_id: String) -> Result<(), ApiError> {
        Ok(self.core.dismiss_continue(device_id)?)
    }
    pub async fn remote_command(
        &self,
        device_id: String,
        command: RemoteCommand,
    ) -> Result<(), ApiError> {
        Ok(self.core.remote_command(device_id, command).await?)
    }
    pub async fn remote_queue(&self, device_id: String) -> Result<RemoteQueue, ApiError> {
        Ok(self.core.remote_queue(device_id).await?)
    }
    #[frb(sync)]
    pub fn control_only(&self, device_id: String) -> Result<Option<OutputDevice>, ApiError> {
        Ok(self.core.control_only(device_id)?)
    }
    #[frb(sync)]
    pub fn stop_remote_control(&self) -> Result<(), ApiError> {
        Ok(self.core.stop_remote_control()?)
    }
    #[frb(sync)]
    pub fn playback_paused(&self, position_ms: i64) -> Result<(), ApiError> {
        Ok(self.core.playback_paused(position_ms)?)
    }
    #[frb(sync)]
    pub fn playback_resumed(&self, position_ms: i64) -> Result<(), ApiError> {
        Ok(self.core.playback_resumed(position_ms)?)
    }
    #[frb(sync)]
    pub fn set_volume_level(&self, level: f64) -> Result<(), ApiError> {
        Ok(self.core.set_volume_level(level)?)
    }

    // Phase 9, WP1: the sleep timer (board 31)
    #[frb(sync)]
    pub fn set_sleep_timer(&self, spec: SleepTimerSpec) -> Result<SleepTimer, ApiError> {
        Ok(self.core.set_sleep_timer(spec)?)
    }
    #[frb(sync)]
    pub fn extend_sleep_timer(&self, minutes: u32) -> Result<SleepTimer, ApiError> {
        Ok(self.core.extend_sleep_timer(minutes)?)
    }
    #[frb(sync)]
    pub fn cancel_sleep_timer(&self) -> Result<Option<SleepTimer>, ApiError> {
        Ok(self.core.cancel_sleep_timer()?)
    }
    #[frb(sync)]
    pub fn restore_sleep_timer(&self, timer: SleepTimer) -> Result<SleepTimer, ApiError> {
        Ok(self.core.restore_sleep_timer(timer)?)
    }
    #[frb(sync)]
    pub fn sleep_timer(&self) -> Result<Option<SleepTimer>, ApiError> {
        Ok(self.core.sleep_timer()?)
    }
    #[frb(sync)]
    pub fn sleep_timer_ended(&self, listened_ms: i64) -> Result<(), ApiError> {
        Ok(self.core.sleep_timer_ended(listened_ms)?)
    }
    #[frb(sync)]
    pub fn sleep_fade_plan(
        &self,
        position_ms: i64,
        duration_ms: i64,
    ) -> Result<SleepFadePlan, ApiError> {
        Ok(self.core.sleep_fade_plan(position_ms, duration_ms)?)
    }
    /// Testing only: a timer of `seconds`.
    #[frb(sync)]
    pub fn set_sleep_timer_seconds(&self, seconds: u32) -> Result<SleepTimer, ApiError> {
        Ok(self.core.set_sleep_timer_seconds(seconds)?)
    }

    // playback reports
    #[frb(sync)]
    pub fn playback_started(&self, uid: i64, utc_offset_minutes: i32) -> Result<(), ApiError> {
        Ok(self.core.playback_started(uid, utc_offset_minutes)?)
    }
    #[frb(sync)]
    pub fn playback_progress(&self, position_ms: i64, listened_ms: i64) -> Result<(), ApiError> {
        Ok(self.core.playback_progress(position_ms, listened_ms)?)
    }
    #[frb(sync)]
    pub fn playback_ended(
        &self,
        reason: EndReason,
        listened_ms: i64,
    ) -> Result<Option<QueueEntry>, ApiError> {
        Ok(self.core.playback_ended(reason, listened_ms)?)
    }
    #[frb(sync)]
    pub fn lyric_line_tapped(&self, line_index: u32, line_start_ms: i64) -> Result<(), ApiError> {
        Ok(self.core.lyric_line_tapped(line_index, line_start_ms)?)
    }
    #[frb(sync)]
    pub fn set_listening_mode(&self, mode: ListeningMode) -> Result<(), ApiError> {
        Ok(self.core.set_listening_mode(mode)?)
    }
    #[frb(sync)]
    pub fn listening_state(&self) -> Result<ListeningState, ApiError> {
        Ok(self.core.listening_state()?)
    }
    #[frb(sync)]
    pub fn set_learning(&self, on: bool) -> Result<ListeningState, ApiError> {
        Ok(self.core.set_learning(on)?)
    }
    #[frb(sync)]
    pub fn set_private_listening(&self, on: bool) -> Result<ListeningState, ApiError> {
        Ok(self.core.set_private_listening(on)?)
    }
    #[frb(sync)]
    pub fn explicit_filter(&self) -> Result<ExplicitFilter, ApiError> {
        Ok(self.core.explicit_filter()?)
    }
    #[frb(sync)]
    pub fn set_hide_explicit(
        &self,
        hide: bool,
        pin: Option<String>,
    ) -> Result<ExplicitFilter, ApiError> {
        Ok(self.core.set_hide_explicit(hide, pin)?)
    }
    #[frb(sync)]
    pub fn online_lyrics(&self) -> Result<OnlineLyrics, ApiError> {
        Ok(self.core.online_lyrics()?)
    }
    #[frb(sync)]
    pub fn set_online_lyrics(&self, enabled: bool) -> Result<OnlineLyrics, ApiError> {
        Ok(self.core.set_online_lyrics(enabled)?)
    }
    pub async fn recap(
        &self,
        year: i32,
        packs: Vec<String>,
        southern: bool,
        utc_offset_minutes: i32,
    ) -> Result<String, ApiError> {
        Ok(self
            .core
            .recap(year, packs, southern, utc_offset_minutes)
            .await?)
    }
    pub async fn recap_month(
        &self,
        year: i32,
        month: u32,
        packs: Vec<String>,
        southern: bool,
        utc_offset_minutes: i32,
    ) -> Result<String, ApiError> {
        Ok(self
            .core
            .recap_month(year, month, packs, southern, utc_offset_minutes)
            .await?)
    }
    #[frb(sync)]
    pub fn remove_from_library(&self, song_ids: Vec<i64>) -> Result<u32, ApiError> {
        Ok(self.core.remove_from_library(song_ids)?)
    }
    #[frb(sync)]
    pub fn removed_from_library(&self) -> Result<Vec<RemovedSong>, ApiError> {
        Ok(self.core.removed_from_library()?)
    }
    #[frb(sync)]
    pub fn restore_to_library(&self, song_keys: Vec<String>) -> Result<u32, ApiError> {
        Ok(self.core.restore_to_library(song_keys)?)
    }
    #[frb(sync)]
    pub fn artist_top_songs(&self, artist_id: i64, limit: u32) -> Result<Vec<Song>, ApiError> {
        Ok(self.core.artist_top_songs(artist_id, limit)?)
    }
    #[frb(sync)]
    pub fn similar_artists(
        &self,
        artist_id: i64,
        limit: u32,
    ) -> Result<Vec<ArtistSummary>, ApiError> {
        Ok(self.core.similar_artists(artist_id, limit)?)
    }
    #[frb(sync)]
    pub fn smart_shuffle_up_next(&self) -> Result<QueueState, ApiError> {
        Ok(self.core.smart_shuffle_up_next()?)
    }
    #[frb(sync)]
    pub fn rename_server(&self, source_id: i64, name: Option<String>) -> Result<(), ApiError> {
        Ok(self.core.rename_server(source_id, name)?)
    }
    pub async fn check_server(&self, source_id: i64) -> Result<ServerHealth, ApiError> {
        Ok(self.core.check_server(source_id).await?)
    }
    #[frb(sync)]
    pub fn sync_listening(&self) -> Result<bool, ApiError> {
        Ok(self.core.sync_listening()?)
    }
    #[frb(sync)]
    pub fn set_sync_listening(&self, on: bool) -> Result<(), ApiError> {
        Ok(self.core.set_sync_listening(on)?)
    }
    #[frb(sync)]
    pub fn connections(&self) -> Result<Vec<ContactedAddress>, ApiError> {
        Ok(self.core.connections()?)
    }
    #[frb(sync)]
    pub fn record_connection(&self, url: String) {
        self.core.record_connection(url)
    }
    #[frb(sync)]
    pub fn set_profile_avatar(
        &self,
        profile_id: String,
        image_path: Option<String>,
    ) -> Result<(), ApiError> {
        Ok(self.core.set_profile_avatar(profile_id, image_path)?)
    }
    pub async fn sign_out_profile(
        &self,
        profile_id: String,
        tokens: Vec<SourceToken>,
    ) -> Result<bool, ApiError> {
        Ok(self.core.sign_out_profile(profile_id, tokens).await?)
    }
    pub async fn discover_companions(
        &self,
        timeout_ms: u32,
    ) -> Result<Vec<FoundCompanion>, ApiError> {
        Ok(self.core.discover_companions(timeout_ms).await?)
    }
    pub async fn household_learning(&self) -> Result<HouseholdLearning, ApiError> {
        Ok(self.core.household_learning().await?)
    }
    pub async fn set_household_learning(&self, on: bool) -> Result<HouseholdLearning, ApiError> {
        Ok(self.core.set_household_learning(on).await?)
    }
    #[frb(sync)]
    pub fn mix_settings(&self) -> Result<MixSettings, ApiError> {
        Ok(self.core.mix_settings()?)
    }
    #[frb(sync)]
    pub fn set_mix_settings(
        &self,
        enabled: bool,
        refresh_hour: u32,
    ) -> Result<MixSettings, ApiError> {
        Ok(self.core.set_mix_settings(enabled, refresh_hour)?)
    }
    #[frb(sync)]
    pub fn recap_enabled(&self) -> Result<bool, ApiError> {
        Ok(self.core.recap_enabled()?)
    }
    #[frb(sync)]
    pub fn set_recap_enabled(&self, enabled: bool) -> Result<(), ApiError> {
        Ok(self.core.set_recap_enabled(enabled)?)
    }
    #[frb(sync)]
    pub fn delete_past_recaps(&self) -> Result<(), ApiError> {
        Ok(self.core.delete_past_recaps()?)
    }
    pub async fn recap_kept_years(&self) -> Result<Vec<i32>, ApiError> {
        Ok(self.core.recap_kept_years().await?)
    }
    #[frb(sync)]
    pub fn recap_years(&self) -> Result<Vec<i32>, ApiError> {
        Ok(self.core.recap_years()?)
    }
    #[frb(sync)]
    pub fn recap_progress(&self, year: i32) -> Result<Option<RecapProgress>, ApiError> {
        Ok(self.core.recap_progress(year)?)
    }
    #[frb(sync)]
    pub fn set_recap_progress(
        &self,
        year: i32,
        card: u32,
        finished: bool,
    ) -> Result<RecapProgress, ApiError> {
        Ok(self.core.set_recap_progress(year, card, finished)?)
    }
    #[frb(sync)]
    pub fn recap_songs(&self, song_keys: Vec<String>) -> Result<Vec<RecapSong>, ApiError> {
        Ok(self.core.recap_songs(song_keys)?)
    }

    // streams, artwork, lyrics
    #[frb(sync)]
    pub fn stream_for(&self, song_id: i64, network: Network) -> Result<StreamInfo, ApiError> {
        Ok(self.core.stream_for(song_id, network)?)
    }

    // Phase 8: downloads and offline.
    #[frb(sync)]
    pub fn download(&self, target: DownloadTarget) -> Result<DownloadedItem, ApiError> {
        Ok(self.core.download(target)?)
    }
    #[frb(sync)]
    pub fn remove_download(&self, target: DownloadTarget) -> Result<(), ApiError> {
        Ok(self.core.remove_download(target)?)
    }
    #[frb(sync)]
    pub fn remove_all_downloads(&self) -> Result<u32, ApiError> {
        Ok(self.core.remove_all_downloads()?)
    }
    #[frb(sync)]
    pub fn pause_download(&self, target: DownloadTarget, paused: bool) -> Result<(), ApiError> {
        Ok(self.core.pause_download(target, paused)?)
    }
    #[frb(sync)]
    pub fn retry_failed_downloads(&self) -> Result<u32, ApiError> {
        Ok(self.core.retry_failed_downloads()?)
    }
    #[frb(sync)]
    pub fn download_marks(&self) -> Result<DownloadMarks, ApiError> {
        Ok(self.core.download_marks()?)
    }
    #[frb(sync)]
    pub fn downloads_overview(&self) -> Result<DownloadsOverview, ApiError> {
        Ok(self.core.downloads_overview()?)
    }
    #[frb(sync)]
    pub fn download_settings(&self) -> Result<DownloadSettings, ApiError> {
        Ok(self.core.download_settings()?)
    }
    #[frb(sync)]
    pub fn set_download_settings(&self, settings: DownloadSettings) -> Result<(), ApiError> {
        Ok(self.core.set_download_settings(settings)?)
    }
    pub async fn run_downloads(
        &self,
        network: Network,
        free_bytes: u64,
    ) -> Result<DownloadRun, ApiError> {
        Ok(self.core.run_downloads(network, free_bytes).await?)
    }
    #[frb(sync)]
    pub fn stop_downloads(&self) {
        self.core.stop_downloads()
    }
    // Phase 10: sound analysis.
    #[frb(sync)]
    pub fn set_sound_model(&self, path: String) -> Result<(), ApiError> {
        Ok(self.core.set_sound_model(path)?)
    }
    #[frb(sync)]
    pub fn sound_settings(&self) -> Result<SoundSettings, ApiError> {
        Ok(self.core.sound_settings()?)
    }
    #[frb(sync)]
    pub fn set_sound_settings(&self, settings: SoundSettings) -> Result<(), ApiError> {
        Ok(self.core.set_sound_settings(settings)?)
    }
    #[frb(sync)]
    pub fn sound_status(&self) -> Result<SoundStatus, ApiError> {
        Ok(self.core.sound_status()?)
    }
    #[frb(sync)]
    pub fn delete_sound_analysis(&self) -> Result<u32, ApiError> {
        Ok(self.core.delete_sound_analysis()?)
    }
    #[frb(sync)]
    pub fn retry_unreadable_sounds(&self) -> Result<u32, ApiError> {
        Ok(self.core.retry_unreadable_sounds()?)
    }
    pub async fn run_sound_analysis(
        &self,
        network: Network,
        power: PowerState,
    ) -> Result<SoundRun, ApiError> {
        Ok(self.core.run_sound_analysis(network, power).await?)
    }
    #[frb(sync)]
    pub fn stop_sound_analysis(&self) {
        self.core.stop_sound_analysis()
    }
    #[frb(sync)]
    pub fn moods(&self) -> Result<Vec<MoodTile>, ApiError> {
        Ok(self.core.moods()?)
    }
    pub async fn train_ranker_if_due(&self) -> Result<bool, ApiError> {
        Ok(self.core.train_ranker_if_due().await?)
    }
    #[frb(sync)]
    pub fn refresh_smart_downloads(&self) -> Result<u32, ApiError> {
        Ok(self.core.refresh_smart_downloads()?)
    }
    #[frb(sync)]
    pub fn remove_unplayed_downloads(&self) -> Result<u32, ApiError> {
        Ok(self.core.remove_unplayed_downloads()?)
    }
    #[frb(sync)]
    pub fn set_connectivity(
        &self,
        online: bool,
        network: Network,
        cached_keys: Vec<String>,
    ) -> Result<(), ApiError> {
        Ok(self.core.set_connectivity(online, network, cached_keys)?)
    }
    #[frb(sync)]
    pub fn search_downloaded(&self, query: String) -> Result<SearchResults, ApiError> {
        Ok(self.core.search_downloaded(query)?)
    }
    #[frb(sync)]
    pub fn stream_quality(&self, network: Network) -> Result<StreamQuality, ApiError> {
        Ok(self.core.stream_quality(network)?)
    }
    #[frb(sync)]
    pub fn set_stream_quality(
        &self,
        network: Network,
        quality: StreamQuality,
    ) -> Result<(), ApiError> {
        Ok(self.core.set_stream_quality(network, quality)?)
    }
    #[frb(sync)]
    pub fn set_playback_capabilities(
        &self,
        direct_play_containers: Vec<String>,
        transcode_codec: TranscodeCodec,
    ) -> Result<(), ApiError> {
        Ok(self
            .core
            .set_playback_capabilities(direct_play_containers, transcode_codec)?)
    }
    #[frb(sync)]
    pub fn artwork(
        &self,
        of: ArtworkOf,
        id: i64,
        size_px: u32,
    ) -> Result<ArtworkRequest, ApiError> {
        Ok(self.core.artwork(of, id, size_px)?)
    }
    pub async fn lyrics_raw(&self, song_id: i64) -> Result<Option<String>, ApiError> {
        Ok(self.core.lyrics_raw(song_id).await?)
    }

    // Phase 3: backups
    pub fn backup_profile(&self, profile_id: String, dest_path: String) -> Result<(), ApiError> {
        Ok(self.core.backup_profile(profile_id, dest_path)?)
    }
    pub fn export_profile(
        &self,
        profile_id: String,
        dest_path: String,
    ) -> Result<ExportSummary, ApiError> {
        Ok(self.core.export_profile(profile_id, dest_path)?)
    }
    pub fn restore_profile(&self, profile_id: String, from_path: String) -> Result<(), ApiError> {
        Ok(self.core.restore_profile(profile_id, from_path)?)
    }

    // Phase 3: lyrics and palettes
    pub async fn lyrics(&self, song_id: i64) -> Result<Option<SongLyrics>, ApiError> {
        Ok(self.core.lyrics(song_id).await?)
    }
    /// Ask again, even where a source said it had none ("Search again").
    pub async fn refresh_lyrics(&self, song_id: i64) -> Result<Option<SongLyrics>, ApiError> {
        Ok(self.core.refresh_lyrics(song_id).await?)
    }
    pub async fn fetch_lyrics_ahead(&self, max_songs: u32) -> Result<u32, ApiError> {
        Ok(self.core.fetch_lyrics_ahead(max_songs).await?)
    }
    pub async fn album_palette(&self, album_id: i64) -> Result<Option<ArtworkPalette>, ApiError> {
        Ok(self.core.album_palette(album_id).await?)
    }
    pub async fn playlist_palette(
        &self,
        playlist_id: i64,
    ) -> Result<Option<ArtworkPalette>, ApiError> {
        Ok(self.core.playlist_palette(playlist_id).await?)
    }

    // Phase 3: skips
    #[frb(sync)]
    pub fn skip_next(&self, origin: SkipOrigin) -> Result<QueueState, ApiError> {
        Ok(self.core.skip_next(origin)?)
    }
    #[frb(sync)]
    pub fn skip_previous(
        &self,
        origin: SkipOrigin,
        position_ms: i64,
    ) -> Result<PreviousResult, ApiError> {
        Ok(self.core.skip_previous(origin, position_ms)?)
    }
    #[frb(sync)]
    pub fn next_target(&self) -> Result<SkipTarget, ApiError> {
        Ok(self.core.next_target()?)
    }
    #[frb(sync)]
    pub fn previous_target(&self) -> Result<SkipTarget, ApiError> {
        Ok(self.core.previous_target()?)
    }
    #[frb(sync)]
    pub fn playback_interrupted(&self, kind: InterruptionKind) -> Result<(), ApiError> {
        Ok(self.core.playback_interrupted(kind)?)
    }
    #[frb(sync)]
    pub fn playback_seeked(&self, from_ms: i64, to_ms: i64) -> Result<(), ApiError> {
        Ok(self.core.playback_seeked(from_ms, to_ms)?)
    }

    // Phase 3: playlists and likes
    #[frb(sync)]
    pub fn drop_preview(
        &self,
        target: DropTarget,
        song_ids: Vec<i64>,
    ) -> Result<DropPreview, ApiError> {
        Ok(self.core.drop_preview(target, song_ids)?)
    }
    #[frb(sync)]
    pub fn add_to(
        &self,
        target: DropTarget,
        song_ids: Vec<i64>,
        position: Option<u32>,
        allow_duplicates: bool,
    ) -> Result<EditResult, ApiError> {
        Ok(self
            .core
            .add_to(target, song_ids, position, allow_duplicates)?)
    }
    #[frb(sync)]
    pub fn like(&self, song_ids: Vec<i64>) -> Result<EditResult, ApiError> {
        Ok(self.core.like(song_ids)?)
    }
    #[frb(sync)]
    pub fn unlike(&self, song_ids: Vec<i64>) -> Result<EditResult, ApiError> {
        Ok(self.core.unlike(song_ids)?)
    }
    #[frb(sync)]
    pub fn are_liked(&self, song_ids: Vec<i64>) -> Result<Vec<bool>, ApiError> {
        Ok(self.core.are_liked(song_ids)?)
    }
    #[frb(sync)]
    pub fn liked_songs(&self, offset: u32, limit: u32) -> Result<Vec<Song>, ApiError> {
        Ok(self.core.liked_songs(offset, limit)?)
    }
    #[frb(sync)]
    pub fn remove_from_playlist(
        &self,
        playlist_id: i64,
        positions: Vec<u32>,
    ) -> Result<EditResult, ApiError> {
        Ok(self.core.remove_from_playlist(playlist_id, positions)?)
    }
    #[frb(sync)]
    pub fn move_in_playlist(
        &self,
        playlist_id: i64,
        from_position: u32,
        to_position: u32,
    ) -> Result<EditResult, ApiError> {
        Ok(self
            .core
            .move_in_playlist(playlist_id, from_position, to_position)?)
    }
    #[frb(sync)]
    pub fn rename_playlist(&self, playlist_id: i64, name: String) -> Result<EditResult, ApiError> {
        Ok(self.core.rename_playlist(playlist_id, name)?)
    }
    /// Delete a playlist, here at once and on the server when it can be reached.
    /// No Undo: ask first.
    #[frb(sync)]
    pub fn delete_playlist(&self, playlist_id: i64) -> Result<EditResult, ApiError> {
        Ok(self.core.delete_playlist(playlist_id)?)
    }
    #[frb(sync)]
    pub fn undo(&self, edit_id: String) -> Result<(), ApiError> {
        Ok(self.core.undo(edit_id)?)
    }
    #[frb(sync)]
    pub fn pending_edits(&self) -> Result<u32, ApiError> {
        Ok(self.core.pending_edits()?)
    }
    pub async fn send_edits(&self) -> Result<SentEdits, ApiError> {
        Ok(self.core.send_edits().await?)
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn errors_flatten_with_their_details() {
        let e: ApiError = EncoreError::CertificateUntrusted {
            sha256: "ab".into(),
            reason: "m".into(),
        }
        .into();
        assert_eq!(
            (e.kind, e.sha256.as_deref()),
            (ErrorKind::CertificateUntrusted, Some("ab"))
        );
        let e: ApiError = EncoreError::Server {
            status: 503,
            reason: "m".into(),
            detail: "d".into(),
        }
        .into();
        assert_eq!((e.status, e.detail.as_deref()), (Some(503), Some("d")));
    }

    #[test]
    fn the_handle_works_without_a_profile() {
        let dir = std::env::temp_dir().join(format!("encore-dart-{}", std::process::id()));
        let e = Encore::create(CoreConfig {
            data_dir: dir.to_string_lossy().into_owned(),
            device_id: "d".into(),
            device_name: "n".into(),
            platform: "test".into(),
        })
        .unwrap();
        assert!(e.profiles().unwrap().is_empty());
        assert_eq!(e.servers().unwrap_err().kind, ErrorKind::NoProfile);
        let _ = std::fs::remove_dir_all(dir);
    }
}
