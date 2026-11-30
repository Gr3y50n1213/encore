//! Settings, from the environment (one container, no config file).

use std::net::SocketAddr;
use std::path::PathBuf;
use std::time::Duration;

use url::Url;

/// Where the server listens unless `ENCORE_SERVER_BIND` says otherwise.
/// Loopback only by default: nothing is reachable from the network until the
/// owner chooses an address.
pub const DEFAULT_BIND: &str = "127.0.0.1:8097";

/// The environment variable that sets the listen address, e.g. `0.0.0.0:8097`.
pub const BIND_ENV: &str = "ENCORE_SERVER_BIND";
/// The folder for the database (one volume; backups are a copy of it).
pub const DATA_DIR_ENV: &str = "ENCORE_DATA_DIR";
/// The media servers this server trusts, comma-separated. A device can only sign
/// in with an account on one of these: the server never takes a Jellyfin address
/// from a device, or a fake Jellyfin could claim to be anyone.
pub const JELLYFIN_URLS_ENV: &str = "ENCORE_JELLYFIN_URLS";
/// `off` turns online lyrics lookups (LRCLIB, ADR core-0027) off on this server. On
/// otherwise: each profile still chooses on its devices, and it is off there by default.
pub const ONLINE_LYRICS_ENV: &str = "ENCORE_ONLINE_LYRICS";
/// `off` stops the server answering apps that search the home network for it (ADR
/// core-0032). On otherwise, for a server that listens beyond its own machine.
pub const DISCOVERY_ENV: &str = "ENCORE_DISCOVERY";
/// An https address to announce to those searches, instead of the plain one.
pub const ANNOUNCE_URL_ENV: &str = "ENCORE_ANNOUNCE_URL";
/// The name those searches show.
pub const SERVER_NAME_ENV: &str = "ENCORE_SERVER_NAME";
/// The media servers this server trusts, Jellyfin or OpenSubsonic (Navidrome and others):
/// the new name for `ENCORE_JELLYFIN_URLS`, which is still read when this isn't set.
pub const MEDIA_URLS_ENV: &str = "ENCORE_MEDIA_URLS";

#[derive(Debug, Clone)]
pub struct Config {
    pub bind: SocketAddr,
    pub data_dir: PathBuf,
    pub jellyfin_urls: Vec<Url>,
    /// How long an access token works before the device refreshes it.
    pub access_ttl: Duration,
    /// How long an unused refresh token stays valid.
    pub refresh_ttl: Duration,
    /// The longest a pull may wait for something new.
    pub max_wait: Duration,
    /// Devices may ask this server for lyrics from LRCLIB (`ENCORE_ONLINE_LYRICS`).
    pub online_lyrics: bool,
    /// Answer searches of the home network (`ENCORE_DISCOVERY`).
    pub discovery: bool,
    /// The https address announced to them (`ENCORE_ANNOUNCE_URL`).
    pub announce_url: Option<String>,
    /// The name they show (`ENCORE_SERVER_NAME`).
    pub server_name: String,
}

impl Config {
    /// Read the settings; `get` is the environment (a closure, so tests needn't
    /// touch the process's).
    pub fn from_env(get: impl Fn(&str) -> Option<String>) -> Result<Config, String> {
        let bind = bind_address(get(BIND_ENV).as_deref())?;
        let data_dir = get(DATA_DIR_ENV)
            .map(|d| d.trim().to_owned())
            .filter(|d| !d.is_empty())
            .unwrap_or_else(|| default_data_dir(&get));
        let urls = get(MEDIA_URLS_ENV)
            .filter(|v| !v.trim().is_empty())
            .or_else(|| get(JELLYFIN_URLS_ENV))
            .unwrap_or_default();
        let jellyfin_urls = jellyfin_urls(&urls)?;
        let set = |k: &str| {
            get(k)
                .map(|v| v.trim().to_owned())
                .filter(|v| !v.is_empty())
        };
        let announce_url = set(ANNOUNCE_URL_ENV);
        if announce_url
            .as_deref()
            .is_some_and(|u| !u.starts_with("https://"))
        {
            return Err(format!(
                "{ANNOUNCE_URL_ENV} must be an https address like https://music.example:8443"
            ));
        }
        Ok(Config {
            discovery: !set(DISCOVERY_ENV).is_some_and(|v| v.eq_ignore_ascii_case("off")),
            announce_url,
            server_name: set(SERVER_NAME_ENV).unwrap_or_else(|| "Encore server".to_owned()),
            bind,
            data_dir: PathBuf::from(data_dir),
            jellyfin_urls,
            access_ttl: Duration::from_secs(60 * 60),
            refresh_ttl: Duration::from_secs(180 * 24 * 60 * 60),
            max_wait: Duration::from_secs(25),
            online_lyrics: !get(ONLINE_LYRICS_ENV)
                .is_some_and(|v| v.trim().eq_ignore_ascii_case("off")),
        })
    }
}

