//! The owner's status page (plan sections 5 and 12; ADR server-0001): background jobs,
//! every profile's devices with Sign out, and what the server stores.
//!
//! Two locks. Like `/admin/status`, it answers only on the home network, never through a
//! proxy or tunnel. And since it names people and can sign their devices out, everything
//! but the empty page itself also needs the admin key: 32 random letters kept in the data
//! folder (`admin.key`), shown by `encore-server admin-key` on the server's own machine.
//! The key travels only in a request header the page's own script sets, so another web
//! page can't use a visitor's browser to reach it.

use std::net::SocketAddr;
use std::path::Path;
use std::sync::Arc;
use std::time::Instant;

use axum::Json;
use axum::extract::{ConnectInfo, Path as UrlPath, State};
use axum::http::{HeaderMap, StatusCode, header};
use axum::response::{IntoResponse, Response};
use serde::Serialize;
use sha2::{Digest, Sha256};

use crate::error::ApiError;
use crate::{AppState, DB_FILE, is_local, now_ms};

/// The key's file in the data folder.
pub(crate) const KEY_FILE: &str = "admin.key";
/// The header the page sends it in.
pub(crate) const KEY_HEADER: &str = "x-encore-admin-key";

/// Headers a reverse proxy or tunnel adds. A request carrying one came through a
/// proxy, whose own address (often this machine's) says nothing about where the
/// request started, so it is not taken as from the home network.
const PROXY_HEADERS: [&str; 6] = [
    "forwarded",
    "x-forwarded-for",
    "x-real-ip",
    "cf-connecting-ip",
    "true-client-ip",
    "tailscale-user-login",
];

/// A new random key.
pub(crate) fn new_key() -> String {
    let mut bytes = [0u8; 16];
    getrandom::fill(&mut bytes).expect("the operating system's random source");
    bytes.iter().map(|b| format!("{b:02x}")).collect()
}

/// The data folder's admin key, made on first use (readable by its owner only, where the
/// system has such a thing).
pub(crate) fn ensure_key(data_dir: &Path) -> Result<String, String> {
    let path = data_dir.join(KEY_FILE);
    let read = || -> Option<String> {
        let key = std::fs::read_to_string(&path).ok()?.trim().to_owned();
        (key.len() >= 16).then_some(key)
    };
    if let Some(key) = read() {
        return Ok(key);
    }
    let key = new_key();
    let mut options = std::fs::OpenOptions::new();
    options.write(true).create(true).truncate(true);
    #[cfg(unix)]
    {
        use std::os::unix::fs::OpenOptionsExt;
        options.mode(0o600);
    }
    options
        .open(&path)
        .and_then(|mut f| std::io::Write::write_all(&mut f, format!("{key}\n").as_bytes()))
        .map_err(|e| format!("can't write {}: {e}", path.display()))?;
    Ok(key)
}

/// Only the home network, never through a proxy or tunnel (security review, 27 November
/// 2026).
pub(crate) fn require_local(addr: SocketAddr, headers: &HeaderMap) -> Result<(), ApiError> {
    let proxied = PROXY_HEADERS.iter().any(|h| headers.contains_key(*h));
    if proxied || !is_local(addr.ip()) {
        return Err(ApiError::Forbidden(
            "The status page answers only on the home network.".into(),
        ));
    }
    Ok(())
}

fn require_owner(state: &AppState, addr: SocketAddr, headers: &HeaderMap) -> Result<(), ApiError> {
    require_local(addr, headers)?;
    let given = headers
        .get(KEY_HEADER)
        .and_then(|v| v.to_str().ok())
        .unwrap_or("")
        .trim();
    // Compared as hashes, so the time taken says nothing about the key.
    if Sha256::digest(given.as_bytes()) == Sha256::digest(state.admin_key.as_bytes()) {
        return Ok(());
    }
    state
        .admin_tries
        .take(addr.ip(), Instant::now())
        .map_err(|retry_after_s| ApiError::TooManyRequests { retry_after_s })?;
    Err(ApiError::Unauthorized(
        "That isn't the admin key. Run `encore-server admin-key` on the server.".into(),
    ))
}

#[derive(Debug, Serialize)]
pub(crate) struct Job {
    /// "mixes", "training" or "recap".
    pub kind: &'static str,
    pub user_name: String,
    pub started_utc_ms: i64,
    /// None while it runs.
    pub finished_utc_ms: Option<i64>,
}

#[derive(Debug, Serialize)]
pub(crate) struct AdminDevice {
    pub device_id: String,
    pub profile_id: i64,
    pub user_name: String,
    pub name: String,
    pub platform: String,
    pub added_utc_ms: i64,
    pub last_seen_utc_ms: i64,
    pub signed_out: bool,
}

#[derive(Debug, Clone, Serialize)]
pub(crate) struct ProfileStorage {
    pub user_name: String,
    pub events: i64,
    pub event_bytes: i64,
    pub song_list_bytes: i64,
    pub recaps: i64,
}

#[derive(Debug, Serialize)]
pub(crate) struct Storage {
    /// The database and its write-ahead log on disk.
    pub database_bytes: u64,
    pub sounds: i64,
    pub cached_lyrics: i64,
    pub profiles: Vec<ProfileStorage>,
}

#[derive(Debug, Serialize)]
pub(crate) struct Overview {
    server_version: &'static str,
    core_version: String,
    uptime_s: u64,
    /// When the hourly recap job last looked; None before its first look.
    recap_checked_utc_ms: Option<i64>,
    /// Running jobs first, then the finished ones since the server started, newest first.
    jobs: Vec<Job>,
    devices: Vec<AdminDevice>,
    storage: Storage,
}

