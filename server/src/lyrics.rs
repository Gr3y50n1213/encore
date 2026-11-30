//! Online lyrics from LRCLIB, for devices whose profile turned them on (plan section 4,
//! "Lyrics pipeline", point 3; DECISIONS.md: "LRCLIB only, off by default, through the
//! companion server"; ADR core-0027).
//!
//! `POST /lyrics/lookup` with a song's title, artist, album and length. The server asks
//! LRCLIB's `GET /api/get` (https://lrclib.net/docs, read 29 November 2026) with only those
//! four, and a generic `User-Agent: Encore/<version>` that names no person, server or
//! contact. Nothing about the device, the profile or its listening is sent.
//!
//! - **Cache.** Every answer is kept by song (a hash of the four values): found for 30 days,
//!   "none found" for 7 (LRCLIB fetches missing songs in the background, so one may appear
//!   later). Every profile on this server shares it, so each song is looked up once.
//! - **Rate.** One request to LRCLIB at a time, at least 1.5 s apart (at most 40 a minute,
//!   under LRCLIB's 45 for a client that doesn't register), and a device may ask 30 times a
//!   minute. A 429 or 503 is honoured: nothing is asked until its `Retry-After` (plus up to
//!   30% jitter) has passed, and devices are told to try later.
//! - **Off.** `ENCORE_ONLINE_LYRICS=off` turns lookups off on this server.

use std::sync::Arc;
use std::time::{Duration, Instant};

use axum::Json;
use axum::extract::State;
use encore_sources::Transport;
use encore_sources::transport::{Method, Request};
use serde::{Deserialize, Serialize};
use sha2::{Digest, Sha256};
use url::Url;

use crate::auth::Device;
use crate::error::ApiError;
use crate::{AppState, now_ms};

/// The provider's name, shown with the lyrics.
pub const PROVIDER: &str = "LRCLIB";
/// Where LRCLIB answers.
pub const LRCLIB_URL: &str = "https://lrclib.net";

const FOUND_KEEP_MS: i64 = 30 * 24 * 3_600_000;
const NONE_KEEP_MS: i64 = 7 * 24 * 3_600_000;
const GAP: Duration = Duration::from_millis(1_500);
const TIMEOUT: Duration = Duration::from_secs(15);

/// The generic client name LRCLIB sees: no address, name or contact (owner's rule).
pub fn user_agent() -> String {
    format!("Encore/{}", env!("CARGO_PKG_VERSION"))
}

/// The LRCLIB client and its pacing.
#[derive(Debug)]
pub(crate) struct Lyrics {
    transport: Option<Arc<dyn Transport>>,
    base: Url,
    /// One request at a time; holds when the last one was sent and when LRCLIB said to
    /// wait until.
    turn: tokio::sync::Mutex<Pace>,
    /// Per device.
    per_device: crate::limit::RateLimiter,
}

#[derive(Debug, Default)]
struct Pace {
    last: Option<Instant>,
    blocked_until: Option<Instant>,
}

impl Lyrics {
    pub(crate) fn new(transport: Option<Arc<dyn Transport>>, base: Url) -> Lyrics {
        Lyrics {
            transport,
            base,
            turn: tokio::sync::Mutex::new(Pace::default()),
            per_device: crate::limit::RateLimiter::new(30, Duration::from_secs(60)),
        }
    }
}

/// What a device asks about.
#[derive(Debug, Deserialize)]
#[serde(rename_all = "camelCase")]
pub(crate) struct LookupBody {
    title: String,
    artist: String,
    #[serde(default)]
    album: Option<String>,
    #[serde(default)]
    duration_ms: u64,
    /// "Search again": a kept "none found" is asked again.
    #[serde(default)]
    again: bool,
}

