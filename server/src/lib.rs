//! The companion server (plan section 5): profiles, sign-in by media-server token,
//! the synced event log, and a status page. It never stores music. Auth, sync and
//! status are Phase 4; mixes Phase 5; the live link (`/ws`: presence, handoff,
//! remote control) Phase 7; jobs and recaps arrive in their own phases.

mod admin;
mod auth;
mod choices;
mod config;
mod db;
mod discovery;
mod error;
mod household;
mod limit;
mod live;
mod lyrics;
mod recap;
mod recs;
mod sound;
mod sync;
#[cfg(test)]
mod tests;
mod tv;
mod tv_recap;
mod web;

use std::collections::HashMap;
use std::net::{IpAddr, SocketAddr};
use std::path::Path;
use std::sync::{Arc, Mutex};
use std::time::{Duration, Instant};

use axum::extract::{ConnectInfo, DefaultBodyLimit, State};
use axum::routing::{delete, get, post};
use axum::{Json, Router};
use serde::Serialize;
use tokio::sync::Notify;

pub use auth::{CheckError, CheckFuture, CheckedUser, JellyfinCheck, MediaCheck};
pub use config::{ANNOUNCE_URL_ENV, DISCOVERY_ENV, SERVER_NAME_ENV};
pub use config::{
    BIND_ENV, Config, DATA_DIR_ENV, DEFAULT_BIND, JELLYFIN_URLS_ENV, MEDIA_URLS_ENV,
    ONLINE_LYRICS_ENV, bind_address, jellyfin_urls,
};
pub use db::{DeviceRow, Event, Status};
pub use discovery::start_discovery;
pub use live::{MAX_MESSAGE_BYTES, MAX_PER_SECOND, PING_EVERY};
pub use lyrics::{LRCLIB_URL, PROVIDER as LYRICS_PROVIDER, user_agent as lyrics_user_agent};
pub use recap::run_due as run_due_recaps;
pub use recs::history_from;
pub use sync::{MAX_PULL, MAX_PUSH};
pub use web::{PLAYER_ORIGINS_ENV, WEB_DIR_ENV, player_origins, with_web_player};

use error::ApiError;

/// The database file inside the data folder.
pub const DB_FILE: &str = "encore-server.sqlite";

pub(crate) fn now_ms() -> i64 {
    std::time::SystemTime::now()
        .duration_since(std::time::UNIX_EPOCH)
        .map(|d| d.as_millis() as i64)
        .unwrap_or(0)
}

/// Everything a request handler shares.
#[derive(Debug)]
pub struct AppState {
    db: db::Db,
    check: Arc<dyn MediaCheck>,
    limiter: limit::RateLimiter,
    /// Every sign-in attempt, from all clients together.
    sign_ins: limit::RateLimiter,
    /// Token refreshes, per client.
    refreshes: limit::RateLimiter,
    /// One waiter per profile, woken when one of its devices pushes.
    waiters: Mutex<HashMap<i64, Arc<Notify>>>,
    /// Open live links (Phase 7).
    live: live::Hub,
    /// Heavy jobs running now (with when each began), one of each kind per profile.
    jobs: Mutex<HashMap<(i64, &'static str), i64>>,
    /// The jobs finished since the server started, newest last: for the status page.
    finished: Mutex<std::collections::VecDeque<JobRun>>,
    /// When the hourly recap job last looked (0: not yet).
    recap_checked: std::sync::atomic::AtomicI64,
    /// The status page's key, and the wrong guesses at it per client.
    admin_key: String,
    admin_tries: limit::RateLimiter,
    /// Online lyrics from LRCLIB (ADR core-0027).
    lyrics: lyrics::Lyrics,
    config: Config,
    started: Instant,
}

impl AppState {
    /// Open (or create) the database in `config.data_dir`.
    pub fn open(config: Config, check: Arc<dyn MediaCheck>) -> Result<AppState, String> {
        std::fs::create_dir_all(&config.data_dir)
            .map_err(|e| format!("can't make {}: {e}", config.data_dir.display()))?;
        let path = config.data_dir.join(DB_FILE);
        let db = db::Db::open(&path).map_err(|e| format!("can't open {}: {e}", path.display()))?;
        db.begin_log_run(now_ms())
            .map_err(|e| format!("can't open {}: {e}", path.display()))?;
        let key = admin::ensure_key(&config.data_dir)?;
        let mut state = AppState::with_db(db, config, check);
        state.admin_key = key;
        Ok(state)
    }