/// Where the database lives when `ENCORE_DATA_DIR` isn't set: the usual place for a
/// service's data on each system (the owner, 24 November 2026: the server must run on any
/// system Jellyfin runs on). The container image sets `/data` itself.
pub(crate) fn default_data_dir(get: &impl Fn(&str) -> Option<String>) -> String {
    if cfg!(windows) {
        let base = get("ProgramData").unwrap_or_else(|| r"C:\ProgramData".to_owned());
        format!(r"{base}\Encore Server")
    } else if cfg!(target_os = "macos") {
        match get("HOME") {
            Some(home) => format!("{home}/Library/Application Support/Encore Server"),
            None => "/usr/local/var/encore-server".to_owned(),
        }
    } else {
        "/var/lib/encore-server".to_owned()
    }
}

/// Reads the listen address from `value` (the environment variable), or the default.
pub fn bind_address(value: Option<&str>) -> Result<SocketAddr, String> {
    let text = value
        .map(str::trim)
        .filter(|v| !v.is_empty())
        .unwrap_or(DEFAULT_BIND);
    text.parse()
        .map_err(|_| format!("{BIND_ENV}={text:?} is not an address like 127.0.0.1:8097"))
}

/// The trusted media servers: at least one, each an http or https address.
pub fn jellyfin_urls(value: &str) -> Result<Vec<Url>, String> {
    let urls: Vec<Url> = value
        .split(',')
        .map(str::trim)
        .filter(|u| !u.is_empty())
        .map(|u| {
            Url::parse(u)
                .ok()
                .filter(|p| matches!(p.scheme(), "http" | "https") && p.host().is_some())
                .ok_or_else(|| {
                    format!("{MEDIA_URLS_ENV}: {u:?} is not an address like http://jellyfin:8096")
                })
        })
        .collect::<Result<_, _>>()?;
    if urls.is_empty() {
        return Err(format!(
            "{MEDIA_URLS_ENV} is not set: name your Jellyfin or Navidrome, for example http://jellyfin:8096"
        ));
    }
    Ok(urls)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn binds_to_loopback_by_default() {
        let addr = bind_address(None).unwrap();
        assert!(addr.ip().is_loopback());
        assert_eq!(bind_address(Some("  ")).unwrap(), addr);
        assert_eq!(bind_address(Some("0.0.0.0:9000")).unwrap().port(), 9000);
        assert!(
            bind_address(Some("not-an-address"))
                .unwrap_err()
                .contains(BIND_ENV)
        );
    }

    #[test]
    fn the_trusted_media_servers_must_be_named() {
        assert!(jellyfin_urls("").unwrap_err().contains("not set"));
        assert!(jellyfin_urls("ftp://x").is_err());
        let u = jellyfin_urls(" http://jellyfin:8096 , https://music.example ").unwrap();
        assert_eq!(u.len(), 2);
        let env = |k: &str| match k {
            JELLYFIN_URLS_ENV => Some("http://jellyfin:8096".to_owned()),
            _ => None,
        };
        let c = Config::from_env(env).unwrap();
        assert_eq!(c.data_dir, PathBuf::from(default_data_dir(&env)));
        if cfg!(target_os = "linux") {
            assert_eq!(c.data_dir, PathBuf::from("/var/lib/encore-server"));
        }
        assert!(c.bind.ip().is_loopback());
    }
}
