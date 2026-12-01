//! The web player (web/, ADR web-0001). Two settings, both off unless set:
//!
//! - `ENCORE_WEB_DIR`: a folder holding the built web player, served at `/web/`.
//! - `ENCORE_PLAYER_ORIGINS`: web pages elsewhere that may call the player's routes (CORS):
//!   a player hosted apart from this server, or a TV app. A comma-separated list of
//!   origins such as `https://player.example`, or `*` for any. The player signs in with
//!   its own key in a header, never a cookie, so another page gains nothing from a
//!   visitor's browser. The status page and a phone's routes are never opened.

use std::path::{Path, PathBuf};
use std::sync::Arc;

use axum::Router;
use axum::extract::{Path as UrlPath, Request, State};
use axum::http::{HeaderMap, HeaderValue, Method, StatusCode, header};
use axum::middleware::Next;
use axum::response::{IntoResponse, Redirect, Response};
use axum::routing::get;

/// The folder of the built web player.
pub const WEB_DIR_ENV: &str = "ENCORE_WEB_DIR";
/// The other web origins that may call the player's routes.
pub const PLAYER_ORIGINS_ENV: &str = "ENCORE_PLAYER_ORIGINS";

/// The largest file served.
const LARGEST: u64 = 8 * 1024 * 1024;

/// The origins in the setting: `*`, or http and https origins (and `null`, which a page
/// loaded from a file sends).
pub fn player_origins(value: &str) -> Result<Vec<String>, String> {
    value
        .split(',')
        .map(|o| o.trim().trim_end_matches('/'))
        .filter(|o| !o.is_empty())
        .map(|o| {
            let origin = url::Url::parse(o).ok().is_some_and(|u| {
                matches!(u.scheme(), "http" | "https") && u.origin().ascii_serialization() == o
            });
            if origin || o == "*" || o == "null" {
                Ok(o.to_owned())
            } else {
                Err(format!(
                    "{PLAYER_ORIGINS_ENV}: {o:?} is not an origin like https://player.example"
                ))
            }
        })
        .collect()
}

/// `app` with the web player served from `dir` and its routes open to `origins`; either
/// may be absent.
pub fn with_web_player(app: Router, dir: Option<PathBuf>, origins: Vec<String>) -> Router {
    let app = match dir {
        Some(dir) => app.merge(
            Router::new()
                .route("/web", get(|| async { Redirect::permanent("/web/") }))
                .route("/web/", get(index))
                .route("/web/{*file}", get(file))
                .with_state(Arc::new(dir)),
        ),
        None => app,
    };
    if origins.is_empty() {
        return app;
    }
    app.layer(axum::middleware::from_fn_with_state(
        Arc::new(origins),
        cross_origin,
    ))
}

/// The routes a player on its own calls.
fn players_route(path: &str) -> bool {
    // A route with one part of its own after it: a device, or a recap's year.
    let one_more = |prefix: &str| {
        path.strip_prefix(prefix)
            .is_some_and(|last| !last.is_empty() && !last.contains('/'))
    };
    matches!(
        path,
        "/health" | "/auth/exchange" | "/auth/refresh" | "/tv/plays" | "/tv/mixes" | "/tv/recap"
    ) || one_more("/devices/")
        || one_more("/tv/recap/")
}

async fn cross_origin(
    State(origins): State<Arc<Vec<String>>>,
    req: Request,
    next: Next,
) -> Response {
    let allowed = req
        .headers()
        .get(header::ORIGIN)
        .filter(|_| players_route(req.uri().path()))
        .and_then(|o| o.to_str().ok())
        .and_then(|o| {
            if origins.iter().any(|a| a == "*") {
                Some(HeaderValue::from_static("*"))
            } else if origins.iter().any(|a| a == o) {
                HeaderValue::from_str(o).ok()
            } else {
                None
            }
        });
    let Some(allowed) = allowed else {
        return next.run(req).await;
    };
    let mut response = if req.method() == Method::OPTIONS {
        // The browser asking first.
        let mut headers = HeaderMap::new();
        headers.insert(
            header::ACCESS_CONTROL_ALLOW_METHODS,
            HeaderValue::from_static("GET, POST, DELETE"),
        );
        headers.insert(
            header::ACCESS_CONTROL_ALLOW_HEADERS,
            HeaderValue::from_static("authorization, content-type"),
        );
        headers.insert(
            header::ACCESS_CONTROL_MAX_AGE,
            HeaderValue::from_static("600"),
        );
        (StatusCode::NO_CONTENT, headers).into_response()
    } else {
        next.run(req).await
    };
    let headers = response.headers_mut();
    headers.insert(header::ACCESS_CONTROL_ALLOW_ORIGIN, allowed);
    headers.insert(header::VARY, HeaderValue::from_static("origin"));
    response
}

async fn index(State(dir): State<Arc<PathBuf>>) -> Response {
    serve(&dir, "index.html")
}

async fn file(State(dir): State<Arc<PathBuf>>, UrlPath(file): UrlPath<String>) -> Response {
    serve(&dir, &file)
}

/// The type of a file the player is made of; nothing else is served.
fn kind(name: &str) -> Option<&'static str> {
    Some(match name.rsplit_once('.')?.1 {
        "html" => "text/html; charset=utf-8",
        "js" => "text/javascript; charset=utf-8",
        "css" => "text/css; charset=utf-8",
        "webmanifest" => "application/manifest+json",
        "png" => "image/png",
        "ttf" => "font/ttf",
        "txt" => "text/plain; charset=utf-8",
        _ => return None,
    })
}