/// The answer: `found` (with `synced` LRC and/or `plain` text, or `instrumental`),
/// `none` (LRCLIB has nothing for it), or `later` (LRCLIB is busy or unreachable: ask
/// again after `retryAfterS`).
#[derive(Debug, Clone, Serialize, Deserialize, PartialEq)]
#[serde(rename_all = "camelCase")]
pub(crate) struct LookupReply {
    pub status: String,
    pub provider: String,
    #[serde(default)]
    pub synced: Option<String>,
    #[serde(default)]
    pub plain: Option<String>,
    #[serde(default)]
    pub instrumental: bool,
    #[serde(default)]
    pub retry_after_s: Option<u64>,
}

impl LookupReply {
    fn of(status: &str) -> LookupReply {
        LookupReply {
            status: status.into(),
            provider: PROVIDER.into(),
            synced: None,
            plain: None,
            instrumental: false,
            retry_after_s: None,
        }
    }
}

/// LRCLIB's record (only the fields used).
#[derive(Debug, Deserialize)]
#[serde(rename_all = "camelCase")]
struct Record {
    #[serde(default)]
    instrumental: bool,
    #[serde(default)]
    plain_lyrics: Option<String>,
    #[serde(default)]
    synced_lyrics: Option<String>,
}

fn clean(s: &str, max: usize) -> String {
    s.trim().chars().take(max).collect()
}

/// The cache key: the four values LRCLIB matches on, the length in whole seconds.
fn key_of(title: &str, artist: &str, album: Option<&str>, seconds: u64) -> String {
    let fold = |s: &str| s.trim().to_lowercase();
    let text = format!(
        "{}\u{1f}{}\u{1f}{}\u{1f}{seconds}",
        fold(artist),
        fold(title),
        album.map(fold).unwrap_or_default()
    );
    Sha256::digest(text.as_bytes())
        .iter()
        .map(|b| format!("{b:02x}"))
        .collect()
}

/// Up to 30% more than `s` seconds, from the OS's randomness.
fn with_jitter(s: u64) -> Duration {
    let mut b = [0u8; 2];
    let r = if getrandom::fill(&mut b).is_ok() {
        u16::from_le_bytes(b)
    } else {
        0
    };
    let base = Duration::from_secs(s.max(1));
    base + base.mul_f64(0.3 * f64::from(r) / f64::from(u16::MAX))
}

impl Lyrics {
    /// Ask LRCLIB, one request at a time and paced; never the cache.
    async fn ask(
        &self,
        title: &str,
        artist: &str,
        album: Option<&str>,
        seconds: u64,
    ) -> LookupReply {
        let Some(transport) = &self.transport else {
            return LookupReply::of("later");
        };
        let mut pace = self.turn.lock().await;
        let now = Instant::now();
        if let Some(until) = pace.blocked_until
            && until > now
        {
            let mut r = LookupReply::of("later");
            r.retry_after_s = Some((until - now).as_secs().max(1));
            return r;
        }
        if let Some(last) = pace.last {
            let since = now.duration_since(last);
            if since < GAP {
                tokio::time::sleep(GAP - since).await;
            }
        }
        pace.last = Some(Instant::now());
        let mut url = match self.base.join("/api/get") {
            Ok(u) => u,
            Err(_) => return LookupReply::of("later"),
        };
        {
            let mut q = url.query_pairs_mut();
            q.append_pair("track_name", title);
            q.append_pair("artist_name", artist);
            if let Some(a) = album.filter(|a| !a.is_empty()) {
                q.append_pair("album_name", a);
            }
            // LRCLIB takes 1 to 3600 s and matches within 2 s of it.
            if (1..=3600).contains(&seconds) {
                q.append_pair("duration", &seconds.to_string());
            }
        }
        let resp = transport
            .send(Request {
                method: Method::Get,
                url,
                headers: vec![
                    ("User-Agent".into(), user_agent()),
                    ("Accept".into(), "application/json".into()),
                ],
                body: None,
                timeout: TIMEOUT,
            })
            .await;
        match resp {
            Ok(r) if r.status == 200 => match serde_json::from_slice::<Record>(&r.body) {
                Ok(rec) => {
                    let nonempty = |s: Option<String>| s.filter(|t| !t.trim().is_empty());
                    let synced = nonempty(rec.synced_lyrics);
                    let plain = nonempty(rec.plain_lyrics);
                    if rec.instrumental || synced.is_some() || plain.is_some() {
                        LookupReply {
                            status: "found".into(),
                            provider: PROVIDER.into(),
                            synced,
                            plain,
                            instrumental: rec.instrumental,
                            retry_after_s: None,
                        }
                    } else {
                        LookupReply::of("none")
                    }
                }
                Err(_) => LookupReply::of("later"),
            },
            Ok(r) if r.status == 404 => LookupReply::of("none"),
            Ok(r) if r.status == 429 || r.status == 503 => {
                let wait = with_jitter(r.retry_after_s.unwrap_or(60));
                pace.blocked_until = Some(Instant::now() + wait);
                let mut reply = LookupReply::of("later");
                reply.retry_after_s = Some(wait.as_secs().max(1));
                reply
            }
            _ => LookupReply::of("later"),
        }
    }
}