    fn with_db(db: db::Db, config: Config, check: Arc<dyn MediaCheck>) -> AppState {
        AppState {
            db,
            check,
            limiter: limit::RateLimiter::new(10, Duration::from_secs(60)),
            sign_ins: limit::RateLimiter::new(60, Duration::from_secs(60)),
            refreshes: limit::RateLimiter::new(120, Duration::from_secs(60)),
            waiters: Mutex::new(HashMap::new()),
            live: live::Hub::default(),
            jobs: Mutex::new(HashMap::new()),
            finished: Mutex::new(Default::default()),
            recap_checked: std::sync::atomic::AtomicI64::new(0),
            // `open` replaces this with the data folder's own.
            admin_key: admin::new_key(),
            admin_tries: limit::RateLimiter::new(10, Duration::from_secs(60)),
            lyrics: lyrics::Lyrics::new(
                None,
                url::Url::parse(lyrics::LRCLIB_URL).expect("LRCLIB's address"),
            ),
            config,
            started: Instant::now(),
        }
    }

    /// Ask LRCLIB through `transport` (the real HTTP client, or a stand-in in tests), at
    /// `base` (LRCLIB's own address unless a test says otherwise). Without this, lookups
    /// answer "try later".
    pub fn with_lyrics(
        mut self,
        transport: Arc<dyn encore_sources::Transport>,
        base: &str,
    ) -> Self {
        let base = url::Url::parse(base)
            .unwrap_or_else(|_| url::Url::parse(lyrics::LRCLIB_URL).expect("LRCLIB's address"));
        self.lyrics = lyrics::Lyrics::new(Some(transport), base);
        self
    }

    fn ttl(&self) -> (i64, i64) {
        (
            self.config.access_ttl.as_millis() as i64,
            self.config.refresh_ttl.as_millis() as i64,
        )
    }

    fn waiter(&self, profile_id: i64) -> Arc<Notify> {
        self.waiters
            .lock()
            .unwrap_or_else(|p| p.into_inner())
            .entry(profile_id)
            .or_default()
            .clone()
    }

    /// Start a heavy job (`kind`: mixes or training) for a profile, unless one is still
    /// running: work past its time limit keeps going in the background, so asking again
    /// must not pile up more (security review, 27 November 2026). The guard ends it.
    pub(crate) fn start_job(
        self: &Arc<Self>,
        profile_id: i64,
        kind: &'static str,
    ) -> Option<JobGuard> {
        let mut jobs = self.jobs.lock().unwrap_or_else(|p| p.into_inner());
        if jobs.contains_key(&(profile_id, kind)) {
            return None;
        }
        jobs.insert((profile_id, kind), now_ms());
        Some(JobGuard {
            state: self.clone(),
            key: (profile_id, kind),
        })
    }

    /// The jobs for the status page: running ones, then finished ones, newest first.
    pub(crate) fn job_list(&self) -> Vec<JobRun> {
        let mut running: Vec<JobRun> = self
            .jobs
            .lock()
            .unwrap_or_else(|p| p.into_inner())
            .iter()
            .map(|(&(profile, kind), &started)| (profile, kind, started, None))
            .collect();
        running.sort_by_key(|j| std::cmp::Reverse(j.2));
        let finished = self.finished.lock().unwrap_or_else(|p| p.into_inner());
        running.extend(finished.iter().rev().copied());
        running
    }

    pub(crate) fn recap_checked(&self) -> Option<i64> {
        Some(
            self.recap_checked
                .load(std::sync::atomic::Ordering::Relaxed),
        )
        .filter(|&t| t > 0)
    }

    fn wake(&self, profile_id: i64) {
        self.waiter(profile_id).notify_waiters();
    }

