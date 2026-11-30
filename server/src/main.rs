//! `encore-server`: the companion server.
//!
//! - `encore-server` serves. Settings come from the environment:
//!   `ENCORE_MEDIA_URLS` (required; the old `ENCORE_JELLYFIN_URLS` still works), `ENCORE_SERVER_BIND` (127.0.0.1:8097),
//!   `ENCORE_DATA_DIR` (/data). For the web player, both off unless set: `ENCORE_WEB_DIR`
//!   (serve it at /web/) and `ENCORE_PLAYER_ORIGINS` (players hosted elsewhere).
//! - `encore-server backup <file>` writes a consistent copy of the database, even
//!   while the server runs.
//! - `encore-server health` asks the running server's `/health` (the container's
//!   health check; the image has no curl).
//! - `encore-server admin-key` shows the key for the status page (`/admin`).
//! - `encore-server devices` lists every profile's devices; `revoke-device <id>` signs
//!   one out (a lost phone) and `forget-device <id>` lets a signed-out one sign in again.
//!   On the server's own machine only: they read the data folder, with no sign-in.

use std::io::{Read, Write};
use std::net::{SocketAddr, TcpStream};
use std::process::ExitCode;
use std::sync::Arc;
use std::time::Duration;

use encore_server::{AppState, Config, JellyfinCheck};

fn config() -> Result<Config, String> {
    Config::from_env(|k| std::env::var(k).ok())
}

fn health(bind: SocketAddr) -> ExitCode {
    // Ask over loopback when the server listens on every address.
    let addr = if bind.ip().is_unspecified() {
        SocketAddr::from(([127, 0, 0, 1], bind.port()))
    } else {
        bind
    };
    let reply = (|| -> std::io::Result<String> {
        let mut s = TcpStream::connect_timeout(&addr, Duration::from_secs(3))?;
        s.set_read_timeout(Some(Duration::from_secs(3)))?;
        write!(
            s,
            "GET /health HTTP/1.1\r\nHost: {addr}\r\nConnection: close\r\n\r\n"
        )?;
        let mut out = String::new();
        s.read_to_string(&mut out)?;
        Ok(out)
    })();
    match reply {
        Ok(r) if r.starts_with("HTTP/1.1 200") => ExitCode::SUCCESS,
        Ok(r) => {
            eprintln!(
                "encore-server: unhealthy: {}",
                r.lines().next().unwrap_or("")
            );
            ExitCode::FAILURE
        }
        Err(e) => {
            eprintln!("encore-server: no answer on {addr}: {e}");
            ExitCode::FAILURE
        }
    }
}

#[tokio::main]
async fn main() -> ExitCode {
    let args: Vec<String> = std::env::args().skip(1).collect();
    // The health check needs only the address, not the rest of the settings.
    if args.first().map(String::as_str) == Some("health") {
        return match encore_server::bind_address(
            std::env::var(encore_server::BIND_ENV).ok().as_deref(),
        ) {
            Ok(bind) => health(bind),
            Err(e) => {
                eprintln!("encore-server: {e}");
                ExitCode::from(2)
            }
        };
    }
    let config = match config() {
        Ok(c) => c,
        Err(e) => {
            eprintln!("encore-server: {e}");
            return ExitCode::from(2);
        }
    };
    match args.first().map(String::as_str) {
        None | Some("serve") => {}
        Some("backup") => {
            let Some(dest) = args.get(1) else {
                eprintln!("encore-server: usage: encore-server backup <file>");
                return ExitCode::from(2);
            };
            return match encore_server::backup_database(&config.data_dir, dest.as_ref()) {
                Ok(()) => {
                    eprintln!("encore-server: backed up to {dest}");
                    ExitCode::SUCCESS
                }
                Err(e) => {
                    eprintln!("encore-server: {e}");
                    ExitCode::FAILURE
                }
            };
        }
        Some("admin-key") => {
            return match encore_server::admin_key(&config.data_dir) {
                Ok(key) => {
                    println!("{key}");
                    ExitCode::SUCCESS
                }
                Err(e) => {
                    eprintln!("encore-server: {e}");
                    ExitCode::FAILURE
                }
            };
        }
        Some("devices" | "revoke-device" | "forget-device") => {
            return match encore_server::devices_command(&config.data_dir, &args) {
                Ok(lines) => {
                    for l in lines {
                        println!("{l}");
                    }
                    ExitCode::SUCCESS
                }
                Err(e) => {
                    eprintln!("encore-server: {e}");
                    ExitCode::FAILURE
                }
            };
        }
        Some(other) => {
            eprintln!(
                "encore-server: unknown command {other:?} (serve, health, backup, admin-key, \
                 devices, revoke-device or forget-device)"
            );
            return ExitCode::from(2);
        }
    }

    let transport = match encore_sources::http::HttpTransport::new(None, Duration::from_secs(10)) {
        Ok(t) => Arc::new(t),
        Err(e) => {
            eprintln!("encore-server: {e}");
            return ExitCode::FAILURE;
        }
    };
    let check = Arc::new(JellyfinCheck::new(
        config.jellyfin_urls.clone(),
        transport.clone(),
    ));
    let bind = config.bind;
    // Apps on the home network find a server that listens there (ADR core-0032).
    let announce = config.clone();
    let state = match AppState::open(config, check) {
        Ok(s) => Arc::new(s.with_lyrics(transport, encore_server::LRCLIB_URL)),
        Err(e) => {
            eprintln!("encore-server: {e}");
            return ExitCode::FAILURE;
        }
    };
    // The web player (web.rs): off unless asked for.
    let web_dir = std::env::var_os(encore_server::WEB_DIR_ENV)
        .filter(|d| !d.is_empty())
        .map(std::path::PathBuf::from);
    let origins = std::env::var(encore_server::PLAYER_ORIGINS_ENV).unwrap_or_default();
    let origins = match encore_server::player_origins(&origins) {
        Ok(o) => o,
        Err(e) => {
            eprintln!("encore-server: {e}");
            return ExitCode::from(2);
        }
    };
    // The year recap's builds (1 December, 1 January, late plays until 8 January).
    encore_server::start_recap_jobs(state.clone());
    let listener = match tokio::net::TcpListener::bind(bind).await {
        Ok(l) => l,
        Err(e) => {
            eprintln!("encore-server: cannot listen on {bind}: {e}");
            return ExitCode::FAILURE;
        }
    };
    eprintln!(
        "encore-server {} listening on http://{bind}",
        env!("CARGO_PKG_VERSION")
    );
    encore_server::start_discovery(&announce);
    let shutdown = async {
        #[cfg(unix)]
        {
            use tokio::signal::unix::{SignalKind, signal};
            match signal(SignalKind::terminate()) {
                Ok(mut term) => {
                    tokio::select! {
                        _ = tokio::signal::ctrl_c() => {},
                        _ = term.recv() => {},
                    }
                }
                Err(_) => {
                    let _ = tokio::signal::ctrl_c().await;
                }
            }
        }
        #[cfg(not(unix))]
        let _ = tokio::signal::ctrl_c().await;
    };
    match axum::serve(
        listener,
        encore_server::with_web_player(encore_server::app(state), web_dir, origins)
            .into_make_service_with_connect_info::<SocketAddr>(),
    )
    .with_graceful_shutdown(shutdown)
    .await
    {
        Ok(()) => ExitCode::SUCCESS,
        Err(e) => {
            eprintln!("encore-server: {e}");
            ExitCode::FAILURE
        }
    }
}
