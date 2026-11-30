//! The parts of Jellyfin's replies the adapter reads, named as in the 12.0 OpenAPI
//! document (`/api-docs/openapi.json` on the server). Every field is optional,
//! because the server leaves out what it does not know.

use std::collections::HashMap;

use serde::Deserialize;

#[derive(Debug, Clone, Default, Deserialize)]
#[serde(rename_all = "PascalCase", default)]
pub struct PublicSystemInfo {
    pub server_name: Option<String>,
    pub version: Option<String>,
    pub product_name: Option<String>,
    pub id: Option<String>,
    pub startup_wizard_completed: Option<bool>,
}

#[derive(Debug, Clone, Default, Deserialize)]
#[serde(rename_all = "PascalCase", default)]
pub struct UserDto {
    pub id: Option<String>,
    pub name: Option<String>,
    pub server_id: Option<String>,
    /// Set when the user has a profile image.
    pub primary_image_tag: Option<String>,
}

#[derive(Debug, Clone, Default, Deserialize)]
#[serde(rename_all = "PascalCase", default)]
pub struct AuthenticationResult {
    pub user: Option<UserDto>,
    pub access_token: Option<String>,
    pub server_id: Option<String>,
}

#[derive(Debug, Clone, Default, Deserialize)]
#[serde(rename_all = "PascalCase", default)]
pub struct QuickConnectResult {
    pub authenticated: Option<bool>,
    pub secret: Option<String>,
    pub code: Option<String>,
    pub date_added: Option<String>,
}

#[derive(Debug, Clone, Default, Deserialize)]
#[serde(rename_all = "PascalCase", default)]
pub struct NameGuidPair {
    pub name: Option<String>,
    pub id: Option<String>,
}

#[derive(Debug, Clone, Default, Deserialize)]
#[serde(rename_all = "PascalCase", default)]
pub struct BaseItem {
    pub id: Option<String>,
    /// Only when asked for (`enableUserData`): play count, last played, favourite.
    pub user_data: Option<UserItemData>,
    pub name: Option<String>,
    pub sort_name: Option<String>,
    #[serde(rename = "Type")]
    pub kind: Option<String>,
    /// A view's content: "music", "movies", ...; none for a mixed library.
    pub collection_type: Option<String>,
    pub album: Option<String>,
    pub album_id: Option<String>,
    pub album_artist: Option<String>,
    pub album_artists: Option<Vec<NameGuidPair>>,
    pub artist_items: Option<Vec<NameGuidPair>>,
    pub artists: Option<Vec<String>>,
    pub index_number: Option<i64>,
    pub parent_index_number: Option<i64>,
    pub run_time_ticks: Option<i64>,
    pub production_year: Option<i32>,
    pub container: Option<String>,
    pub genres: Option<Vec<String>>,
    pub provider_ids: Option<HashMap<String, Option<String>>>,
    pub date_created: Option<String>,
    pub has_lyrics: Option<bool>,
    pub normalization_gain: Option<f64>,
    pub album_normalization_gain: Option<f64>,
    pub image_tags: Option<HashMap<String, Option<String>>>,
    pub playlist_item_id: Option<String>,
    /// Emby only, when asked for: where its lyrics are (ADR core-0022).
    pub media_streams: Option<Vec<MediaStream>>,
    pub media_sources: Option<Vec<MediaSourceInfo>>,
}

#[derive(Debug, Clone, Default, Deserialize)]
#[serde(rename_all = "PascalCase", default)]
pub struct ItemsResult {
    pub items: Option<Vec<BaseItem>>,
    pub total_record_count: Option<i64>,
    pub start_index: Option<i64>,
    /// Not in the JSON: the server's clock when it answered (HTTP `Date`).
    #[serde(skip)]
    pub server_date_utc_ms: Option<i64>,
}

/// `POST /Playlists` reply.
#[derive(Debug, Clone, Default, Deserialize)]
#[serde(rename_all = "PascalCase", default)]
pub struct PlaylistCreated {
    pub id: Option<String>,
}

/// A user's own data on an item (`enableUserData=true`).
#[derive(Debug, Clone, Default, Deserialize)]
#[serde(rename_all = "PascalCase", default)]
pub struct UserItemData {
    pub play_count: Option<u32>,
    pub last_played_date: Option<String>,
    pub played: Option<bool>,
    pub is_favorite: Option<bool>,
}

/// One stream of a media file (`fields=MediaStreams`). Emby lists a song's lyrics
/// here, as a text subtitle stream (ADR core-0022).
#[derive(Debug, Clone, Default, Deserialize)]
#[serde(rename_all = "PascalCase", default)]
pub struct MediaStream {
    #[serde(rename = "Type")]
    pub kind: Option<String>,
    pub codec: Option<String>,
    pub index: Option<i64>,
    pub is_text_subtitle_stream: Option<bool>,
    pub is_external: Option<bool>,
}

/// One playable version of an item (`fields=MediaSources`); only its ID is read.
#[derive(Debug, Clone, Default, Deserialize)]
#[serde(rename_all = "PascalCase", default)]
pub struct MediaSourceInfo {
    pub id: Option<String>,
}

/// One entry of Emby's `GET /Sessions`.
#[derive(Debug, Clone, Default, Deserialize)]
#[serde(rename_all = "PascalCase", default)]
pub struct SessionInfo {
    pub user_id: Option<String>,
    pub user_name: Option<String>,
    pub device_id: Option<String>,
    pub client: Option<String>,
}

/// Emby's subtitle stream as JSON (`Stream.js`): a lyrics file's lines.
#[derive(Debug, Clone, Default, Deserialize)]
#[serde(rename_all = "PascalCase", default)]
pub struct SubtitleTrack {
    pub track_events: Option<Vec<TrackEvent>>,
}

#[derive(Debug, Clone, Default, Deserialize)]
#[serde(rename_all = "PascalCase", default)]
pub struct TrackEvent {
    pub text: Option<String>,
    pub start_position_ticks: Option<i64>,
}