    /// A consistent copy of the database while the server runs.
    pub fn backup_to(&self, dest: &Path) -> Result<(), String> {
        self.db.backup_to(dest).map_err(|e| e.to_string())
    }
}

/// A heavy job: (profile, kind, started, finished).
pub(crate) type JobRun = (i64, &'static str, i64, Option<i64>);

/// The finished jobs the status page remembers.
const JOBS_KEPT: usize = 50;

/// A running heavy job; dropping it (when the work ends) lets the next one start.
#[derive(Debug)]
pub(crate) struct JobGuard {
    state: Arc<AppState>,
    key: (i64, &'static str),
}

impl Drop for JobGuard {
    fn drop(&mut self) {
        let started = self
            .state
            .jobs
            .lock()
            .unwrap_or_else(|p| p.into_inner())
            .remove(&self.key);
        if let Some(started) = started {
            let mut finished = self
                .state
                .finished
                .lock()
                .unwrap_or_else(|p| p.into_inner());
            finished.push_back((self.key.0, self.key.1, started, Some(now_ms())));
            while finished.len() > JOBS_KEPT {
                finished.pop_front();
            }
        }
    }
}

/// `encore-server admin-key`: the status page's key, made now if the server hasn't yet.
pub fn admin_key(data_dir: &Path) -> Result<String, String> {
    if !data_dir.is_dir() {
        return Err(format!("no data folder at {}", data_dir.display()));
    }
    admin::ensure_key(data_dir)
}

/// `encore-server devices`, `revoke-device <id>` and `forget-device <id>`: the server's
/// owner lists every profile's devices and signs one out (a lost phone), or forgets a
/// signed-out one so it may sign in again, from the machine itself, with no sign-in.
/// A running server stops the revoked device's requests at once (its tokens are gone)
/// and closes its live link within a minute. Returns the lines to print.
pub fn devices_command(data_dir: &Path, args: &[String]) -> Result<Vec<String>, String> {
    let path = data_dir.join(DB_FILE);
    if !path.exists() {
        return Err(format!("no database at {}", path.display()));
    }
    let db = db::Db::open(&path).map_err(|e| e.to_string())?;
    devices_command_on(&db, args, now_ms())
}

pub(crate) fn devices_command_on(
    db: &db::Db,
    args: &[String],
    now: i64,
) -> Result<Vec<String>, String> {
    let id = || {
        args.get(1)
            .map(String::as_str)
            .filter(|s| !s.is_empty())
            .ok_or_else(|| format!("usage: encore-server {} <device-id>", args[0]))
    };
    match args.first().map(String::as_str) {
        Some("devices") => {
            let rows = db.all_devices().map_err(|e| e.to_string())?;
            let mut out =
                vec!["profile\tuser\tdevice\tname\tplatform\tlast seen (UTC ms)\tstate".into()];
            for (profile, user, d) in rows {
                out.push(format!(
                    "{profile}\t{user}\t{}\t{}\t{}\t{}\t{}",
                    d.id,
                    d.name,
                    d.platform,
                    d.last_seen_utc_ms,
                    if d.revoked { "signed out" } else { "signed in" }
                ));
            }
            Ok(out)
        }
        Some("revoke-device") => {
            let id = id()?;
            if db.revoke_any_device(id, now).map_err(|e| e.to_string())? {
                Ok(vec![format!(
                    "signed {id} out: it can't sign in again until forgotten"
                )])
            } else {
                Err(format!("no device {id}"))
            }
        }
        Some("forget-device") => {
            let id = id()?;
            if db.forget_device(None, id).map_err(|e| e.to_string())? {
                Ok(vec![format!("forgot {id}: it may sign in again")])
            } else {
                Err(format!("no signed-out device {id}"))
            }
        }
        _ => Err("usage: encore-server devices | revoke-device <id> | forget-device <id>".into()),
    }
}

/// The recap job (plan section 5, "Background jobs"): every hour, build the recaps that are
/// due (`recap::run_due`). Runs until the server stops.
pub fn start_recap_jobs(state: Arc<AppState>) {
    tokio::spawn(async move {
        loop {
            recap::run_due(&state, now_ms()).await;
            tokio::time::sleep(Duration::from_secs(3600)).await;
        }
    });
}

/// `encore-server backup <file>`: a consistent copy of the database in
/// `data_dir`, safe while the server runs (the database is in WAL mode).
pub fn backup_database(data_dir: &Path, dest: &Path) -> Result<(), String> {
    let path = data_dir.join(DB_FILE);
    if !path.exists() {
        return Err(format!("no database at {}", path.display()));
    }
    let db = db::Db::open(&path).map_err(|e| e.to_string())?;
    db.backup_to(dest).map_err(|e| e.to_string())
}

/// The reply to `GET /health`. It names no user, device or library.
#[derive(Debug, Serialize, PartialEq, Eq)]
pub struct Health {
    pub status: &'static str,
    pub server_version: &'static str,
    pub core_version: String,
}

/// All routes. Serve with `into_make_service_with_connect_info::<SocketAddr>()`:
/// sign-in's rate limit and the status page need the client's address.
pub fn app(state: Arc<AppState>) -> Router {
    Router::new()
        .route("/health", get(health))
        // Sign-in bodies are small, and are read only after the rate limit.
        .route(
            "/auth/exchange",
            post(auth::exchange).layer(DefaultBodyLimit::max(16 * 1024)),
        )
        .route(
            "/auth/refresh",
            post(auth::refresh).layer(DefaultBodyLimit::max(16 * 1024)),
        )
        .route("/devices", get(auth::devices))
        .route("/devices/{id}", delete(auth::revoke).patch(auth::rename))
        .route("/ws", get(live::ws))
        .route("/profile", delete(auth::delete_profile))
        .route("/sync/push", post(sync::push))
        .route("/sync/pull", get(sync::pull))
        .route("/admin/status", get(admin_status))
        .route("/admin", get(admin::page))
        .route("/admin/app.js", get(admin::script))
        .route("/admin/style.css", get(admin::style))
        .route("/admin/overview", get(admin::overview))
        .route("/admin/devices/{id}/sign-out", post(admin::sign_out_device))
        .route("/admin/devices/{id}/forget", post(admin::forget_device))
        .route("/recs/home", post(recs::home))
        .route("/tv/plays", post(tv::plays))
        .route("/tv/mixes", get(tv::mixes))
        .route("/tv/recap", get(tv_recap::years))
        .route("/tv/recap/{year}", get(tv_recap::year))
        .route("/recs/model", post(recs::model))
        .route("/sound/lookup", post(sound::lookup))
        .route("/sound/claim", post(sound::claim))
        .route("/sound", axum::routing::put(sound::put))
        .route("/catalog/hash", get(recs::catalog_hash))
        .route("/lyrics/lookup", post(lyrics::lookup))
        .route("/recap/context", axum::routing::put(recap::put_context))
        .route("/recap", get(recap::years))
        .route("/recap/{year}", get(recap::get))
        .route("/household", get(household::get).put(household::put))
        .route("/household/co-listens", get(household::co_listens))
        .layer(DefaultBodyLimit::max(4 * 1024 * 1024))
        // A big library's song list is larger than any other request.
        .route(
            "/catalog",
            axum::routing::put(recs::put_catalog).layer(DefaultBodyLimit::max(64 * 1024 * 1024)),
        )
        .layer(axum::middleware::from_fn(time_limit))
        .with_state(state)
}

/// No request may take longer than this, so a slow client can't hold one open for
/// ever (security review, 27 November 2026). The long poll waits at most 25 s, a big
/// song list uploads well within it, and a WebSocket's upgrade answers at once.
const REQUEST_LIMIT: Duration = Duration::from_secs(120);

async fn time_limit(
    req: axum::extract::Request,
    next: axum::middleware::Next,
) -> axum::response::Response {
    use axum::response::IntoResponse;
    match tokio::time::timeout(REQUEST_LIMIT, next.run(req)).await {
        Ok(r) => r,
        Err(_) => ApiError::Unavailable("The request took too long.".into()).into_response(),
    }
}

async fn health() -> Json<Health> {
    Json(Health {
        status: "ok",
        server_version: env!("CARGO_PKG_VERSION"),
        core_version: encore_core::core_version(),
    })
}

/// Loopback and private addresses: the home network (plan section 12: "admin
/// page bound to the LAN by default").
fn is_local(ip: IpAddr) -> bool {
    match ip {
        IpAddr::V4(v4) => {
            let o = v4.octets();
            v4.is_private()
                || v4.is_loopback()
                || v4.is_link_local()
                || (o[0] == 100 && (o[1] & 0xC0) == 64)
        }
        IpAddr::V6(v6) => {
            if let Some(v4) = v6.to_ipv4_mapped() {
                return is_local(IpAddr::V4(v4));
            }
            let first = v6.segments()[0];
            v6.is_loopback() || (first & 0xFE00) == 0xFC00 || (first & 0xFFC0) == 0xFE80
        }
    }
}

#[derive(Debug, Serialize)]
struct AdminStatus {
    status: &'static str,
    server_version: &'static str,
    uptime_s: u64,
    #[serde(flatten)]
    counts: Status,
}

/// `GET /admin/status`: counts only, and only from the home network, never through a
/// proxy or tunnel (security review, 27 November 2026).
async fn admin_status(
    State(state): State<Arc<AppState>>,
    ConnectInfo(addr): ConnectInfo<SocketAddr>,
    headers: axum::http::HeaderMap,
) -> Result<Json<AdminStatus>, ApiError> {
    admin::require_local(addr, &headers)?;
    Ok(Json(AdminStatus {
        status: "ok",
        server_version: env!("CARGO_PKG_VERSION"),
        uptime_s: state.started.elapsed().as_secs(),
        counts: state.db.status()?,
    }))
}