/// `GET /admin/overview`.
pub(crate) async fn overview(
    State(state): State<Arc<AppState>>,
    ConnectInfo(addr): ConnectInfo<SocketAddr>,
    headers: HeaderMap,
) -> Result<Json<Overview>, ApiError> {
    require_owner(&state, addr, &headers)?;
    let names = state.db.profile_names()?;
    let name_of = |id: i64| {
        names
            .iter()
            .find(|(p, _)| *p == id)
            .map_or_else(String::new, |(_, n)| n.clone())
    };
    let jobs = state
        .job_list()
        .into_iter()
        .map(|(profile, kind, started_utc_ms, finished_utc_ms)| Job {
            kind,
            user_name: name_of(profile),
            started_utc_ms,
            finished_utc_ms,
        })
        .collect();
    let devices = state
        .db
        .all_devices()?
        .into_iter()
        .map(|(profile_id, user_name, d)| AdminDevice {
            device_id: d.id,
            profile_id,
            user_name,
            name: d.name,
            platform: d.platform,
            added_utc_ms: d.created_utc_ms,
            last_seen_utc_ms: d.last_seen_utc_ms,
            signed_out: d.revoked,
        })
        .collect();
    let on_disk =
        |name: String| std::fs::metadata(state.config.data_dir.join(name)).map_or(0, |m| m.len());
    let (sounds, cached_lyrics, profiles) = state.db.storage()?;
    Ok(Json(Overview {
        server_version: env!("CARGO_PKG_VERSION"),
        core_version: encore_core::core_version(),
        uptime_s: state.started.elapsed().as_secs(),
        recap_checked_utc_ms: state.recap_checked(),
        jobs,
        devices,
        storage: Storage {
            database_bytes: on_disk(DB_FILE.to_owned()) + on_disk(format!("{DB_FILE}-wal")),
            sounds,
            cached_lyrics,
            profiles,
        },
    }))
}

/// `POST /admin/devices/{id}/sign-out`: as `encore-server revoke-device`, with the live
/// link closed at once.
pub(crate) async fn sign_out_device(
    State(state): State<Arc<AppState>>,
    ConnectInfo(addr): ConnectInfo<SocketAddr>,
    headers: HeaderMap,
    UrlPath(id): UrlPath<String>,
) -> Result<StatusCode, ApiError> {
    require_owner(&state, addr, &headers)?;
    let Some(profile) = state.db.profile_of_device(&id)? else {
        return Err(ApiError::NotFound("No such device.".into()));
    };
    state.db.revoke_any_device(&id, now_ms())?;
    state.live.kick(profile, Some(&id));
    state.live.devices_changed(profile);
    Ok(StatusCode::NO_CONTENT)
}

/// `POST /admin/devices/{id}/forget`: a signed-out device may sign in again.
pub(crate) async fn forget_device(
    State(state): State<Arc<AppState>>,
    ConnectInfo(addr): ConnectInfo<SocketAddr>,
    headers: HeaderMap,
    UrlPath(id): UrlPath<String>,
) -> Result<StatusCode, ApiError> {
    require_owner(&state, addr, &headers)?;
    let profile = state.db.profile_of_device(&id)?;
    if !state.db.forget_device(None, &id)? {
        return Err(ApiError::NotFound(
            "No signed-out device has that ID.".into(),
        ));
    }
    if let Some(profile) = profile {
        state.live.devices_changed(profile);
    }
    Ok(StatusCode::NO_CONTENT)
}

/// One of the page's files, with headers that let it load nothing from anywhere else and
/// not be framed.
fn file(
    state_addr: SocketAddr,
    headers: &HeaderMap,
    content_type: &'static str,
    body: &'static str,
) -> Response {
    if let Err(e) = require_local(state_addr, headers) {
        return e.into_response();
    }
    (
        [
            (header::CONTENT_TYPE, content_type),
            (header::CACHE_CONTROL, "no-store"),
            (header::X_CONTENT_TYPE_OPTIONS, "nosniff"),
            (header::X_FRAME_OPTIONS, "DENY"),
            (header::REFERRER_POLICY, "no-referrer"),
            (
                header::CONTENT_SECURITY_POLICY,
                "default-src 'none'; script-src 'self'; style-src 'self'; connect-src 'self'; \
                 base-uri 'none'; form-action 'none'; frame-ancestors 'none'",
            ),
        ],
        body,
    )
        .into_response()
}

/// `GET /admin`.
pub(crate) async fn page(
    ConnectInfo(addr): ConnectInfo<SocketAddr>,
    headers: HeaderMap,
) -> Response {
    file(addr, &headers, "text/html; charset=utf-8", PAGE)
}

/// `GET /admin/app.js`.
pub(crate) async fn script(
    ConnectInfo(addr): ConnectInfo<SocketAddr>,
    headers: HeaderMap,
) -> Response {
    file(addr, &headers, "text/javascript; charset=utf-8", SCRIPT)
}

/// `GET /admin/style.css`.
pub(crate) async fn style(
    ConnectInfo(addr): ConnectInfo<SocketAddr>,
    headers: HeaderMap,
) -> Response {
    file(addr, &headers, "text/css; charset=utf-8", STYLE)
}

const PAGE: &str = include_str!("admin/index.html");
const SCRIPT: &str = include_str!("admin/app.js");
const STYLE: &str = include_str!("admin/style.css");