/// `POST /lyrics/lookup`: a song's lyrics from LRCLIB, through this server's cache.
pub(crate) async fn lookup(
    State(state): State<Arc<AppState>>,
    Device(d): Device,
    Json(body): Json<LookupBody>,
) -> Result<Json<LookupReply>, ApiError> {
    if !state.config.online_lyrics {
        return Err(ApiError::Forbidden(
            "Online lyrics are turned off on this companion server.".into(),
        ));
    }
    let title = clean(&body.title, 300);
    let artist = clean(&body.artist, 300);
    let album = body
        .album
        .as_deref()
        .map(|a| clean(a, 300))
        .filter(|a| !a.is_empty());
    if title.is_empty() || artist.is_empty() {
        return Err(ApiError::BadRequest(
            "A title and an artist are needed".into(),
        ));
    }
    let seconds = (body.duration_ms + 500) / 1000;
    let key = key_of(&title, &artist, album.as_deref(), seconds);
    let now = now_ms();
    if let Some(json) = state.db.cached_lyrics(&key, now)?
        && let Ok(r) = serde_json::from_str::<LookupReply>(&json)
        && !(body.again && r.status == "none")
    {
        return Ok(Json(r));
    }
    // Only a question LRCLIB must answer counts towards the device's share.
    if let Err(retry_after_s) = state
        .lyrics
        .per_device
        .take(device_bucket(&d.device_id), Instant::now())
    {
        let mut r = LookupReply::of("later");
        r.retry_after_s = Some(retry_after_s);
        return Ok(Json(r));
    }
    let reply = state
        .lyrics
        .ask(&title, &artist, album.as_deref(), seconds)
        .await;
    let keep = match reply.status.as_str() {
        "found" => Some(FOUND_KEEP_MS),
        "none" => Some(NONE_KEEP_MS),
        _ => None,
    };
    if let Some(keep) = keep {
        let json = serde_json::to_string(&reply).map_err(|e| ApiError::Internal(e.to_string()))?;
        state.db.put_lyrics(&key, &json, now, now + keep)?;
    }
    Ok(Json(reply))
}

/// The rate limiter is keyed by address; a device gets a stable stand-in address.
fn device_bucket(device_id: &str) -> std::net::IpAddr {
    let d = Sha256::digest(device_id.as_bytes());
    std::net::IpAddr::V4(std::net::Ipv4Addr::new(10, d[0], d[1], d[2]))
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn the_key_ignores_case_and_spaces_and_the_agent_is_generic() {
        assert_eq!(
            key_of(" Slow Tide ", "Ember Cove", Some("Golden"), 201),
            key_of("slow tide", "EMBER COVE", Some(" golden "), 201)
        );
        assert_ne!(
            key_of("Slow Tide", "Ember Cove", None, 201),
            key_of("Slow Tide", "Ember Cove", None, 202)
        );
        let ua = user_agent();
        assert!(ua.starts_with("Encore/"));
        assert!(!ua.contains("http") && !ua.contains('@') && !ua.contains('('));
        let j = with_jitter(10);
        assert!(j >= Duration::from_secs(10) && j <= Duration::from_secs(13));
    }
}