/// A plain name, or names in folders: no `..`, nothing hidden, no other separators.
fn plain(path: &str) -> bool {
    path.split('/').count() <= 3
        && path.split('/').all(|part| {
            !part.is_empty()
                && !part.starts_with('.')
                && part
                    .chars()
                    .all(|c| c.is_ascii_alphanumeric() || matches!(c, '.' | '_' | '-'))
        })
}

fn serve(dir: &Path, name: &str) -> Response {
    let found = kind(name).filter(|_| plain(name)).and_then(|kind| {
        let path = dir.join(name);
        let size = std::fs::metadata(&path).ok().filter(|m| m.is_file())?.len();
        (size <= LARGEST)
            .then(|| std::fs::read(&path).ok())
            .flatten()
            .map(|bytes| (kind, bytes))
    });
    let Some((kind, bytes)) = found else {
        return StatusCode::NOT_FOUND.into_response();
    };
    (
        [
            (header::CONTENT_TYPE, kind),
            (header::CACHE_CONTROL, "no-cache"),
            (header::X_CONTENT_TYPE_OPTIONS, "nosniff"),
            (header::REFERRER_POLICY, "no-referrer"),
            // The page's own policy says the rest; this one only a header can.
            (header::CONTENT_SECURITY_POLICY, "frame-ancestors 'none'"),
        ],
        bytes,
    )
        .into_response()
}

#[cfg(test)]
mod tests {
    use axum::body::Body;
    use axum::routing::post;
    use http_body_util::BodyExt;
    use tower::ServiceExt;

    use super::*;

    async fn ask(app: &Router, method: &str, path: &str, origin: Option<&str>) -> Response {
        let mut req = axum::http::Request::builder().method(method).uri(path);
        if let Some(o) = origin {
            req = req.header(header::ORIGIN, o);
        }
        app.clone()
            .oneshot(req.body(Body::empty()).unwrap())
            .await
            .unwrap()
    }

    fn base() -> Router {
        Router::new()
            .route("/tv/plays", post(|| async { "ok" }))
            .route("/sync/push", post(|| async { "ok" }))
    }

    #[tokio::test]
    async fn the_player_is_served_from_its_folder_and_nothing_outside_it() {
        let root = std::env::temp_dir().join(format!("encore-web-test-{}", std::process::id()));
        let dir = root.join("web");
        std::fs::create_dir_all(dir.join("fonts")).unwrap();
        std::fs::write(dir.join("index.html"), "<p>player</p>").unwrap();
        std::fs::write(dir.join("fonts/a.ttf"), "font").unwrap();
        std::fs::write(dir.join(".secret.txt"), "no").unwrap();
        std::fs::write(root.join("outside.txt"), "no").unwrap();
        let app = with_web_player(base(), Some(dir), Vec::new());

        let page = ask(&app, "GET", "/web/", None).await;
        assert_eq!(page.status(), StatusCode::OK);
        assert_eq!(page.headers()["content-type"], "text/html; charset=utf-8");
        assert_eq!(page.headers()["x-content-type-options"], "nosniff");
        let body = page.into_body().collect().await.unwrap().to_bytes();
        assert_eq!(&body[..], b"<p>player</p>");
        let font = ask(&app, "GET", "/web/fonts/a.ttf", None).await;
        assert_eq!(font.status(), StatusCode::OK);
        let moved = ask(&app, "GET", "/web", None).await;
        assert_eq!(moved.headers()["location"], "/web/");
        for path in [
            "/web/../outside.txt",
            "/web/%2e%2e/outside.txt",
            "/web/..%2foutside.txt",
            "/web/..%5coutside.txt",
            "/web/.secret.txt",
            "/web/fonts",
            "/web/missing.js",
        ] {
            let r = ask(&app, "GET", path, None).await;
            assert_eq!(r.status(), StatusCode::NOT_FOUND, "{path}");
        }
        std::fs::remove_dir_all(root).unwrap();
    }

    #[tokio::test]
    async fn only_the_listed_origins_reach_only_the_players_routes() {
        let origins = player_origins("https://player.example/, null").unwrap();
        let app = with_web_player(base(), None, origins);
        let from = Some("https://player.example");
        let first = ask(&app, "OPTIONS", "/tv/plays", from).await;
        assert_eq!(first.status(), StatusCode::NO_CONTENT);
        let headers = first.headers();
        assert_eq!(
            headers["access-control-allow-origin"],
            "https://player.example"
        );
        assert_eq!(
            headers["access-control-allow-headers"],
            "authorization, content-type"
        );
        let sent = ask(&app, "POST", "/tv/plays", Some("null")).await;
        assert_eq!(sent.headers()["access-control-allow-origin"], "null");
        for (path, origin) in [
            ("/tv/plays", "https://other.example"),
            ("/sync/push", "https://player.example"),
        ] {
            let r = ask(&app, "POST", path, Some(origin)).await;
            assert!(
                !r.headers().contains_key("access-control-allow-origin"),
                "{path}"
            );
        }
        // Off by default.
        let closed = with_web_player(base(), None, Vec::new());
        let r = ask(&closed, "OPTIONS", "/tv/plays", from).await;
        assert!(!r.headers().contains_key("access-control-allow-origin"));
        assert_eq!(
            ask(&closed, "GET", "/web/", None).await.status(),
            StatusCode::NOT_FOUND
        );
    }

    #[test]
    fn origins_are_checked() {
        assert_eq!(player_origins("").unwrap(), Vec::<String>::new());
        assert_eq!(player_origins("*").unwrap(), vec!["*"]);
        for bad in ["player.example", "https://player.example/path", "file:///x"] {
            assert!(player_origins(bad).is_err(), "{bad}");
        }
    }
}
