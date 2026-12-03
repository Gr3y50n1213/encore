//! The routes end to end, in process: sign-in, refresh, devices, push, pull (with
//! the long-poll timed), delete, the status page and the rate limit.

use std::net::SocketAddr;
use std::path::PathBuf;
use std::sync::Arc;
use std::time::{Duration, Instant};

use axum::Router;
use axum::body::Body;
use axum::extract::connect_info::MockConnectInfo;
use axum::http::{Request, StatusCode};
use http_body_util::BodyExt;
use serde_json::{Value, json};
use tower::ServiceExt;

use super::*;

/// Stand-in media server: tokens "good-sam" and "good-alex" belong to two users of
/// server "srv"; "down" can't be reached; anything else is refused.
#[derive(Debug)]
struct StubCheck;

impl MediaCheck for StubCheck {
    fn check<'a>(&'a self, server_id: &'a str, token: &'a str) -> CheckFuture<'a> {
        Box::pin(async move {
            if server_id != "srv" {
                return Err(CheckError::UnknownServer);
            }
            match token {
                "good-sam" => Ok(CheckedUser {
                    user_id: "u-sam".into(),
                    user_name: "Sam".into(),
                }),
                "good-alex" => Ok(CheckedUser {
                    user_id: "u-alex".into(),
                    user_name: "Alex".into(),
                }),
                "down" => Err(CheckError::Unreachable("timed out".into())),
                _ => Err(CheckError::Rejected),
            }
        })
    }
}

fn config() -> Config {
    Config {
        bind: bind_address(None).unwrap(),
        data_dir: PathBuf::from("unused"),
        jellyfin_urls: jellyfin_urls("http://jellyfin:8096").unwrap(),
        access_ttl: Duration::from_secs(3600),
        refresh_ttl: Duration::from_secs(86_400),
        max_wait: Duration::from_secs(5),
        online_lyrics: true,
        discovery: true,
        announce_url: None,
        server_name: "Encore server".into(),
    }
}

fn server() -> (Router, Arc<AppState>) {
    let state = Arc::new(AppState::with_db(
        db::Db::open_in_memory(),
        config(),
        Arc::new(StubCheck),
    ));
    (router_from(&state, "192.168.1.20:5000"), state)
}

fn router_from(state: &Arc<AppState>, client: &str) -> Router {
    let addr: SocketAddr = client.parse().unwrap();
    app(state.clone()).layer(MockConnectInfo(addr))
}

async fn call(
    app: &Router,
    method: &str,
    path: &str,
    token: Option<&str>,
    body: Option<Value>,
) -> (StatusCode, Value) {
    let mut req = Request::builder().method(method).uri(path);
    if let Some(t) = token {
        req = req.header("Authorization", format!("Bearer {t}"));
    }
    let req = match body {
        Some(b) => req
            .header("Content-Type", "application/json")
            .body(Body::from(b.to_string()))
            .unwrap(),
        None => req.body(Body::empty()).unwrap(),
    };
    let resp = app.clone().oneshot(req).await.unwrap();
    let status = resp.status();
    let bytes = resp.into_body().collect().await.unwrap().to_bytes();
    let v = if bytes.is_empty() {
        Value::Null
    } else {
        serde_json::from_slice(&bytes).unwrap_or(Value::Null)
    };
    (status, v)
}

async fn sign_in(app: &Router, token: &str, device: &str) -> Value {
    let (s, v) = call(
        app,
        "POST",
        "/auth/exchange",
        None,
        Some(json!({
            "server_id": "srv", "media_token": token, "device_id": device,
            "device_name": device, "platform": "ios"
        })),
    )
    .await;
    assert_eq!(s, StatusCode::OK, "{v}");
    v
}

fn like(id: &str, song: &str) -> Value {
    json!({ "id": id, "kind": "like", "hlc": "0000000000001-0000", "version": 0,
            "payload": { "songKey": song }, "created_utc_ms": 1 })
}

#[tokio::test]
async fn health_reports_both_versions() {
    let (app, _) = server();
    let (status, json) = call(&app, "GET", "/health", None, None).await;
    assert_eq!(status, StatusCode::OK);
    assert_eq!(json["status"], "ok");
    assert_eq!(json["server_version"], env!("CARGO_PKG_VERSION"));
    assert_eq!(json["core_version"], encore_core::core_version());
    assert_eq!(
        call(&app, "GET", "/nope", None, None).await.0,
        StatusCode::NOT_FOUND
    );
}

#[tokio::test]
async fn a_media_server_token_is_exchanged_for_the_servers_own() {
    let (app, _) = server();
    let v = sign_in(&app, "good-sam", "phone").await;
    let access = v["access_token"].as_str().unwrap();
    assert!(access.starts_with("eat_"));
    assert!(v["refresh_token"].as_str().unwrap().starts_with("ert_"));
    assert_eq!(v["user_name"], "Sam");
    // The Jellyfin token is never handed back or kept.
    assert!(!v.to_string().contains("good-sam"));

    let body = |token: &str, server: &str| {
        Some(
            json!({ "server_id": server, "media_token": token, "device_id": "d",
                     "device_name": "d", "platform": "ios" }),
        )
    };
    let (s, e) = call(&app, "POST", "/auth/exchange", None, body("stolen", "srv")).await;
    assert_eq!(
        (s, e["error"].as_str()),
        (StatusCode::UNAUTHORIZED, Some("unauthorized"))
    );
    let (s, _) = call(
        &app,
        "POST",
        "/auth/exchange",
        None,
        body("good-sam", "other"),
    )
    .await;
    assert_eq!(s, StatusCode::FORBIDDEN, "an untrusted media server");
    let (s, _) = call(&app, "POST", "/auth/exchange", None, body("down", "srv")).await;
    assert_eq!(s, StatusCode::SERVICE_UNAVAILABLE);
    let (s, _) = call(&app, "POST", "/auth/exchange", None, body("", "srv")).await;
    assert_eq!(s, StatusCode::BAD_REQUEST);

    // Without a token, or with a made-up one, nothing answers.
    assert_eq!(
        call(&app, "GET", "/devices", None, None).await.0,
        StatusCode::UNAUTHORIZED
    );
    assert_eq!(
        call(&app, "GET", "/devices", Some("eat_made_up"), None)
            .await
            .0,
        StatusCode::UNAUTHORIZED
    );
}

#[tokio::test]
async fn refresh_rotates_and_a_reused_refresh_token_signs_the_device_out() {
    let (app, _) = server();
    let v = sign_in(&app, "good-sam", "phone").await;
    let first = v["refresh_token"].as_str().unwrap().to_owned();
    let refresh = |t: &str| Some(json!({ "refresh_token": t }));
    let (s, r) = call(&app, "POST", "/auth/refresh", None, refresh(&first)).await;
    assert_eq!(s, StatusCode::OK);
    let new_access = r["access_token"].as_str().unwrap().to_owned();
    assert_eq!(
        call(&app, "GET", "/devices", Some(&new_access), None)
            .await
            .0,
        StatusCode::OK
    );
    assert_eq!(
        call(&app, "GET", "/devices", v["access_token"].as_str(), None)
            .await
            .0,
        StatusCode::UNAUTHORIZED,
        "the old access token stops"
    );
    // The new refresh token is used, so the first one coming back was copied.
    let (s, r2) = call(
        &app,
        "POST",
        "/auth/refresh",
        None,
        refresh(r["refresh_token"].as_str().unwrap()),
    )
    .await;
    assert_eq!(s, StatusCode::OK);
    let (s, e) = call(&app, "POST", "/auth/refresh", None, refresh(&first)).await;
    assert_eq!(s, StatusCode::UNAUTHORIZED);
    assert!(e["reason"].as_str().unwrap().contains("somewhere else"));
    assert_eq!(
        call(&app, "GET", "/devices", r2["access_token"].as_str(), None)
            .await
            .0,
        StatusCode::UNAUTHORIZED,
        "reuse signs the device out"
    );
}

#[tokio::test]
async fn a_like_on_the_phone_reaches_the_waiting_mac_within_a_second() {
    let (app, _) = server();
    let phone = sign_in(&app, "good-sam", "phone").await;
    let mac = sign_in(&app, "good-sam", "mac").await;
    let phone_t = phone["access_token"].as_str().unwrap().to_owned();
    let mac_t = mac["access_token"].as_str().unwrap().to_owned();

    // The Mac is waiting (long-poll) before the phone likes anything.
    let waiting = {
        let app = app.clone();
        let mac_t = mac_t.clone();
        tokio::spawn(async move {
            let t = Instant::now();
            let r = call(
                &app,
                "GET",
                "/sync/pull?cursor=0&wait=5",
                Some(&mac_t),
                None,
            )
            .await;
            (r, t.elapsed())
        })
    };
    tokio::time::sleep(Duration::from_millis(200)).await;
    let pushed_at = Instant::now();
    let (s, r) = call(
        &app,
        "POST",
        "/sync/push",
        Some(&phone_t),
        Some(json!({ "events": [like("e1", "k1")] })),
    )
    .await;
    assert_eq!((s, r["accepted"][0].as_str()), (StatusCode::OK, Some("e1")));
    let ((s, got), _) = waiting.await.unwrap();
    let latency = pushed_at.elapsed();
    assert_eq!(s, StatusCode::OK);
    assert_eq!(got["events"][0]["id"], "e1");
    assert_eq!(got["events"][0]["device_id"], "phone");
    assert_eq!(got["events"][0]["payload"]["songKey"], "k1");
    assert!(latency < Duration::from_secs(1), "{latency:?}");
    println!(
        "like reached the waiting device in {:.1} ms",
        latency.as_secs_f64() * 1e3
    );

    // Nothing new: a short wait ends empty with the same cursor.
    let cursor = got["cursor"].as_i64().unwrap();
    let (_, empty) = call(
        &app,
        "GET",
        &format!("/sync/pull?cursor={cursor}&wait=1"),
        Some(&mac_t),
        None,
    )
    .await;
    assert_eq!(empty["events"], json!([]));
    assert_eq!(empty["cursor"].as_i64(), Some(cursor));
    // The phone doesn't get its own like back.
    let (_, own) = call(&app, "GET", "/sync/pull?cursor=0", Some(&phone_t), None).await;
    assert_eq!(own["events"], json!([]));
}

#[tokio::test]
async fn a_device_ahead_of_the_log_is_told_at_once_to_send_again() {
    let (app, state) = server();
    state.db.begin_log_run(1).unwrap();
    let phone = sign_in(&app, "good-sam", "phone").await;
    let mac = sign_in(&app, "good-sam", "mac").await;
    let phone_t = phone["access_token"].as_str().unwrap().to_owned();
    let mac_t = mac["access_token"].as_str().unwrap().to_owned();
    let (_, pushed) = call(
        &app,
        "POST",
        "/sync/push",
        Some(&phone_t),
        Some(json!({ "events": [like("e1", "k1")] })),
    )
    .await;
    let log = pushed["log"].as_str().unwrap().to_owned();
    let seq = pushed["seq"].as_i64().unwrap();

    // In step: no word of a restore.
    let path = format!("/sync/pull?cursor={seq}&log={log}&seen={seq}");
    let (_, got) = call(&app, "GET", &path, Some(&mac_t), None).await;
    assert_eq!(got["log"].as_str(), Some(log.as_str()));
    assert_eq!((got.get("restored"), &got["events"]), (None, &json!([])));

    // It saw more than this log holds, or a run this log never had: told, from the
    // start, without waiting, though the cursor alone would pass.
    for query in [
        format!("cursor={seq}&log={log}&seen={}", seq + 5),
        "cursor=0&log=another&seen=0".to_owned(),
    ] {
        let t = Instant::now();
        let path = format!("/sync/pull?wait=5&{query}");
        let (_, got) = call(&app, "GET", &path, Some(&mac_t), None).await;
        assert!(t.elapsed() < Duration::from_secs(4));
        assert_eq!(got["restored"], true, "{got}");
        assert_eq!(got["events"][0]["id"], "e1");
    }
    // An older app names no run and is answered as before.
    let path = format!("/sync/pull?cursor={seq}");
    let (_, old) = call(&app, "GET", &path, Some(&mac_t), None).await;
    assert_eq!((old.get("restored"), &old["events"]), (None, &json!([])));
}

#[tokio::test]
async fn two_people_on_one_ipad_never_see_each_others_events() {
    let (app, _) = server();
    let sam = sign_in(&app, "good-sam", "ipad").await;
    let alex = sign_in(&app, "good-alex", "ipad").await;
    let sam_phone = sign_in(&app, "good-sam", "sam-phone").await;
    call(
        &app,
        "POST",
        "/sync/push",
        sam["access_token"].as_str(),
        Some(json!({ "events": [like("s1", "k")] })),
    )
    .await;
    let (_, a) = call(
        &app,
        "GET",
        "/sync/pull?cursor=0",
        alex["access_token"].as_str(),
        None,
    )
    .await;
    assert_eq!(a["events"], json!([]), "Alex sees nothing of Sam's");
    let (_, p) = call(
        &app,
        "GET",
        "/sync/pull?cursor=0",
        sam_phone["access_token"].as_str(),
        None,
    )
    .await;
    assert_eq!(p["events"][0]["id"], "s1", "Sam's own phone does");
    let (_, d) = call(&app, "GET", "/devices", alex["access_token"].as_str(), None).await;
    assert_eq!(d["devices"].as_array().unwrap().len(), 1);
}

#[tokio::test]
async fn a_revoked_device_and_a_deleted_profile_stop_working() {
    let (app, state) = server();
    let phone = sign_in(&app, "good-sam", "phone").await;
    let mac = sign_in(&app, "good-sam", "mac").await;
    let mac_t = mac["access_token"].as_str().unwrap();
    let phone_t = phone["access_token"].as_str().unwrap();
    // From the Mac, sign the lost phone out.
    let (s, d) = call(&app, "GET", "/devices", Some(mac_t), None).await;
    assert_eq!(s, StatusCode::OK);
    assert_eq!(d["this_device"], mac["device_id"]);
    let path = format!("/devices/{}", phone["device_id"].as_str().unwrap());
    assert_eq!(
        call(&app, "DELETE", &path, Some(mac_t), None).await.0,
        StatusCode::NO_CONTENT
    );
    assert_eq!(
        call(&app, "GET", "/sync/pull", Some(phone_t), None).await.0,
        StatusCode::UNAUTHORIZED
    );
    let (s, _) = call(
        &app,
        "POST",
        "/auth/refresh",
        None,
        Some(json!({ "refresh_token": phone["refresh_token"] })),
    )
    .await;
    assert_eq!(s, StatusCode::UNAUTHORIZED);
    assert_eq!(
        call(&app, "DELETE", "/devices/nope", Some(mac_t), None)
            .await
            .0,
        StatusCode::NOT_FOUND
    );

    call(
        &app,
        "POST",
        "/sync/push",
        Some(mac_t),
        Some(json!({ "events": [like("m1", "k")] })),
    )
    .await;
    assert_eq!(
        call(&app, "DELETE", "/profile", Some(mac_t), None).await.0,
        StatusCode::NO_CONTENT
    );
    assert_eq!(
        call(&app, "GET", "/devices", Some(mac_t), None).await.0,
        StatusCode::UNAUTHORIZED
    );
    assert_eq!(
        state.db.status().unwrap(),
        Status {
            profiles: 0,
            devices: 0,
            events: 0
        }
    );
}

/// A lost phone: signed out from the Mac, it can't sign itself in again with the media
/// token it still holds; once forgotten (it was found), it can. The server's owner does
/// the same from the machine.
#[tokio::test]
async fn a_signed_out_phone_stays_out_until_it_is_forgotten() {
    let (app, state) = server();
    let phone = sign_in(&app, "good-sam", "phone").await;
    let mac = sign_in(&app, "good-sam", "mac").await;
    let mac_t = mac["access_token"].as_str().unwrap();
    let id = phone["device_id"].as_str().unwrap();
    let path = format!("/devices/{id}");
    assert_eq!(
        call(&app, "DELETE", &path, Some(mac_t), None).await.0,
        StatusCode::NO_CONTENT
    );
    let again = json!({
        "server_id": "srv", "media_token": "good-sam", "device_id": "phone",
        "device_name": "phone", "platform": "ios"
    });
    let (s, v) = call(&app, "POST", "/auth/exchange", None, Some(again.clone())).await;
    assert_eq!(s, StatusCode::FORBIDDEN, "{v}");
    assert!(v["reason"].as_str().unwrap().contains("signed out"));
    // Forgetting a device that is still signed in does nothing.
    let mac_path = format!(
        "/devices/{}?forget=true",
        mac["device_id"].as_str().unwrap()
    );
    assert_eq!(
        call(&app, "DELETE", &mac_path, Some(mac_t), None).await.0,
        StatusCode::NOT_FOUND
    );
    assert_eq!(
        call(
            &app,
            "DELETE",
            &format!("{path}?forget=true"),
            Some(mac_t),
            None
        )
        .await
        .0,
        StatusCode::NO_CONTENT
    );
    let (s, v) = call(&app, "POST", "/auth/exchange", None, Some(again)).await;
    assert_eq!(s, StatusCode::OK, "{v}");

    // The owner, on the server's machine: list, revoke, forget.
    let lines = crate::devices_command_on(&state.db, &["devices".into()], 1).unwrap();
    assert_eq!(lines.len(), 3, "{lines:?}");
    assert!(lines.iter().skip(1).all(|l| l.ends_with("signed in")));
    let phone_id = v["device_id"].as_str().unwrap().to_owned();
    crate::devices_command_on(&state.db, &["revoke-device".into(), phone_id.clone()], 2).unwrap();
    let t = v["access_token"].as_str().unwrap();
    assert_eq!(
        call(&app, "GET", "/sync/pull", Some(t), None).await.0,
        StatusCode::UNAUTHORIZED
    );
    let (s, _) = call(
        &app,
        "POST",
        "/auth/refresh",
        None,
        Some(json!({ "refresh_token": v["refresh_token"] })),
    )
    .await;
    assert_eq!(s, StatusCode::UNAUTHORIZED);
    assert!(
        crate::devices_command_on(&state.db, &["revoke-device".into(), "nope".into()], 3).is_err()
    );
    crate::devices_command_on(&state.db, &["forget-device".into(), phone_id], 4).unwrap();
}

/// A stand-in for LRCLIB (ADR core-0027): one song found, one unknown, and a 429 for
/// anything with "busy" in its title. It keeps every request it gets.
#[derive(Debug, Default)]
struct FakeLrclib(std::sync::Mutex<Vec<encore_sources::transport::Request>>);

impl encore_sources::Transport for FakeLrclib {
    fn send(
        &self,
        req: encore_sources::transport::Request,
    ) -> encore_sources::transport::BoxFuture<
        '_,
        encore_sources::Result<encore_sources::transport::Response>,
    > {
        let title = req
            .url
            .query_pairs()
            .find(|(k, _)| k == "track_name")
            .map(|(_, v)| v.into_owned())
            .unwrap_or_default();
        self.0.lock().unwrap().push(req);
        Box::pin(async move {
            let (status, body, retry) = if title == "Slow Tide" {
                (
                    200,
                    json!({ "id": 1, "trackName": "Slow Tide", "instrumental": false,
                            "plainLyrics": "Under the pier", "syncedLyrics": "[00:01.00]Under the pier" })
                        .to_string(),
                    None,
                )
            } else if title.contains("busy") {
                (429, String::new(), Some(30))
            } else {
                (404, json!({ "name": "TrackNotFound" }).to_string(), None)
            };
            Ok(encore_sources::transport::Response {
                status,
                body: body.into_bytes(),
                server_date_utc_ms: None,
                content_range_total: None,
                retry_after_s: retry,
            })
        })
    }
}

#[tokio::test]
async fn lyrics_come_from_lrclib_once_with_only_the_songs_details() {
    let fake = Arc::new(FakeLrclib::default());
    let state = Arc::new(
        AppState::with_db(db::Db::open_in_memory(), config(), Arc::new(StubCheck))
            .with_lyrics(fake.clone(), "https://lrclib.test"),
    );
    let app = router_from(&state, "192.168.1.20:5000");
    let me = sign_in(&app, "good-sam", "phone").await;
    let t = me["access_token"].as_str().unwrap();
    let ask = |title: &str| {
        json!({ "title": title, "artist": "Ember Cove", "album": "Golden Hour Static",
                "durationMs": 201_400 })
    };
    assert_eq!(
        call(&app, "POST", "/lyrics/lookup", None, Some(ask("Slow Tide")))
            .await
            .0,
        StatusCode::UNAUTHORIZED
    );
    let (s, v) = call(
        &app,
        "POST",
        "/lyrics/lookup",
        Some(t),
        Some(ask("Slow Tide")),
    )
    .await;
    assert_eq!(s, StatusCode::OK, "{v}");
    assert_eq!(v["status"], "found");
    assert_eq!(v["provider"], "LRCLIB");
    assert_eq!(v["synced"], "[00:01.00]Under the pier");
    // Only the song's four details, and a generic name.
    {
        let sent = fake.0.lock().unwrap();
        assert_eq!(sent.len(), 1);
        let r = &sent[0];
        assert_eq!(r.url.host_str(), Some("lrclib.test"));
        assert_eq!(r.url.path(), "/api/get");
        let q: Vec<(String, String)> = r
            .url
            .query_pairs()
            .map(|(k, v)| (k.into(), v.into()))
            .collect();
        assert_eq!(
            q,
            [
                ("track_name".to_owned(), "Slow Tide".to_owned()),
                ("artist_name".into(), "Ember Cove".into()),
                ("album_name".into(), "Golden Hour Static".into()),
                ("duration".into(), "201".into()),
            ]
        );
        let ua = r.headers.iter().find(|(k, _)| k == "User-Agent").unwrap();
        assert_eq!(ua.1, format!("Encore/{}", env!("CARGO_PKG_VERSION")));
        assert!(!r.headers.iter().any(|(k, _)| k == "Authorization"));
    }
    // Asked again (any device, any profile): from the cache.
    let other = sign_in(&app, "good-alex", "tablet").await;
    let (_, again) = call(
        &app,
        "POST",
        "/lyrics/lookup",
        Some(other["access_token"].as_str().unwrap()),
        Some(ask("slow tide")),
    )
    .await;
    assert_eq!(again, v);
    assert_eq!(fake.0.lock().unwrap().len(), 1);
    // "None found" is kept too.
    let (_, none) = call(
        &app,
        "POST",
        "/lyrics/lookup",
        Some(t),
        Some(ask("Quiet Field")),
    )
    .await;
    assert_eq!(none["status"], "none");
    call(
        &app,
        "POST",
        "/lyrics/lookup",
        Some(t),
        Some(ask("Quiet Field")),
    )
    .await;
    assert_eq!(fake.0.lock().unwrap().len(), 2);
    // "Search again" asks about a kept "none", never about words already found.
    for (title, asked) in [("Quiet Field", 3), ("Slow Tide", 3)] {
        let mut body = ask(title);
        body["again"] = json!(true);
        call(&app, "POST", "/lyrics/lookup", Some(t), Some(body)).await;
        assert_eq!(fake.0.lock().unwrap().len(), asked);
    }
    // A 429: told to wait, and nothing more is asked of LRCLIB meanwhile.
    let (_, later) = call(
        &app,
        "POST",
        "/lyrics/lookup",
        Some(t),
        Some(ask("busy one")),
    )
    .await;
    assert_eq!(later["status"], "later");
    assert!(later["retryAfterS"].as_u64().unwrap() >= 30);
    let (_, still) = call(
        &app,
        "POST",
        "/lyrics/lookup",
        Some(t),
        Some(ask("Another")),
    )
    .await;
    assert_eq!(still["status"], "later");
    assert_eq!(fake.0.lock().unwrap().len(), 4);

    // Turned off on the server: refused.
    let mut off = config();
    off.online_lyrics = false;
    let state = Arc::new(AppState::with_db(
        db::Db::open_in_memory(),
        off,
        Arc::new(StubCheck),
    ));
    let app = router_from(&state, "192.168.1.20:5000");
    let me = sign_in(&app, "good-sam", "phone").await;
    let (s, _) = call(
        &app,
        "POST",
        "/lyrics/lookup",
        Some(me["access_token"].as_str().unwrap()),
        Some(ask("Slow Tide")),
    )
    .await;
    assert_eq!(s, StatusCode::FORBIDDEN);
}

/// ADR core-0034: Recap off and Delete past recaps, as the devices sync them.
#[tokio::test]
async fn the_recap_keeps_to_the_profiles_choices() {
    let (app, _state) = server();
    let me = sign_in(&app, "good-sam", "phone").await;
    let t = me["access_token"].as_str().unwrap();
    // 1 June 2025.
    let june = 1_748_736_000_000_i64;
    let mut events: Vec<Value> = (0..12)
        .map(|i| {
            let mut e = play_event(i, "k", june + i as i64 * 300_000);
            e["payload"]["title"] = json!("Slow Tide");
            e["payload"]["artist"] = json!("Ember Cove");
            e["payload"]["durationMs"] = json!(200_000);
            e["payload"]["endReason"] = json!("finished");
            e
        })
        .collect();
    let choice = |id: &str, hlc: &str, on: bool| {
        json!({ "id": id, "kind": "profileChoice", "hlc": hlc, "version": 0,
                "created_utc_ms": june,
                "payload": { "name": "recap", "value": { "enabled": on } } })
    };
    events.push(choice("c1", "0000000000002-0000", false));
    let push = |events: Vec<Value>| Some(json!({ "events": events }));
    let (s, v) = call(&app, "POST", "/sync/push", Some(t), push(events)).await;
    assert_eq!(s, StatusCode::OK, "{v}");
    let context = json!({ "profileId": "p1", "packs": ["editorial"], "southern": false,
                          "utcOffsetMinutes": 0 });
    let (s, _) = call(&app, "PUT", "/recap/context", Some(t), Some(context)).await;
    assert_eq!(s, StatusCode::NO_CONTENT);
    let (s, _) = call(&app, "GET", "/recap/2025", Some(t), None).await;
    assert_eq!(s, StatusCode::NOT_FOUND);

    // An older "on" changes nothing; a newer one does.
    let older = vec![choice("c0", "0000000000001-0000", true)];
    call(&app, "POST", "/sync/push", Some(t), push(older)).await;
    let (s, _) = call(&app, "GET", "/recap/2025", Some(t), None).await;
    assert_eq!(s, StatusCode::NOT_FOUND);
    let newer = vec![choice("c2", "0000000000003-0000", true)];
    call(&app, "POST", "/sync/push", Some(t), push(newer)).await;
    let (s, v) = call(&app, "GET", "/recap/2025", Some(t), None).await;
    assert_eq!(s, StatusCode::OK, "{v}");
    let (_, v) = call(&app, "GET", "/recap", Some(t), None).await;
    assert_eq!(v, json!({ "years": [2025] }));

    let delete = vec![
        json!({ "id": "d1", "kind": "recapDelete", "hlc": "0000000000004-0000",
        "version": 0, "created_utc_ms": june, "payload": { "throughYear": 2025 } }),
    ];
    call(&app, "POST", "/sync/push", Some(t), push(delete)).await;
    let (_, v) = call(&app, "GET", "/recap", Some(t), None).await;
    assert_eq!(v, json!({ "years": [] }));
    let (s, _) = call(&app, "GET", "/recap/2025", Some(t), None).await;
    assert_eq!(s, StatusCode::NOT_FOUND);
}

#[tokio::test]
async fn pushes_are_validated_and_bounded() {
    let (app, _) = server();
    let t = sign_in(&app, "good-sam", "phone").await["access_token"]
        .as_str()
        .unwrap()
        .to_owned();
    let too_many: Vec<Value> = (0..=MAX_PUSH)
        .map(|i| like(&format!("e{i}"), "k"))
        .collect();
    assert_eq!(
        call(
            &app,
            "POST",
            "/sync/push",
            Some(&t),
            Some(json!({ "events": too_many }))
        )
        .await
        .0,
        StatusCode::BAD_REQUEST
    );
    let bad = json!({ "id": "", "kind": "like", "hlc": "x", "payload": {}, "created_utc_ms": 1 });
    assert_eq!(
        call(
            &app,
            "POST",
            "/sync/push",
            Some(&t),
            Some(json!({ "events": [bad] }))
        )
        .await
        .0,
        StatusCode::BAD_REQUEST
    );
    let big = json!({ "id": "big", "kind": "like", "hlc": "x", "created_utc_ms": 1,
                      "payload": { "x": "y".repeat(70_000) } });
    assert_eq!(
        call(
            &app,
            "POST",
            "/sync/push",
            Some(&t),
            Some(json!({ "events": [big] }))
        )
        .await
        .0,
        StatusCode::BAD_REQUEST
    );
}

#[tokio::test]
async fn sign_in_is_rate_limited_per_address() {
    let (app, state) = server();
    for _ in 0..10 {
        sign_in(&app, "good-sam", "phone").await;
    }
    let body = json!({ "server_id": "srv", "media_token": "good-sam", "device_id": "phone",
                       "device_name": "p", "platform": "ios" });
    let resp = app
        .clone()
        .oneshot(
            Request::post("/auth/exchange")
                .header("Content-Type", "application/json")
                .body(Body::from(body.to_string()))
                .unwrap(),
        )
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::TOO_MANY_REQUESTS);
    assert_eq!(resp.headers()["retry-after"], "6");
    // Another address isn't held up.
    let other = router_from(&state, "192.168.1.21:5000");
    sign_in(&other, "good-sam", "phone").await;
}

#[tokio::test]
async fn the_status_page_answers_only_on_the_home_network() {
    let (app, state) = server();
    sign_in(&app, "good-sam", "phone").await;
    let (s, v) = call(&app, "GET", "/admin/status", None, None).await;
    assert_eq!(s, StatusCode::OK);
    assert_eq!(
        (v["profiles"].as_i64(), v["devices"].as_i64()),
        (Some(1), Some(1))
    );
    assert!(!v.to_string().contains("Sam"), "counts only");
    for local in [
        "127.0.0.1:1",
        "10.0.0.2:1",
        "100.64.1.1:1",
        "[::1]:1",
        "[fd00::1]:1",
        "[::ffff:192.168.0.9]:1",
    ] {
        assert_eq!(
            call(
                &router_from(&state, local),
                "GET",
                "/admin/status",
                None,
                None
            )
            .await
            .0,
            StatusCode::OK,
            "{local}"
        );
    }
    for public in ["8.8.8.8:1", "[2001:db8::1]:1"] {
        assert_eq!(
            call(
                &router_from(&state, public),
                "GET",
                "/admin/status",
                None,
                None
            )
            .await
            .0,
            StatusCode::FORBIDDEN,
            "{public}"
        );
    }
    // Through a proxy or tunnel on this machine, the address is local but the request
    // may come from anywhere.
    for header in ["X-Forwarded-For", "Forwarded", "CF-Connecting-IP"] {
        let req = Request::builder()
            .method("GET")
            .uri("/admin/status")
            .header(header, "203.0.113.9")
            .body(Body::empty())
            .unwrap();
        let resp = router_from(&state, "127.0.0.1:1")
            .oneshot(req)
            .await
            .unwrap();
        assert_eq!(resp.status(), StatusCode::FORBIDDEN, "{header}");
    }
}

/// The status page (ADR server-0001): the page itself on the home network only; its data
/// and its actions only with the admin key as well; a sign-out takes at once.
#[tokio::test]
async fn the_status_page_signs_devices_out_only_with_the_owners_key() {
    let (app, state) = server();
    let t = sign_in(&app, "good-sam", "phone").await["access_token"]
        .as_str()
        .unwrap()
        .to_owned();
    let ask = |method: &'static str, path: String, key: Option<String>, client: &'static str| {
        let app = router_from(&state, client);
        async move {
            let mut req = Request::builder().method(method).uri(path);
            if let Some(k) = key {
                req = req.header("X-Encore-Admin-Key", k);
            }
            let resp = app.oneshot(req.body(Body::empty()).unwrap()).await.unwrap();
            let status = resp.status();
            let headers = resp.headers().clone();
            let bytes = resp.into_body().collect().await.unwrap().to_bytes();
            (
                status,
                headers,
                String::from_utf8_lossy(&bytes).into_owned(),
            )
        }
    };
    const HOME: &str = "192.168.1.20:5000";
    let (s, headers, page) = ask("GET", "/admin".into(), None, HOME).await;
    assert_eq!(s, StatusCode::OK);
    assert!(page.contains("Encore server") && !page.contains("Sam"));
    assert!(
        headers["content-security-policy"]
            .to_str()
            .unwrap()
            .contains("default-src 'none'")
    );
    for path in ["/admin/app.js", "/admin/style.css"] {
        assert_eq!(ask("GET", path.into(), None, HOME).await.0, StatusCode::OK);
    }
    let key = state.admin_key.clone();
    let away = ask("GET", "/admin".into(), None, "8.8.8.8:1").await;
    assert_eq!(away.0, StatusCode::FORBIDDEN);
    let away = ask(
        "GET",
        "/admin/overview".into(),
        Some(key.clone()),
        "8.8.8.8:1",
    )
    .await;
    assert_eq!(away.0, StatusCode::FORBIDDEN);
    for wrong in [None, Some("not-the-key".to_owned())] {
        let (s, _, body) = ask("GET", "/admin/overview".into(), wrong, HOME).await;
        assert_eq!(s, StatusCode::UNAUTHORIZED);
        assert!(!body.contains("Sam"));
    }
    let (s, _, body) = ask("GET", "/admin/overview".into(), Some(key.clone()), HOME).await;
    assert_eq!(s, StatusCode::OK, "{body}");
    let v: Value = serde_json::from_str(&body).unwrap();
    assert_eq!(v["devices"][0]["user_name"], "Sam");
    assert_eq!(v["devices"][0]["signed_out"], false);
    assert_eq!(v["storage"]["profiles"][0]["events"], 0);
    let id = v["devices"][0]["device_id"].as_str().unwrap().to_owned();

    let out = format!("/admin/devices/{id}/sign-out");
    assert_eq!(
        ask("POST", out.clone(), None, HOME).await.0,
        StatusCode::UNAUTHORIZED
    );
    assert_eq!(
        call(&app, "GET", "/devices", Some(&t), None).await.0,
        StatusCode::OK
    );
    assert_eq!(
        ask("POST", out, Some(key.clone()), HOME).await.0,
        StatusCode::NO_CONTENT
    );
    assert_eq!(
        call(&app, "GET", "/devices", Some(&t), None).await.0,
        StatusCode::UNAUTHORIZED
    );
    let forget = format!("/admin/devices/{id}/forget");
    assert_eq!(
        ask("POST", forget, Some(key.clone()), HOME).await.0,
        StatusCode::NO_CONTENT
    );
    // Guessing is slowed.
    let mut last = StatusCode::OK;
    for _ in 0..12 {
        last = ask("GET", "/admin/overview".into(), Some("guess".into()), HOME)
            .await
            .0;
    }
    assert_eq!(last, StatusCode::TOO_MANY_REQUESTS);
}

/// Finding the server (ADR core-0032): it answers an app's search with its port, never
/// while it only listens on its own machine.
#[test]
fn the_server_answers_a_search_of_the_home_network() {
    use encore_core::discovery;
    let socket = std::net::UdpSocket::bind("127.0.0.1:0").unwrap();
    let at = socket.local_addr().unwrap();
    std::thread::spawn(move || {
        crate::discovery::answer(socket, "Den".into(), 8097, None);
    });
    let found = discovery::search_at(&[at], Duration::from_millis(1_500)).unwrap();
    assert_eq!(found.len(), 1, "{found:?}");
    assert_eq!(found[0].url, "http://127.0.0.1:8097");
    assert_eq!(found[0].name, "Den");

    let mut c = config();
    assert!(!crate::discovery::announces(&c), "loopback only");
    c.announce_url = Some("https://music.example".into());
    assert!(crate::discovery::announces(&c));
    c.bind = "0.0.0.0:8097".parse().unwrap();
    c.announce_url = None;
    assert!(crate::discovery::announces(&c));
    c.discovery = false;
    assert!(!crate::discovery::announces(&c));
}

/// The real check against Jellyfin's replies (stand-ins until the recording).
#[tokio::test]
async fn the_jellyfin_check_asks_the_trusted_server_who_a_token_belongs_to() {
    use encore_sources::{FixtureExchange, FixtureTransport};
    let ex = |path: &str, status: u16, body: Value| FixtureExchange {
        origin: None,
        method: "GET".into(),
        path: path.into(),
        query: Default::default(),
        status,
        body: Some(body),
        body_text: None,
        body_hex: None,
        error: None,
        date: None,
    };
    let info = json!({ "ProductName": "Jellyfin Server", "Id": "srv-1", "Version": "10.10.7",
                       "ServerName": "Home" });
    let good = FixtureTransport::new(vec![
        ex("/System/Info/Public", 200, info.clone()),
        ex(
            "/Users/Me",
            200,
            json!({ "Id": "u1", "Name": "Sam", "ServerId": "srv-1" }),
        ),
    ]);
    let urls = jellyfin_urls("http://jellyfin:8096").unwrap();
    let check = JellyfinCheck::new(urls.clone(), Arc::new(good));
    assert_eq!(
        check.check("srv-1", "t").await,
        Ok(CheckedUser {
            user_id: "u1".into(),
            user_name: "Sam".into()
        })
    );
    assert_eq!(
        check.check("someone-else", "t").await,
        Err(CheckError::UnknownServer)
    );

    let refused = FixtureTransport::new(vec![
        ex("/System/Info/Public", 200, info),
        ex("/Users/Me", 401, json!({})),
    ]);
    let check = JellyfinCheck::new(urls, Arc::new(refused));
    assert_eq!(check.check("srv-1", "t").await, Err(CheckError::Rejected));
}

/// The real check on the owner's real replies (tools/fixtures/jellyfin/
/// recorded-phase4.json, read-only, 7 November 2026): the token names its user;
/// after sign-out the same token is refused.
#[tokio::test]
async fn the_jellyfin_check_on_the_recorded_server() {
    use encore_sources::FixtureTransport;
    const RECORDED: &str = include_str!("../../tools/fixtures/jellyfin/recorded-phase4.json");
    let exchanges: Value = serde_json::from_str(RECORDED).unwrap();
    let me = exchanges
        .as_array()
        .unwrap()
        .iter()
        .find(|x| x["path"] == "/Users/Me" && x["status"] == 200)
        .unwrap();
    let server_id = me["body"]["ServerId"].as_str().unwrap().to_owned();
    let user_id = me["body"]["Id"].as_str().unwrap().to_owned();
    // The recording names the server by its anonymized address.
    let urls = jellyfin_urls("http://jellyfin.local:8096").unwrap();
    let check = JellyfinCheck::new(
        urls,
        Arc::new(FixtureTransport::from_json(RECORDED).unwrap()),
    );
    let user = check.check(&server_id, "anonymized-token").await.unwrap();
    assert_eq!(user.user_id, user_id);
    assert_eq!(user.user_name, me["body"]["Name"].as_str().unwrap());
    // The recording's next /Users/Me is after sign-out: refused.
    assert_eq!(
        check.check(&server_id, "anonymized-token").await,
        Err(CheckError::Rejected)
    );
    // Another server's ID isn't this one.
    assert_eq!(
        check.check("someone-elses-server", "t").await,
        Err(CheckError::UnknownServer)
    );
}

fn catalog_json(artists: usize) -> Value {
    let mut songs = Vec::new();
    for a in 0..artists {
        let genre = ["Folk", "Rock", "Jazz"][a % 3];
        for t in 0..6 {
            songs.push(json!({
                "key": format!("k{a:02}-{t}"), "title": format!("Song {t}"), "artists": [format!("Artist {a}")],
                "album": format!("Album {a}"), "album_artist": format!("Artist {a}"),
                "genres": [genre], "year": 1990 + a as i64,
                "duration_ms": 200000, "added_utc_ms": 1, "server_play_count": 0,
                "server_last_played_utc_ms": null, "server_favorite": false, "explicit": false
            }));
        }
    }
    json!({ "hash": format!("h{artists}"), "songs": songs })
}

fn play_event(id: usize, key: &str, at: i64) -> Value {
    json!({ "id": format!("p{id}"), "kind": "play", "hlc": format!("{:013}-0000", at), "version": 1,
            "created_utc_ms": at, "payload": { "songKey": key, "startedUtcMs": at, "utcOffsetMinutes": 0,
            "listenedMs": 200000, "signal": "finished", "chosenBy": "user", "startedFrom": "album" } })
}

/// Household learning (ADR core-0030): nothing flows until both profiles opted in, and
/// what flows is counts of songs heard together, with no name.
#[tokio::test]
async fn household_counts_flow_only_between_profiles_that_both_opted_in() {
    let (app, _) = server();
    let sam = sign_in(&app, "good-sam", "phone").await["access_token"]
        .as_str()
        .unwrap()
        .to_owned();
    let alex = sign_in(&app, "good-alex", "tablet").await["access_token"]
        .as_str()
        .unwrap()
        .to_owned();
    let now = now_ms();
    let plays: Vec<Value> = ["a", "b"]
        .iter()
        .enumerate()
        .map(|(i, key)| play_event(i, key, now - 1_000_000 + i as i64 * 200_000))
        .collect();
    call(
        &app,
        "POST",
        "/sync/push",
        Some(&alex),
        Some(json!({ "events": plays })),
    )
    .await;

    let on = Some(json!({ "optedIn": true }));
    let (s, v) = call(&app, "PUT", "/household", Some(&sam), on.clone()).await;
    assert_eq!(s, StatusCode::OK, "{v}");
    assert_eq!(v, json!({ "optedIn": true, "others": 0 }));
    let (_, v) = call(&app, "GET", "/household/co-listens", Some(&sam), None).await;
    assert_eq!(v, json!({ "others": 0, "pairs": [] }));

    call(&app, "PUT", "/household", Some(&alex), on).await;
    let (_, v) = call(&app, "GET", "/household/co-listens", Some(&sam), None).await;
    assert_eq!(v, json!({ "others": 1, "pairs": [["a", "b", 1]] }));
    assert!(!v.to_string().contains("Alex"));

    let off = Some(json!({ "optedIn": false }));
    call(&app, "PUT", "/household", Some(&alex), off).await;
    let (_, v) = call(&app, "GET", "/household", Some(&sam), None).await;
    assert_eq!(v["others"], 0);
    let (s, _) = call(&app, "GET", "/household", None, None).await;
    assert_eq!(s, StatusCode::UNAUTHORIZED);
}

/// Phase 5: the server builds the mixes from the synced plays and the song list a
/// device sent, keeps them until a new set is due, and Clear history clears them.
#[tokio::test]
async fn the_server_builds_mixes_from_the_log_and_the_catalog() {
    let (app, state) = server();
    let t = sign_in(&app, "good-sam", "phone").await["access_token"]
        .as_str()
        .unwrap()
        .to_owned();
    // No song list yet: the device builds its own.
    let (s, _) = call(&app, "POST", "/recs/home", Some(&t), Some(json!({}))).await;
    assert_eq!(s, StatusCode::NOT_FOUND);
    let (_, h) = call(&app, "GET", "/catalog/hash", Some(&t), None).await;
    assert_eq!(h["hash"], Value::Null);
    let (s, _) = call(&app, "PUT", "/catalog", Some(&t), Some(catalog_json(20))).await;
    assert_eq!(s, StatusCode::OK);
    let (_, h) = call(&app, "GET", "/catalog/hash", Some(&t), None).await;
    assert_eq!(h["hash"], "h20");

    // 60 plays spread over the last 40 days.
    let now = now_ms();
    let plays: Vec<Value> = (0..60)
        .map(|i| {
            play_event(
                i,
                &format!("k{:02}-{}", i % 20, i % 6),
                now - (40 - i as i64 * 2 / 3) * 86_400_000,
            )
        })
        .collect();
    call(
        &app,
        "POST",
        "/sync/push",
        Some(&t),
        Some(json!({ "events": plays })),
    )
    .await;
    let (s, r) = call(
        &app,
        "POST",
        "/recs/home",
        Some(&t),
        Some(json!({ "utcOffsetMinutes": 60 })),
    )
    .await;
    assert_eq!(s, StatusCode::OK, "{r}");
    assert_eq!(r["builtNow"], true);
    let mixes = r["set"]["mixes"].as_array().unwrap();
    assert!(!mixes.is_empty(), "{r}");
    assert_eq!(r["set"]["playsCounted"], 60);
    // Asked again: the same set, not rebuilt.
    let (_, again) = call(
        &app,
        "POST",
        "/recs/home",
        Some(&t),
        Some(json!({ "utcOffsetMinutes": 60 })),
    )
    .await;
    assert_eq!(again["builtNow"], false);
    assert_eq!(again["set"], r["set"]);
    // Regenerate builds anew.
    let (_, re) = call(
        &app,
        "POST",
        "/recs/home",
        Some(&t),
        Some(json!({ "utcOffsetMinutes": 60, "regenerate": true })),
    )
    .await;
    assert_eq!(re["builtNow"], true);

    // Clear listening history: the plays go, and a late older play stays gone.
    let clear = json!({ "id": "c1", "kind": "clearHistory", "hlc": format!("{:013}-0000", now), "version": 0,
                        "created_utc_ms": now, "payload": { "beforeUtcMs": now } });
    call(
        &app,
        "POST",
        "/sync/push",
        Some(&t),
        Some(json!({ "events": [clear] })),
    )
    .await;
    let late = play_event(99, "k00-0", now - 1000);
    let (_, r) = call(
        &app,
        "POST",
        "/sync/push",
        Some(&t),
        Some(json!({ "events": [late] })),
    )
    .await;
    assert_eq!(
        r["accepted"][0], "p99",
        "accepted, so the device stops sending it"
    );
    let left = state.db.all_events(1).unwrap();
    assert!(
        left.iter().all(|e| e.kind != "play"),
        "no play survives the clear"
    );
    let (_, r) = call(
        &app,
        "POST",
        "/recs/home",
        Some(&t),
        Some(json!({ "utcOffsetMinutes": 60 })),
    )
    .await;
    assert_eq!(r["set"]["playsCounted"], 0);
}

/// Phase 10 (docs/adr/core-0020): the server trains the learned ranker from the synced plays
/// only when it is due, sends the same one until then, and drops it with Clear history.
#[tokio::test]
async fn the_server_trains_the_ranker_when_due_and_clears_it_with_the_history() {
    let (app, state) = server();
    let t = sign_in(&app, "good-sam", "phone").await["access_token"]
        .as_str()
        .unwrap()
        .to_owned();
    let body = Some(json!({ "utcOffsetMinutes": 0 }));
    let (s, _) = call(&app, "POST", "/recs/model", Some(&t), body.clone()).await;
    assert_eq!(s, StatusCode::NOT_FOUND, "no song list yet");
    call(&app, "PUT", "/catalog", Some(&t), Some(catalog_json(20))).await;

    // App-chosen plays over the last 60 days, a third skipped early.
    let now = now_ms();
    let push = |from: usize, to: usize| {
        let events: Vec<Value> = (from..to)
            .map(|i| {
                let mut e = play_event(
                    i,
                    &format!("k{:02}-{}", i % 20, i % 6),
                    now - 60 * 86_400_000 + i as i64 * 3_600_000,
                );
                e["payload"]["chosenBy"] = json!("app");
                if i % 3 == 0 {
                    e["payload"]["signal"] = json!("skippedEarly");
                }
                e
            })
            .collect();
        json!({ "events": events })
    };
    call(&app, "POST", "/sync/push", Some(&t), Some(push(0, 100))).await;
    let (s, r) = call(&app, "POST", "/recs/model", Some(&t), body.clone()).await;
    assert_eq!(s, StatusCode::OK, "{r}");
    assert_eq!(r["trained"], Value::Null, "too few plays");
    assert_eq!(r["trainedNow"], false);

    call(&app, "POST", "/sync/push", Some(&t), Some(push(100, 400))).await;
    let (_, r) = call(&app, "POST", "/recs/model", Some(&t), body.clone()).await;
    assert_eq!(r["trainedNow"], true, "{r}");
    assert_eq!(r["trained"]["plays"], 400);
    let (_, again) = call(&app, "POST", "/recs/model", Some(&t), body.clone()).await;
    assert_eq!(again["trainedNow"], false, "not due again");
    assert_eq!(again["trained"], r["trained"]);
    // Home still builds with it in place.
    let (s, _) = call(&app, "POST", "/recs/home", Some(&t), body.clone()).await;
    assert_eq!(s, StatusCode::OK);

    let clear = json!({ "id": "c1", "kind": "clearHistory", "hlc": format!("{:013}-0000", now), "version": 0,
                        "created_utc_ms": now, "payload": { "beforeUtcMs": now } });
    call(
        &app,
        "POST",
        "/sync/push",
        Some(&t),
        Some(json!({ "events": [clear] })),
    )
    .await;
    assert_eq!(
        state.db.profile_value(1, crate::db::RANKER_KEY).unwrap(),
        None
    );
    let (_, r) = call(&app, "POST", "/recs/model", Some(&t), body).await;
    assert_eq!(r["trained"], Value::Null, "gone with the history");
}

/// Phase 10 (docs/adr/core-0019): a song is analysed once per media server. A device claims
/// it, the others are kept off it for an hour, the row it sends is what they look up, and only
/// keys a device asks about come back.
#[tokio::test]
async fn devices_share_sound_analysis_and_never_work_on_the_same_song() {
    let (app, _) = server();
    let token = |v: Value| v["access_token"].as_str().unwrap().to_owned();
    let phone = token(sign_in(&app, "good-sam", "phone").await);
    let tablet = token(sign_in(&app, "good-sam", "tablet").await);
    let keys = json!({ "keys": ["a", "b", "c"] });

    let (s, r) = call(
        &app,
        "POST",
        "/sound/claim",
        Some(&phone),
        Some(keys.clone()),
    )
    .await;
    assert_eq!(s, StatusCode::OK, "{r}");
    assert_eq!(r["granted"], json!(["a", "b", "c"]));
    let (_, r) = call(
        &app,
        "POST",
        "/sound/claim",
        Some(&tablet),
        Some(keys.clone()),
    )
    .await;
    assert_eq!(r["granted"], json!([]), "the phone is on them");
    let (_, r) = call(
        &app,
        "POST",
        "/sound/claim",
        Some(&phone),
        Some(keys.clone()),
    )
    .await;
    assert_eq!(
        r["granted"],
        json!(["a", "b", "c"]),
        "a device may claim again"
    );

    let row = |k: &str, version: u32| {
        json!({ "songKey": k, "version": version, "state": "ok", "reason": null, "profile": "0a0b",
                "model": "yamnet-v1", "embedding": "ff00", "analysedUtcMs": 5 })
    };
    let (s, r) = call(
        &app,
        "PUT",
        "/sound",
        Some(&phone),
        Some(
            json!({ "sounds": [row("a", 1), { "songKey": "b", "version": 1, "state": "unavailable",
            "reason": "no decoder for Opus", "profile": null, "model": null, "embedding": null,
            "analysedUtcMs": 6 }] }),
        ),
    )
    .await;
    assert_eq!(s, StatusCode::OK, "{r}");
    assert_eq!(r["stored"], 2);
    // An older version never replaces a newer one.
    call(
        &app,
        "PUT",
        "/sound",
        Some(&phone),
        Some(json!({ "sounds": [row("a", 2)] })),
    )
    .await;
    let (_, r) = call(
        &app,
        "PUT",
        "/sound",
        Some(&tablet),
        Some(json!({ "sounds": [row("a", 1)] })),
    )
    .await;
    assert_eq!(r["stored"], 0);
    // A version no analysis has is refused: it could never be replaced.
    let (s, _) = call(
        &app,
        "PUT",
        "/sound",
        Some(&phone),
        Some(json!({ "sounds": [row("a", u32::MAX)] })),
    )
    .await;
    assert_eq!(s, StatusCode::BAD_REQUEST);

    let (_, r) = call(
        &app,
        "POST",
        "/sound/lookup",
        Some(&tablet),
        Some(keys.clone()),
    )
    .await;
    let sounds = r["sounds"].as_array().unwrap();
    assert_eq!(sounds.len(), 2, "{r}");
    assert_eq!(sounds[0]["version"], 2);
    assert_eq!(sounds[1]["reason"], "no decoder for Opus");
    // Analysed songs can't be claimed; c is still the phone's.
    let (_, r) = call(&app, "POST", "/sound/claim", Some(&tablet), Some(keys)).await;
    assert_eq!(r["granted"], json!([]));

    // Shapes a real row never has are refused whole.
    let mut bad = row("d", 1);
    bad["profile"] = json!("not hex");
    let (s, _) = call(
        &app,
        "PUT",
        "/sound",
        Some(&phone),
        Some(json!({ "sounds": [bad] })),
    )
    .await;
    assert_eq!(s, StatusCode::BAD_REQUEST);
    let many: Vec<String> = (0..201).map(|i| format!("k{i}")).collect();
    let (s, _) = call(
        &app,
        "POST",
        "/sound/lookup",
        Some(&phone),
        Some(json!({ "keys": many })),
    )
    .await;
    assert_eq!(s, StatusCode::BAD_REQUEST);
    let (s, _) = call(
        &app,
        "POST",
        "/sound/lookup",
        None,
        Some(json!({ "keys": [] })),
    )
    .await;
    assert_eq!(s, StatusCode::UNAUTHORIZED);
}

/// Owner, 24 November 2026: Delete sound analysis starts over everywhere, the companion's
/// shared copy included; the same delete pushed again later leaves newer analysis alone.
#[tokio::test]
async fn deleting_sound_analysis_clears_the_shared_copy_once() {
    let (app, _) = server();
    let phone = sign_in(&app, "good-sam", "phone").await["access_token"]
        .as_str()
        .unwrap()
        .to_owned();
    let row = |k: &str| {
        json!({ "songKey": k, "version": 1, "state": "ok", "reason": null, "profile": "0a0b",
                "model": "yamnet-v1", "embedding": "ff00", "analysedUtcMs": 5 })
    };
    let lookup = |keys: Value| call(&app, "POST", "/sound/lookup", Some(&phone), Some(keys));
    call(
        &app,
        "PUT",
        "/sound",
        Some(&phone),
        Some(json!({ "sounds": [row("a"), row("b")] })),
    )
    .await;
    assert_eq!(
        lookup(json!({ "keys": ["a", "b"] })).await.1["sounds"]
            .as_array()
            .unwrap()
            .len(),
        2
    );

    let now = now_ms() + 1;
    let delete = json!({ "id": "sd1", "kind": "soundDelete", "hlc": format!("{:013}-0000", now), "version": 0,
                         "created_utc_ms": now, "payload": { "beforeUtcMs": now } });
    let (s, r) = call(
        &app,
        "POST",
        "/sync/push",
        Some(&phone),
        Some(json!({ "events": [delete.clone()] })),
    )
    .await;
    assert_eq!(s, StatusCode::OK, "{r}");
    assert_eq!(
        lookup(json!({ "keys": ["a", "b"] })).await.1["sounds"]
            .as_array()
            .unwrap()
            .len(),
        0
    );

    // Analysed again after the delete, then the old delete arrives again: the new row stays.
    std::thread::sleep(std::time::Duration::from_millis(5));
    call(
        &app,
        "PUT",
        "/sound",
        Some(&phone),
        Some(json!({ "sounds": [row("a")] })),
    )
    .await;
    call(
        &app,
        "POST",
        "/sync/push",
        Some(&phone),
        Some(json!({ "events": [delete] })),
    )
    .await;
    assert_eq!(
        lookup(json!({ "keys": ["a"] })).await.1["sounds"]
            .as_array()
            .unwrap()
            .len(),
        1
    );
}

#[test]
fn the_servers_history_merges_likes_and_not_interested_by_the_latest_change() {
    let ev = |id: &str, kind: &str, hlc: &str, device: &str, payload: Value| Event {
        id: id.into(),
        device_id: device.into(),
        kind: kind.into(),
        hlc: hlc.into(),
        version: 0,
        payload,
        created_utc_ms: 5,
    };
    let songs: Vec<encore_recs::Song> =
        serde_json::from_value(catalog_json(2)["songs"].clone()).unwrap();
    let cat = encore_recs::Catalog::new(songs);
    let events = vec![
        ev(
            "1",
            "like",
            "h1",
            "phone",
            json!({ "songKeys": ["k00-0", "k00-1"] }),
        ),
        ev("2", "unlike", "h2", "mac", json!({ "songKeys": ["k00-1"] })),
        ev(
            "3",
            "undo",
            "h0",
            "pad",
            json!({ "undoes": "like", "songKeys": ["k00-0"] }),
        ),
        ev(
            "4",
            "notInterested",
            "h3",
            "phone",
            json!({ "scope": "artist", "value": "Artist 1", "removed": false }),
        ),
        ev(
            "5",
            "notInterested",
            "h4",
            "mac",
            json!({ "scope": "artist", "value": "Artist 1", "removed": true }),
        ),
        ev(
            "6",
            "resetSuggestions",
            "h5",
            "mac",
            json!({ "epochUtcMs": 77 }),
        ),
    ];
    let h = crate::history_from(&events, &cat);
    assert_eq!(
        h.likes.iter().map(|(k, _)| k.as_str()).collect::<Vec<_>>(),
        ["k00-0"],
        "the older undo loses"
    );
    assert!(h.not_interested.is_empty(), "the later removal wins");
    assert_eq!(h.epoch_start_utc_ms, 77);
}

// ---- Phase 7: the live link (`GET /ws`) over a real socket ----

use futures_util::{SinkExt, StreamExt};
use tokio_tungstenite::tungstenite::{self, client::IntoClientRequest};

type Ws =
    tokio_tungstenite::WebSocketStream<tokio_tungstenite::MaybeTlsStream<tokio::net::TcpStream>>;

/// The same state over a real loopback socket (the in-process router can't upgrade).
async fn serve(state: &Arc<AppState>) -> SocketAddr {
    let listener = tokio::net::TcpListener::bind("127.0.0.1:0").await.unwrap();
    let addr = listener.local_addr().unwrap();
    let app = app(state.clone());
    tokio::spawn(async move {
        axum::serve(
            listener,
            app.into_make_service_with_connect_info::<SocketAddr>(),
        )
        .await
        .unwrap();
    });
    addr
}

async fn connect(addr: SocketAddr, token: &str) -> Result<Ws, tungstenite::Error> {
    let mut req = format!("ws://{addr}/ws").into_client_request().unwrap();
    req.headers_mut()
        .insert("Authorization", format!("Bearer {token}").parse().unwrap());
    tokio_tungstenite::connect_async(req)
        .await
        .map(|(ws, _)| ws)
}

async fn send(ws: &mut Ws, v: Value) {
    ws.send(tungstenite::Message::Text(v.to_string().into()))
        .await
        .unwrap();
}

/// The next message of `kind`, skipping others; None after `limit` or a close.
async fn next_of(ws: &mut Ws, kind: &str, limit: Duration) -> Option<Value> {
    let deadline = tokio::time::Instant::now() + limit;
    loop {
        let msg = tokio::time::timeout_at(deadline, ws.next())
            .await
            .ok()??
            .ok()?;
        match msg {
            tungstenite::Message::Text(t) => {
                let v: Value = serde_json::from_str(t.as_str()).unwrap();
                if v["type"] == kind {
                    return Some(v);
                }
            }
            tungstenite::Message::Close(f) => {
                return (kind == "close")
                    .then(|| json!({ "reason": f.map(|f| f.reason.to_string()) }));
            }
            _ => {}
        }
    }
}

const SOON: Duration = Duration::from_secs(3);

#[tokio::test(flavor = "multi_thread", worker_threads = 2)]
async fn the_live_link_carries_presence_relays_and_nudges_within_one_profile_only() {
    let (app, state) = server();
    let addr = serve(&state).await;
    let phone = sign_in(&app, "good-sam", "phone").await;
    let mac = sign_in(&app, "good-sam", "mac").await;
    let alex = sign_in(&app, "good-alex", "alex-ipad").await;
    let tok = |v: &Value| v["access_token"].as_str().unwrap().to_owned();
    let id = |v: &Value| v["device_id"].as_str().unwrap().to_owned();

    // No token, or a bad one: no link.
    assert!(connect(addr, "nonsense").await.is_err());

    let mut p = connect(addr, &tok(&phone)).await.unwrap();
    let welcome = next_of(&mut p, "welcome", SOON).await.unwrap();
    assert_eq!(welcome["deviceId"], id(&phone));
    assert_eq!(welcome["devices"], json!([]));
    let mut m = connect(addr, &tok(&mac)).await.unwrap();
    let welcome = next_of(&mut m, "welcome", SOON).await.unwrap();
    assert_eq!(welcome["devices"][0]["deviceId"], id(&phone), "{welcome}");
    let mut a = connect(addr, &tok(&alex)).await.unwrap();
    assert_eq!(
        next_of(&mut a, "welcome", SOON).await.unwrap()["devices"],
        json!([])
    );
    // The phone hears the Mac come online.
    let online = next_of(&mut p, "presence", SOON).await.unwrap();
    assert_eq!(
        (online["deviceId"].as_str(), online["online"].as_bool()),
        (Some(id(&mac).as_str()), Some(true))
    );

    // Presence reaches the Mac, and never Alex.
    send(
        &mut p,
        json!({ "type": "presence", "presence": { "state": "playing", "title": "Song" } }),
    )
    .await;
    let seen = next_of(&mut m, "presence", SOON).await.unwrap();
    assert_eq!(seen["presence"]["state"], "playing");
    // A relay to the Mac arrives from the phone; one to Alex's iPad doesn't.
    send(
        &mut p,
        json!({ "type": "relay", "to": id(&mac), "msgId": "m1", "body": { "kind": "offer" } }),
    )
    .await;
    let got = next_of(&mut m, "relay", SOON).await.unwrap();
    assert_eq!(
        (got["from"].as_str(), got["msgId"].as_str()),
        (Some(id(&phone).as_str()), Some("m1"))
    );
    assert!(got["serverMs"].as_i64().unwrap() > 0);
    send(
        &mut p,
        json!({ "type": "relay", "to": id(&alex), "msgId": "m2", "body": {} }),
    )
    .await;
    assert_eq!(
        next_of(&mut p, "undeliverable", SOON).await.unwrap()["msgId"],
        "m2"
    );
    assert!(
        next_of(&mut a, "relay", Duration::from_millis(300))
            .await
            .is_none()
    );
    assert!(
        next_of(&mut a, "presence", Duration::from_millis(100))
            .await
            .is_none()
    );
    // Ping carries the server's clock for the start position.
    send(&mut m, json!({ "type": "ping", "t": 123 })).await;
    let pong = next_of(&mut m, "pong", SOON).await.unwrap();
    assert_eq!(pong["t"], 123);
    assert!(pong["serverMs"].as_i64().unwrap() > 0);

    // A push from the phone nudges the Mac (not the phone, not Alex).
    let (s, _) = call(
        &app,
        "POST",
        "/sync/push",
        Some(&tok(&phone)),
        Some(json!({ "events": [like("e1", "song-a")] })),
    )
    .await;
    assert_eq!(s, StatusCode::OK);
    assert!(next_of(&mut m, "nudge", SOON).await.is_some());
    assert!(
        next_of(&mut a, "nudge", Duration::from_millis(300))
            .await
            .is_none()
    );

    // /devices says who is online and what they play; rename tells every link.
    let (_, list) = call(&app, "GET", "/devices", Some(&tok(&mac)), None).await;
    let row = |name: &str| {
        list["devices"]
            .as_array()
            .unwrap()
            .iter()
            .find(|d| d["name"] == name)
            .cloned()
            .unwrap()
    };
    assert_eq!(row("phone")["online"], true);
    assert_eq!(row("phone")["presence"]["state"], "playing");
    let path = format!("/devices/{}", id(&phone));
    let (s, _) = call(
        &app,
        "PATCH",
        &path,
        Some(&tok(&mac)),
        Some(json!({ "name": "Sam's Pixel" })),
    )
    .await;
    assert_eq!(s, StatusCode::NO_CONTENT);
    assert!(next_of(&mut p, "devices", SOON).await.is_some());
    let (s, _) = call(
        &app,
        "PATCH",
        &path,
        Some(&tok(&mac)),
        Some(json!({ "name": "  " })),
    )
    .await;
    assert_eq!(s, StatusCode::BAD_REQUEST);
    let other = format!("/devices/{}", id(&alex));
    let (s, _) = call(
        &app,
        "PATCH",
        &other,
        Some(&tok(&mac)),
        Some(json!({ "name": "Mine now" })),
    )
    .await;
    assert_eq!(
        s,
        StatusCode::NOT_FOUND,
        "another profile's device can't be renamed"
    );

    // Signing the Mac out from the phone closes its link at once.
    let (s, _) = call(
        &app,
        "DELETE",
        &format!("/devices/{}", id(&mac)),
        Some(&tok(&phone)),
        None,
    )
    .await;
    assert_eq!(s, StatusCode::NO_CONTENT);
    let closed = next_of(&mut m, "close", SOON).await.unwrap();
    assert_eq!(closed["reason"], "signed out");
    let gone = next_of(&mut p, "presence", SOON).await.unwrap();
    assert_eq!(
        (gone["deviceId"].as_str(), gone["online"].as_bool()),
        (Some(id(&mac).as_str()), Some(false))
    );
    assert!(
        connect(addr, &tok(&mac)).await.is_err(),
        "a revoked token can't reconnect"
    );
}

#[tokio::test(flavor = "multi_thread", worker_threads = 2)]
async fn the_live_link_is_bounded() {
    let (app, state) = server();
    let addr = serve(&state).await;
    let phone = sign_in(&app, "good-sam", "phone").await;
    let token = phone["access_token"].as_str().unwrap().to_owned();

    // Too big: the link closes.
    let mut p = connect(addr, &token).await.unwrap();
    next_of(&mut p, "welcome", SOON).await.unwrap();
    let big = "x".repeat(MAX_MESSAGE_BYTES + 1);
    let _ = p.send(tungstenite::Message::Text(big.into())).await;
    assert!(
        next_of(&mut p, "welcome", SOON).await.is_none(),
        "closed after a message over the limit"
    );

    // Too many in one second: closed with the reason.
    let mut p = connect(addr, &token).await.unwrap();
    next_of(&mut p, "welcome", SOON).await.unwrap();
    for i in 0..(MAX_PER_SECOND + 5) {
        if p.send(tungstenite::Message::Text(
            json!({ "type": "ping", "t": i }).to_string().into(),
        ))
        .await
        .is_err()
        {
            break;
        }
    }
    let closed = next_of(&mut p, "close", SOON).await.unwrap();
    assert_eq!(closed["reason"], "too many messages");

    // Garbage gets an error, not a crash; the link stays.
    let mut p = connect(addr, &token).await.unwrap();
    next_of(&mut p, "welcome", SOON).await.unwrap();
    p.send(tungstenite::Message::Text("{nope".into()))
        .await
        .unwrap();
    assert!(next_of(&mut p, "error", SOON).await.is_some());
    send(&mut p, json!({ "type": "ping", "t": 1 })).await;
    assert!(next_of(&mut p, "pong", SOON).await.is_some());
    // A newer link of the same device replaces the older one.
    let mut q = connect(addr, &token).await.unwrap();
    next_of(&mut q, "welcome", SOON).await.unwrap();
    assert_eq!(
        next_of(&mut p, "close", SOON).await.unwrap()["reason"],
        "replaced by a newer connection"
    );
}

/// ADR core-0021, point 9: a Navidrome sign-in is checked on a trusted address and the
/// account is named by that address, whatever server ID the device sends.
#[tokio::test]
async fn a_subsonic_sign_in_is_checked_on_the_trusted_address_and_named_by_it() {
    use crate::auth::MediaCheck;
    let fixtures = std::fs::read_to_string(concat!(
        env!("CARGO_MANIFEST_DIR"),
        "/../tools/fixtures/subsonic/server.json"
    ))
    .unwrap();
    let transport = Arc::new(encore_sources::FixtureTransport::from_json(&fixtures).unwrap());
    let url = url::Url::parse("http://navidrome.local:4533/").unwrap();
    let check = crate::JellyfinCheck::new(vec![url.clone()], transport);
    let user = check
        .check(
            "anything-the-device-claims",
            "subsonic1:u=listener&t=26719a1196d2a940705a59634eb18eab&s=c19b2d",
        )
        .await
        .unwrap();
    assert_eq!(user.user_name, "listener");
    assert_eq!(
        user.user_id,
        format!(
            "subsonic:{}:listener",
            encore_sources::subsonic::server_id_for(&url)
        )
    );

    // An API key is named by the server's tokenInfo, never by the name saved beside it
    // (security review, 27 November 2026).
    let user = check
        .check("x", "subsonic1:u=someone-else&k=fixture-api-key-0001")
        .await
        .unwrap();
    assert_eq!(user.user_name, "listener");
}

/// ADR core-0022: an Emby sign-in. The trusted address says it is Emby; Emby has no
/// `/Users/Me`, so the token's user is the one Emby records for the companion's own
/// session, made by the check itself. The user comes from Emby, never from the device.
#[tokio::test]
async fn an_emby_sign_in_is_checked_with_the_trusted_emby() {
    use crate::auth::MediaCheck;
    let fixtures = std::fs::read_to_string(concat!(
        env!("CARGO_MANIFEST_DIR"),
        "/../tools/fixtures/emby/server.json"
    ))
    .unwrap();
    let transport = Arc::new(encore_sources::FixtureTransport::from_json(&fixtures).unwrap());
    let urls = jellyfin_urls("http://emby.local:8096").unwrap();
    let check = JellyfinCheck::new(urls.clone(), transport.clone()).with_device_id("encore-server");
    let server = "0b1c2d3e4f5a46b7a8c9d0e1f2a3b4c5";
    assert_eq!(
        check.check(server, "invented-emby-token").await,
        Ok(CheckedUser {
            user_id: "5e6f7a8b9c0d41e2b3c4d5e6f7a8b9c0".into(),
            user_name: "listener".into(),
        })
    );
    let sent = transport.sent();
    let paths: Vec<&str> = sent.iter().map(|r| r.url.path()).collect();
    assert_eq!(
        paths,
        [
            "/System/Info/Public",
            "/emby/Sessions",
            "/emby/Users/5e6f7a8b9c0d41e2b3c4d5e6f7a8b9c0"
        ]
    );
    // Asked as Emby asks: its own header, the companion's own device name.
    let auth = sent[1]
        .headers
        .iter()
        .find(|(k, _)| k == "X-Emby-Authorization")
        .map(|(_, v)| v.clone())
        .unwrap();
    assert!(auth.contains("DeviceId=\"encore-server\""), "{auth}");
    assert!(auth.contains("Client=\"Encore%20companion\""), "{auth}");
    // Another server's ID is not this one.
    assert_eq!(
        check.check("someone-elses-server", "t").await,
        Err(CheckError::UnknownServer)
    );

    // An ended token: Emby refuses it.
    let info = json!({"ServerName": "Den", "Version": "4.10.2.0", "Id": server});
    let ex = |path: &str, status: u16, body: Value| encore_sources::FixtureExchange {
        origin: None,
        method: "GET".into(),
        path: path.into(),
        query: Default::default(),
        status,
        body: Some(body),
        body_text: None,
        body_hex: None,
        error: None,
        date: None,
    };
    let refused = encore_sources::FixtureTransport::new(vec![
        ex("/System/Info/Public", 200, info.clone()),
        ex("/emby/Sessions", 401, json!({})),
    ]);
    let check = JellyfinCheck::new(urls.clone(), Arc::new(refused)).with_device_id("encore-server");
    assert_eq!(check.check(server, "t").await, Err(CheckError::Rejected));

    // A user record from another server than the one claimed is refused.
    let other = encore_sources::FixtureTransport::new(vec![
        ex("/System/Info/Public", 200, info),
        ex(
            "/emby/Sessions",
            200,
            json!([{"UserId": "u1", "DeviceId": "encore-server", "Client": "Encore companion"}]),
        ),
        ex(
            "/emby/Users/u1",
            200,
            json!({"Id": "u1", "Name": "Sam", "ServerId": "another-server"}),
        ),
    ]);
    let check = JellyfinCheck::new(urls, Arc::new(other)).with_device_id("encore-server");
    assert_eq!(check.check(server, "t").await, Err(CheckError::Rejected));

    // Security review, 27 November 2026: a token Emby ties to no user (an API key) makes
    // a session with no user. A real check uses a fresh device ID, so the session another
    // sign-in left under the old fixed ID is never taken for this token's owner.
    let leftover = encore_sources::FixtureTransport::new(vec![
        ex(
            "/System/Info/Public",
            200,
            json!({"ServerName": "Den", "Version": "4.10.2.0", "Id": server}),
        ),
        ex(
            "/emby/Sessions",
            200,
            json!([
                {"UserId": "u1", "DeviceId": "encore-server", "Client": "Encore companion"},
                {"DeviceId": "encore-check-unbound", "Client": "Encore companion"}
            ]),
        ),
        ex(
            "/emby/Users/u1",
            200,
            json!({"Id": "u1", "Name": "Sam", "ServerId": server}),
        ),
    ]);
    let check = JellyfinCheck::new(
        jellyfin_urls("http://emby.local:8096").unwrap(),
        Arc::new(leftover),
    );
    assert!(check.check(server, "an-api-key").await.is_err());
}

/// ADR core-0022 on a real Emby (CI's `emby` job): the check names each token's own user,
/// the administrator's too (whose `/Sessions` lists everyone), two checks at once each get
/// their own, and a signed-out token is refused.
#[tokio::test]
#[ignore = "needs an Emby: EMBY_URL, EMBY_USER, EMBY_PASSWORD, EMBY_ADMIN_PASSWORD"]
async fn emby_check_over_http() {
    use encore_sources::jellyfin::{DeviceInfo, Flavor, JellyfinClient};
    let env = |k: &str| std::env::var(k).unwrap_or_else(|_| panic!("set {k}"));
    let url = url::Url::parse(&env("EMBY_URL")).unwrap();
    let transport: Arc<dyn encore_sources::Transport> =
        Arc::new(encore_sources::http::HttpTransport::new(None, Duration::from_secs(10)).unwrap());
    let phone = |id: &str| {
        JellyfinClient::new(
            transport.clone(),
            url.clone(),
            DeviceInfo {
                client: "Encore".into(),
                device_name: "Phone".into(),
                device_id: id.into(),
                version: "0.1.0".into(),
            },
            Duration::from_secs(10),
        )
    };
    let info = phone("p1").public_info().await.unwrap();
    assert_eq!(info.flavor, Flavor::Emby);
    let listener = phone("p1")
        .with_flavor(Flavor::Emby)
        .sign_in(&env("EMBY_USER"), &env("EMBY_PASSWORD"))
        .await
        .unwrap();
    let admin = phone("p2")
        .with_flavor(Flavor::Emby)
        .sign_in("admin", &env("EMBY_ADMIN_PASSWORD"))
        .await
        .unwrap();
    let check = JellyfinCheck::new(vec![url.clone()], transport.clone());
    let who = |s: &encore_sources::jellyfin::Session| CheckedUser {
        user_id: s.user_id.clone(),
        user_name: s.user_name.clone(),
    };
    assert_eq!(
        check.check(&info.server_id, &listener.token).await,
        Ok(who(&listener))
    );
    assert_eq!(
        check.check(&info.server_id, &admin.token).await,
        Ok(who(&admin))
    );
    let (a, b) = tokio::join!(
        check.check(&info.server_id, &admin.token),
        check.check(&info.server_id, &listener.token)
    );
    assert_eq!((a, b), (Ok(who(&admin)), Ok(who(&listener))));
    assert_eq!(
        check.check("not-this-server", &listener.token).await,
        Err(CheckError::UnknownServer)
    );
    phone("p1")
        .with_flavor(Flavor::Emby)
        .signed_in(listener.token.clone(), listener.user_id.clone())
        .sign_out()
        .await
        .unwrap();
    assert_eq!(
        check.check(&info.server_id, &listener.token).await,
        Err(CheckError::Rejected)
    );
    println!("the companion named both Emby users from their own tokens");
}

/// ADR core-0023, point 10: a Plex sign-in is checked on the trusted Plex server it was
/// issued for, the account is named by that server and plex.tv's account number (the
/// token's hash when plex.tv doesn't know the token), and a server that would let
/// anyone in is never trusted to vouch for a token.
#[tokio::test]
async fn a_plex_sign_in_is_checked_on_its_trusted_server_and_never_on_an_open_one() {
    use crate::auth::MediaCheck;
    use encore_sources::{FixtureExchange, FixtureTransport};
    let x = |path: &str, status: u16, body: Option<serde_json::Value>| FixtureExchange {
        origin: None,
        method: "GET".into(),
        path: path.into(),
        query: Default::default(),
        status,
        body,
        body_text: None,
        body_hex: None,
        error: None,
        date: None,
    };
    let identity = || {
        x(
            "/identity",
            200,
            Some(
                json!({"MediaContainer": {"machineIdentifier": "fixture-machine-0001", "claimed": true}}),
            ),
        )
    };
    let token = "plex1:t=fixture-server-token&m=fixture-machine-0001";
    let url = url::Url::parse("http://192.168.7.20:32400/").unwrap();
    // Replayed in order: the made-up token is refused, then the device's is taken.
    let t = Arc::new(FixtureTransport::new(vec![
        identity(),
        x("/library/sections", 401, None),
        x(
            "/library/sections",
            200,
            Some(json!({"MediaContainer": {"size": 0}})),
        ),
        x(
            "/api/v2/user",
            200,
            Some(json!({"id": 4242, "uuid": "fixture-uuid", "username": "fixture-listener"})),
        ),
    ]));
    let check = crate::JellyfinCheck::new(vec![url.clone()], t.clone());
    let user = check.check("fixture-machine-0001", token).await.unwrap();
    assert!(user.user_id.starts_with("plex:"), "{user:?}");
    assert_eq!(user.user_id.len(), "plex:".len() + 32 + 1 + 32);
    assert!(!user.user_id.contains("fixture-server-token"));
    assert_eq!(user.user_name, "fixture-listener");
    // The account names the profile: another device's token for the same account is
    // the same companion user.
    let other = "plex1:t=fixture-other-device-token&m=fixture-machine-0001";
    let t2 = Arc::new(FixtureTransport::new(vec![
        identity(),
        x("/library/sections", 401, None),
        x(
            "/library/sections",
            200,
            Some(json!({"MediaContainer": {"size": 0}})),
        ),
        x(
            "/api/v2/user",
            200,
            Some(json!({"id": 4242, "username": "fixture-listener"})),
        ),
    ]));
    let again = crate::JellyfinCheck::new(vec![url.clone()], t2.clone())
        .check("fixture-machine-0001", other)
        .await
        .unwrap();
    assert_eq!(again.user_id, user.user_id);
    let sent2 = t2.sent();
    let asked = sent2
        .iter()
        .find(|r| r.url.path() == "/api/v2/user")
        .cloned()
        .expect("plex.tv was asked");
    assert_eq!(asked.url.host_str(), Some("plex.tv"));
    assert_eq!(
        asked
            .headers
            .iter()
            .find(|(k, _)| k == "X-Plex-Token")
            .map(|(_, v)| v.as_str()),
        Some("fixture-other-device-token")
    );
    // plex.tv doesn't know the token: named by its hash. Out of reach: try later.
    for (status, expect_ok) in [(401u16, true), (503, false)] {
        let t3 = Arc::new(FixtureTransport::new(vec![
            identity(),
            x("/library/sections", 401, None),
            x(
                "/library/sections",
                200,
                Some(json!({"MediaContainer": {"size": 0}})),
            ),
            x("/api/v2/user", status, None),
        ]));
        let got = crate::JellyfinCheck::new(vec![url.clone()], t3)
            .check("fixture-machine-0001", token)
            .await;
        if expect_ok {
            let u = got.unwrap();
            assert_ne!(u.user_id, user.user_id);
            assert_eq!(u.user_name, "Plex");
        } else {
            assert!(matches!(got, Err(CheckError::Unreachable(_))), "{got:?}");
        }
    }
    let probe = &t.sent()[1];
    let sent_token = probe
        .headers
        .iter()
        .find(|(k, _)| k == "X-Plex-Token")
        .map(|(_, v)| v.clone())
        .unwrap();
    assert_ne!(
        sent_token, "fixture-server-token",
        "the first try is a made-up token"
    );

    // A token issued for another server, or a device naming another server: no match.
    let t = Arc::new(FixtureTransport::new(vec![identity()]));
    let check = crate::JellyfinCheck::new(vec![url.clone()], t);
    assert_eq!(
        check.check("someone-elses-server", token).await,
        Err(CheckError::UnknownServer)
    );

    // A server that takes any token can't vouch for this one.
    let t = Arc::new(FixtureTransport::new(vec![
        identity(),
        x(
            "/library/sections",
            200,
            Some(json!({"MediaContainer": {"size": 0}})),
        ),
    ]));
    let check = crate::JellyfinCheck::new(vec![url], t);
    assert_eq!(
        check.check("fixture-machine-0001", token).await,
        Err(CheckError::Unverifiable)
    );
}

/// The web and TV players (ADR web-0001) are players too: what one of them says about
/// the profile's choices counts for nothing, and a phone's word counts as for a Roku.
#[tokio::test]
async fn web_and_tv_players_make_no_choices() {
    let (app, state) = server();
    let now = now_ms();
    let choices = |id: &str| {
        json!({ "events": [{ "id": id, "kind": "listeningChoices",
            "hlc": format!("{:013}-00000", now - 3_600_000), "version": 0,
            "created_utc_ms": now - 3_600_000,
            "payload": { "learning": true, "private": false, "sync": true,
                "hideExplicit": false } }] })
    };
    let mut tokens = Vec::new();
    for platform in ["web", "webos", "tizen"] {
        let body = json!({ "server_id": "srv", "media_token": "good-sam", "device_id": platform,
            "device_name": platform, "platform": platform });
        let (s, v) = call(&app, "POST", "/auth/exchange", None, Some(body)).await;
        assert_eq!(s, StatusCode::OK, "{v}");
        let token = v["access_token"].as_str().unwrap().to_owned();
        let said = Some(choices(platform));
        let (s, _) = call(&app, "POST", "/sync/push", Some(&token), said).await;
        assert_eq!(s, StatusCode::FORBIDDEN, "a player can't push events");
        // What a player pushed before it was refused is still in the log, and still
        // counts for nothing.
        let player = state.db.authed(&token, now_ms()).unwrap().unwrap();
        let events: Vec<Event> =
            serde_json::from_value(choices(platform)["events"].clone()).unwrap();
        state.db.push(&player, &events, now).unwrap();
        tokens.push(token);
    }
    for token in &tokens {
        let (_, v) = call(&app, "GET", "/tv/mixes", Some(token), None).await;
        assert_eq!(v["state"], "waiting", "{v}");
    }
    let phone = sign_in(&app, "good-sam", "phone").await["access_token"]
        .as_str()
        .unwrap()
        .to_owned();
    call(&app, "POST", "/sync/push", Some(&phone), Some(choices("p"))).await;
    let play = json!({ "plays": [{ "id": "w-1", "itemId": "item1", "title": "Song 0",
        "artist": "Artist 0", "durationMs": 200000, "startedS": (now - 60_000) / 1000,
        "listenedMs": 200000, "endReason": "finished" }] });
    let (_, v) = call(&app, "POST", "/tv/plays", Some(&tokens[0]), Some(play)).await;
    assert_eq!(
        v,
        json!({ "accepted": ["w-1"], "stored": 1, "state": "ok" })
    );
}

/// The platforms a player on its own signs in as.
const PLAYERS: [&str; 4] = ["roku", "web", "webos", "tizen"];

/// Signs a player of `platform` in as `user`: its access token and its device ID.
async fn sign_in_player(app: &Router, user: &str, platform: &str) -> (String, String) {
    let body = json!({ "server_id": "srv", "media_token": user, "device_id": platform,
        "device_name": platform, "platform": platform });
    let (s, v) = call(app, "POST", "/auth/exchange", None, Some(body)).await;
    assert_eq!(s, StatusCode::OK, "{v}");
    let text = |k: &str| v[k].as_str().unwrap().to_owned();
    (text("access_token"), text("device_id"))
}

/// One event pushed by a phone, now.
async fn tell(app: &Router, token: &str, id: &str, kind: &str, at: i64, payload: Value) {
    let events = json!({ "events": [{ "id": id, "kind": kind,
        "hlc": format!("{at:013}-00000"), "version": 0, "created_utc_ms": at,
        "payload": payload }] });
    let (s, v) = call(app, "POST", "/sync/push", Some(token), Some(events)).await;
    assert_eq!(s, StatusCode::OK, "{v}");
}

fn listening(learning: bool, private: bool, hide_explicit: bool) -> Value {
    json!({ "learning": learning, "private": private, "sync": true,
        "hideExplicit": hide_explicit })
}

/// The song list of the recap test: each song's item on the media server is `item-<key>`,
/// except that song k01-0 has none there, and k00-0 is explicit.
fn recap_catalog() -> Value {
    let mut list = catalog_json(4);
    for song in list["songs"].as_array_mut().unwrap() {
        let key = song["key"].as_str().unwrap().to_owned();
        song["explicit"] = json!(key == "k00-0");
        song["items"] = if key == "k01-0" {
            json!({ "another-server": "elsewhere" })
        } else {
            json!({ "srv": format!("item-{key}") })
        };
    }
    list
}

/// 400 finished plays from `from` on, an hour apart: k00-0 the most, then k00-1, then
/// k01-0, so Artist 0 and Album 0 lead.
fn recap_plays(from: i64) -> Value {
    let events: Vec<Value> = (0..400)
        .map(|i| {
            let (a, t) = match i {
                0..100 => (0, 0),
                100..170 => (0, 1),
                170..220 => (1, 0),
                220..260 => (0, 2),
                260..290 => (2, 0),
                _ => (i % 4, 3 + i % 3),
            };
            let mut e = play_event(i, &format!("k{a:02}-{t}"), from + i as i64 * 3_600_000);
            let p = &mut e["payload"];
            p["title"] = json!(format!("Song {t} of {a}"));
            p["artist"] = json!(format!("Artist {a}"));
            p["album"] = json!(format!("Album {a}"));
            p["durationMs"] = json!(200_000);
            p["endReason"] = json!("finished");
            e
        })
        .collect();
    json!({ "events": events })
}

/// ADR web-0002: what a player on its own reads of the year recap. Only a kept year, cut
/// to what its screens draw, as the media server's items, under the profile's choices,
/// and never another profile's.
#[tokio::test]
async fn players_read_their_own_kept_recaps_under_the_profiles_choices() {
    let (app, state) = server();
    let signed = sign_in(&app, "good-sam", "phone").await;
    let phone = signed["access_token"].as_str().unwrap().to_owned();
    let profile = state
        .db
        .profile_of_device(signed["device_id"].as_str().unwrap())
        .unwrap()
        .unwrap();
    let mut players = Vec::new();
    for platform in PLAYERS {
        players.push(sign_in_player(&app, "good-sam", platform).await);
    }
    let tv = players[0].0.clone();
    let now = now_ms();
    let years = async |token: &str| {
        let (s, v) = call(&app, "GET", "/tv/recap", Some(token), None).await;
        assert_eq!(s, StatusCode::OK, "{v}");
        v
    };
    let year = async |token: &str, y: i32| {
        let (s, v) = call(&app, "GET", &format!("/tv/recap/{y}"), Some(token), None).await;
        assert_eq!(s, StatusCode::OK, "{v}");
        v
    };
    let nothing = |why: &str| json!({ "state": why, "years": [] });

    // No sign-in, or a made-up one.
    for path in ["/tv/recap", "/tv/recap/2025"] {
        for token in [None, Some("eat_made-up")] {
            let (s, _) = call(&app, "GET", path, token, None).await;
            assert_eq!(s, StatusCode::UNAUTHORIZED, "{path}");
        }
    }
    // No device has told the choices.
    assert_eq!(years(&tv).await, nothing("waiting"));
    assert_eq!(year(&tv, 2025).await, json!({ "state": "waiting" }));
    let said = listening(true, false, false);
    tell(
        &app,
        &phone,
        "c1",
        "listeningChoices",
        now - 3_600_000,
        said,
    )
    .await;
    // No song list with the media server's items.
    assert_eq!(years(&tv).await, nothing("noList"));
    let (s, v) = call(&app, "PUT", "/catalog", Some(&phone), Some(recap_catalog())).await;
    assert_eq!(s, StatusCode::OK, "{v}");
    // 1 June 2025.
    let june = 1_748_736_000_000_i64;
    let plays = Some(recap_plays(june));
    let (s, v) = call(&app, "POST", "/sync/push", Some(&phone), plays).await;
    assert_eq!(s, StatusCode::OK, "{v}");
    // No app has sent a recap context, and nothing is built for a player.
    assert_eq!(years(&tv).await, nothing("ok"));
    assert_eq!(year(&tv, 2025).await, json!({ "state": "none" }));
    let context = json!({ "profileId": "p1", "packs": ["editorial"], "southern": false,
        "utcOffsetMinutes": 0 });
    let (s, _) = call(&app, "PUT", "/recap/context", Some(&phone), Some(context)).await;
    assert_eq!(s, StatusCode::NO_CONTENT);
    assert_eq!(years(&tv).await, nothing("ok"));
    assert_eq!(year(&tv, 2025).await, json!({ "state": "none" }));
    assert!(state.db.recaps(profile).unwrap().is_empty());

    // The server's own job keeps the year so far; every player may read it.
    let december = encore_core::recap_input::utc_ms_of_day(2025, 12, 2);
    crate::recap::build_and_keep(&state, profile, 2025, december)
        .await
        .unwrap();
    for (token, _) in &players {
        assert_eq!(
            years(token).await,
            json!({ "state": "ok", "years": [2025] })
        );
        let v = year(token, 2025).await;
        assert_eq!(v["state"], "ok", "{v}");
        let r = &v["recap"];
        assert_eq!(r["year"], 2025, "{v}");
        assert_eq!(r["kind"], "full", "{v}");
        assert_eq!(r["soFar"], true, "{v}");
        assert_eq!(r["artist"]["name"], "Artist 0", "{v}");
        assert_eq!(r["artist"]["item"], "item-k00-0", "{v}");
        assert_eq!(r["artist"]["song"], "item-k00-0", "{v}");
        assert!(r["artist"]["seconds"].as_u64().unwrap() >= 6, "{v}");
        assert_eq!(r["album"]["name"], "Album 0", "{v}");
        assert_eq!(r["album"]["item"], "item-k00-0", "{v}");
        assert_eq!(r["album"]["song"], "item-k00-0", "{v}");
        assert_eq!(r["songs"]["top"][0]["item"], "item-k00-0", "{v}");
        assert_eq!(r["songs"]["top"][0]["plays"], 100, "{v}");
        assert_eq!(r["songs"]["top"][1]["item"], "item-k00-1", "{v}");
        // The third song has no item on this media server: it is left out.
        assert_eq!(r["songs"]["top"][2]["item"], "item-k00-2", "{v}");
        assert_eq!(r["songs"]["top"].as_array().unwrap().len(), 4, "{v}");
        assert!(r["time"]["minutes"].as_u64().unwrap() > 1000, "{v}");
        let playlist = r["playlist"]["items"].as_array().unwrap();
        assert!(playlist.len() > 3, "{v}");
        for item in playlist {
            assert!(item.as_str().unwrap().starts_with("item-k"), "{v}");
            assert_ne!(item, "item-k01-0", "{v}");
        }
        // Nothing but what the screens draw.
        let mut parts: Vec<&str> = r.as_object().unwrap().keys().map(String::as_str).collect();
        parts.sort_unstable();
        let known = [
            "album",
            "artist",
            "colours",
            "countedThroughUtcMs",
            "kind",
            "playlist",
            "since",
            "soFar",
            "songs",
            "time",
            "year",
        ];
        assert!(parts.iter().all(|p| known.contains(p)), "{parts:?}");
        let all = v.to_string();
        for hidden in [
            "household",
            "detail",
            "songKey",
            "elsewhere",
            "logHash",
            "beats",
        ] {
            assert!(!all.contains(hidden), "{hidden}: {all}");
        }
    }
    let (s, _) = call(&app, "GET", "/tv/recap/1999", Some(&tv), None).await;
    assert_eq!(s, StatusCode::BAD_REQUEST);
    assert_eq!(year(&tv, 2024).await, json!({ "state": "none" }));

    // Another profile of the same server sees none of it, whatever its own choices say.
    let (other, _) = sign_in_player(&app, "good-alex", "web").await;
    assert_eq!(years(&other).await, nothing("waiting"));
    let alex = sign_in(&app, "good-alex", "tablet").await["access_token"]
        .as_str()
        .unwrap()
        .to_owned();
    let said = listening(true, false, false);
    tell(&app, &alex, "a1", "listeningChoices", now - 3_000_000, said).await;
    let (s, v) = call(&app, "PUT", "/catalog", Some(&alex), Some(recap_catalog())).await;
    assert_eq!(s, StatusCode::OK, "{v}");
    assert_eq!(years(&other).await, nothing("ok"));
    assert_eq!(year(&other, 2025).await, json!({ "state": "none" }));

    // The listening choices come first, as for the mixes.
    for (id, said, why) in [
        ("c2", listening(false, false, false), "learningOff"),
        ("c3", listening(true, true, false), "private"),
    ] {
        tell(&app, &phone, id, "listeningChoices", now_ms() - 1000, said).await;
        assert_eq!(years(&tv).await, nothing(why));
        assert_eq!(year(&tv, 2025).await, json!({ "state": why }));
    }
    // Explicit songs hidden: the explicit one is gone from every screen.
    let said = listening(true, false, true);
    tell(&app, &phone, "c4", "listeningChoices", now_ms(), said).await;
    let v = year(&tv, 2025).await;
    assert!(!v.to_string().contains("item-k00-0\""), "{v}");
    assert_eq!(v["recap"]["songs"]["top"][0]["item"], "item-k00-1", "{v}");
    assert_eq!(v["recap"]["artist"]["item"], "item-k00-1", "{v}");
    assert_eq!(v["recap"]["artist"]["song"], "item-k00-1", "{v}");
    let said = listening(true, false, false);
    tell(&app, &phone, "c5", "listeningChoices", now_ms(), said).await;

    // An older year that is locked, then listening history cleared: the locked year
    // stays, the one that isn't waits for its next build.
    let held = state.db.recap(profile, 2025).unwrap().unwrap();
    state
        .db
        .put_recap(profile, 2024, &held.document, true, december, 0)
        .unwrap();
    assert_eq!(
        years(&tv).await,
        json!({ "state": "ok", "years": [2025, 2024] })
    );
    let cleared = json!({ "beforeUtcMs": now_ms() });
    tell(&app, &phone, "x1", "clearHistory", now_ms(), cleared).await;
    assert_eq!(years(&tv).await, json!({ "state": "ok", "years": [2024] }));
    assert_eq!(year(&tv, 2025).await, json!({ "state": "none" }));
    assert_eq!(year(&tv, 2024).await["state"], "ok");

    // Recap off: nothing. On again: back.
    let off = json!({ "name": "recap", "value": { "enabled": false } });
    tell(&app, &phone, "r1", "profileChoice", now_ms(), off).await;
    assert_eq!(years(&tv).await, nothing("recapOff"));
    assert_eq!(year(&tv, 2024).await, json!({ "state": "recapOff" }));
    let on = json!({ "name": "recap", "value": { "enabled": true } });
    tell(&app, &phone, "r2", "profileChoice", now_ms() + 1, on).await;
    assert_eq!(years(&tv).await, json!({ "state": "ok", "years": [2024] }));
    // Deleted: gone.
    let delete = json!({ "throughYear": 2024 });
    tell(&app, &phone, "d1", "recapDelete", now_ms(), delete).await;
    assert_eq!(years(&tv).await, nothing("ok"));
    assert_eq!(year(&tv, 2024).await, json!({ "state": "none" }));

    // A player signed out from the phone reads nothing more.
    for (token, id) in &players {
        let path = format!("/devices/{id}");
        let (s, _) = call(&app, "DELETE", &path, Some(&phone), None).await;
        assert_eq!(s, StatusCode::NO_CONTENT);
        for path in ["/tv/recap", "/tv/recap/2025"] {
            let (s, _) = call(&app, "GET", path, Some(token), None).await;
            assert_eq!(s, StatusCode::UNAUTHORIZED, "{path}");
        }
    }
}

/// ADR web-0002: another web origin reaches the player's recap routes, and none of the
/// apps' own.
#[tokio::test]
async fn another_origin_reaches_only_the_players_recap_routes() {
    let (app, _) = server();
    let from = "https://player.example";
    let app = with_web_player(app, None, player_origins(from).unwrap());
    let ask = async |path: &str| {
        let req = Request::builder()
            .method("OPTIONS")
            .uri(path)
            .header("Origin", from)
            .body(Body::empty())
            .unwrap();
        let reply = app.clone().oneshot(req).await.unwrap();
        reply.headers().contains_key("access-control-allow-origin")
    };
    for path in ["/tv/recap", "/tv/recap/2025", "/tv/mixes"] {
        assert!(ask(path).await, "{path}");
    }
    for path in [
        "/recap",
        "/recap/2025",
        "/recap/context",
        "/tv/recap/2025/more",
        "/catalog",
    ] {
        assert!(!ask(path).await, "{path}");
    }
}

/// A TV on its own (ADR android-0014): nothing is recorded until a phone has told the
/// profile's choices, a play is stored once as a phone would write it, the choices are
/// followed, mixes come as the media server's items, and the TV can remove itself.
#[tokio::test]
async fn a_tv_records_plays_and_shows_mixes_under_the_profiles_choices() {
    let (app, _) = server();
    let phone = sign_in(&app, "good-sam", "phone").await["access_token"]
        .as_str()
        .unwrap()
        .to_owned();
    let tv_sign_in = json!({ "server_id": "srv", "media_token": "good-sam", "device_id": "tv",
        "device_name": "TV", "platform": "roku" });
    let (s, signed) = call(&app, "POST", "/auth/exchange", None, Some(tv_sign_in)).await;
    assert_eq!(s, StatusCode::OK, "{signed}");
    let tv = signed["access_token"].as_str().unwrap().to_owned();
    let now = now_ms();
    let play = |id: &str, at: i64| {
        json!({ "plays": [{ "id": id, "itemId": "item1", "title": "Song 0", "artist": "Artist 0",
            "durationMs": 200000, "startedS": at / 1000, "listenedMs": 200000,
            "endReason": "finished", "startedFrom": "album", "chosenBy": "user" }] })
    };
    // No device has told the choices: the play is kept on the TV.
    let early = Some(play("a", now - 60_000));
    let (s, v) = call(&app, "POST", "/tv/plays", Some(&tv), early).await;
    assert_eq!(s, StatusCode::OK, "{v}");
    assert_eq!(
        v,
        json!({ "accepted": [], "stored": 0, "state": "waiting" })
    );
    let (_, v) = call(&app, "GET", "/tv/mixes", Some(&tv), None).await;
    assert_eq!(v["state"], "waiting");

    let choices = |id: &str, learning: bool, at: i64| {
        json!({ "events": [{ "id": id, "kind": "listeningChoices",
            "hlc": format!("{at:013}-00000"), "version": 0, "created_utc_ms": at,
            "payload": { "learning": learning, "private": false, "sync": true,
                "hideExplicit": false } }] })
    };
    let on = Some(choices("c1", true, now - 3_600_000));
    call(&app, "POST", "/sync/push", Some(&phone), on).await;
    for _ in 0..2 {
        let again = Some(play("a", now - 60_000));
        let (_, v) = call(&app, "POST", "/tv/plays", Some(&tv), again).await;
        assert_eq!(v["accepted"], json!(["a"]), "{v}");
    }
    let (_, pulled) = call(&app, "GET", "/sync/pull?cursor=0", Some(&phone), None).await;
    let plays: Vec<&Value> = pulled["events"]
        .as_array()
        .unwrap()
        .iter()
        .filter(|e| e["kind"] == "play")
        .collect();
    assert_eq!(plays.len(), 1, "{pulled}");
    let p = &plays[0]["payload"];
    assert_eq!(p["signal"], "finished");
    assert_eq!(p["sourceItemId"], "item1");
    let key = encore_sources::song_key::song_key(None, "Artist 0", "Song 0", 200_000);
    assert_eq!(p["songKey"], key.as_str());

    // The song list with the server's items: the mixes come as those.
    let mut list = catalog_json(12);
    for (i, song) in list["songs"].as_array_mut().unwrap().iter_mut().enumerate() {
        song["items"] = json!({ "srv": format!("item{i}") });
    }
    let (s, v) = call(&app, "PUT", "/catalog", Some(&phone), Some(list)).await;
    assert_eq!(s, StatusCode::OK, "{v}");
    let (s, v) = call(&app, "GET", "/tv/mixes?utcOffsetMinutes=0", Some(&tv), None).await;
    assert_eq!(s, StatusCode::OK, "{v}");
    assert_eq!(v["state"], "ok", "{v}");
    for mix in v["mixes"].as_array().unwrap() {
        for item in mix["items"].as_array().unwrap() {
            assert!(item.as_str().unwrap().starts_with("item"));
        }
    }

    // A phone hides one mix of the day and pins another with its songs: the TV follows.
    let ids = |v: &Value| -> Vec<String> {
        let mixes = v["mixes"].as_array().unwrap();
        mixes
            .iter()
            .map(|m| m["id"].as_str().unwrap().to_owned())
            .collect()
    };
    let shown = ids(&v);
    let word = |id: &str, kind: &str, at: i64, payload: Value| {
        json!({ "events": [{ "id": id, "kind": kind, "hlc": format!("{at:013}-00000"),
            "version": 0, "created_utc_ms": at, "payload": payload }] })
    };
    let pin = json!({ "mixId": "mood-calm", "pinned": true, "mix": { "id": "mood-calm",
        "slot": "mood", "title": "Calm", "subtitle": "Artist 0", "moment": null,
        "songs": [{ "songKey": "k00-1", "exploration": false, "reasons": [] }] } });
    let pinned = Some(word("m1", "mixPin", now - 40_000, pin));
    call(&app, "POST", "/sync/push", Some(&phone), pinned).await;
    let hide = json!({ "mixId": shown[0], "hidden": true });
    let hidden = Some(word("m2", "mixHide", now - 39_000, hide));
    call(&app, "POST", "/sync/push", Some(&phone), hidden).await;
    let (_, v) = call(&app, "GET", "/tv/mixes?utcOffsetMinutes=0", Some(&tv), None).await;
    let after_words = ids(&v);
    assert_eq!(after_words[0], "mood-calm", "{v}");
    assert_eq!(v["mixes"][0]["items"], json!(["item1"]));
    assert_eq!(after_words[1..], shown[1..], "{v}");
    // Made for you off: the pins stay.
    let off_choice = json!({ "name": "mixes", "value": { "enabled": false, "refreshHour": 6 } });
    let made_off = Some(word("m3", "profileChoice", now - 38_000, off_choice));
    call(&app, "POST", "/sync/push", Some(&phone), made_off).await;
    let (_, v) = call(&app, "GET", "/tv/mixes", Some(&tv), None).await;
    assert_eq!(ids(&v), ["mood-calm"], "{v}");

    // Learn from my listening off: nothing more is recorded or shown.
    let off = Some(choices("c2", false, now - 30_000));
    call(&app, "POST", "/sync/push", Some(&phone), off).await;
    let after = Some(play("b", now - 10_000));
    let (_, v) = call(&app, "POST", "/tv/plays", Some(&tv), after).await;
    assert_eq!(
        v,
        json!({ "accepted": ["b"], "stored": 0, "state": "learningOff" })
    );
    let (_, v) = call(&app, "GET", "/tv/mixes", Some(&tv), None).await;
    assert_eq!(v, json!({ "state": "learningOff", "mixes": [] }));

    // Sign out on the TV: gone, and the same TV may sign in again.
    let own = format!(
        "/devices/{}?leave=true",
        signed["device_id"].as_str().unwrap()
    );
    let (s, _) = call(&app, "DELETE", &own, Some(&tv), None).await;
    assert_eq!(s, StatusCode::NO_CONTENT);
    let (s, _) = call(&app, "GET", "/tv/mixes", Some(&tv), None).await;
    assert_eq!(s, StatusCode::UNAUTHORIZED);
    sign_in(&app, "good-sam", "tv").await;
}

// ---- What a player's sign-in opens (ADR server-0003) ----

/// Every route `app` declares, read from its source, so a route added there is walked
/// below without anyone adding it here.
fn declared_routes() -> Vec<String> {
    include_str!("lib.rs")
        .split(".route(")
        .skip(1)
        .map(|after| {
            let after = after
                .trim_start()
                .strip_prefix('"')
                .expect("a route's path");
            after.split('"').next().unwrap().to_owned()
        })
        .collect()
}

/// The routes that ask for no device sign-in: open to anyone, or the status page with its
/// own two locks. A route not named here must ask for one.
const NO_DEVICE_SIGN_IN: [&str; 10] = [
    "/health",
    "/auth/exchange",
    "/auth/refresh",
    "/admin",
    "/admin/app.js",
    "/admin/style.css",
    "/admin/status",
    "/admin/overview",
    "/admin/devices/{id}/sign-out",
    "/admin/devices/{id}/forget",
];

/// Everything else a player's sign-in opens.
const PLAYER_ROUTES: [(&str, &str); 5] = [
    ("POST", "/tv/plays"),
    ("GET", "/tv/mixes"),
    ("GET", "/tv/recap"),
    ("GET", "/tv/recap/{year}"),
    ("DELETE", "/devices/{id}"),
];

const METHODS: [&str; 6] = ["GET", "HEAD", "POST", "PUT", "PATCH", "DELETE"];

/// A new server with one device of `platform`: the router, its access token and its ID.
async fn one_device(platform: &str) -> (Router, String, String) {
    let (app, _) = server();
    let (token, id) = sign_in_player(&app, "good-sam", platform).await;
    (app, token, id)
}

/// Every route, by every method, with an app's sign-in and with each player's.
#[tokio::test]
async fn a_players_sign_in_opens_only_what_a_player_calls() {
    let routes = declared_routes();
    assert!(routes.len() >= 30, "{routes:?}");
    let listed = PLAYER_ROUTES.iter().map(|(_, route)| route);
    for route in listed.chain(NO_DEVICE_SIGN_IN.iter()) {
        assert!(routes.iter().any(|r| r == route), "{route}");
    }
    let path_for = |route: &str, id: &str, method: &str| {
        let path = route.replace("{id}", id).replace("{year}", "2025");
        // The player's Sign out, as the players send it.
        if method == "DELETE" && route == "/devices/{id}" {
            path + "?leave=true"
        } else {
            path
        }
    };
    let mut refused = 0;
    for route in &routes {
        let open = NO_DEVICE_SIGN_IN.contains(&route.as_str());
        for method in METHODS {
            for player in PLAYERS {
                let what = format!("{player}: {method} {route}");
                // Each call on a server of its own: some of them delete things.
                let (app, token, id) = one_device("android").await;
                let path = path_for(route, &id, method);
                let (as_app, body) = call(&app, method, &path, Some(&token), None).await;
                assert_ne!(
                    body["reason"],
                    crate::tv::PLAYERS_ONLY,
                    "an app is never held to the players' list: {what}"
                );
                let (app, token, id) = one_device(player).await;
                let path = path_for(route, &id, method);
                // Without a sign-in first, which changes nothing: it tells whether the
                // route takes this method at all, since a route that asks for a sign-in
                // refuses before it looks at anything else.
                let (nobody, _) = call(&app, method, &path, None, None).await;
                let (as_player, body) = call(&app, method, &path, Some(&token), None).await;
                if open || nobody == StatusCode::METHOD_NOT_ALLOWED {
                    assert_eq!(as_player, as_app, "{what}");
                    continue;
                }
                assert_eq!(nobody, StatusCode::UNAUTHORIZED, "no sign-in: {what}");
                assert_ne!(as_app, StatusCode::UNAUTHORIZED, "{what}");
                assert_ne!(as_app, StatusCode::FORBIDDEN, "{what}");
                if PLAYER_ROUTES.contains(&(method, route.as_str())) {
                    assert_eq!(as_player, as_app, "{what}: {body}");
                } else {
                    assert_eq!(as_player, StatusCode::FORBIDDEN, "{what}");
                    // A HEAD answer has no body to read.
                    if method != "HEAD" {
                        assert_eq!(body["error"], "forbidden", "{what}: {body}");
                        assert_eq!(body["reason"], crate::tv::PLAYERS_ONLY, "{what}");
                    }
                    refused += 1;
                }
            }
        }
    }
    assert!(refused > 100, "{refused}");
}

/// A player signs out itself and nobody else, only the way the players do it; refreshed
/// tokens are held to the same list; and a refused call changes nothing.
#[tokio::test]
async fn a_player_signs_out_only_itself_and_refreshing_changes_nothing() {
    for platform in PLAYERS {
        let (app, state) = server();
        let phone = sign_in(&app, "good-sam", "phone").await;
        let phone_token = phone["access_token"].as_str().unwrap().to_owned();
        let phone_id = phone["device_id"].as_str().unwrap().to_owned();
        let body = json!({ "server_id": "srv", "media_token": "good-sam", "device_id": "tv",
            "device_name": "TV", "platform": platform });
        let (s, signed) = call(&app, "POST", "/auth/exchange", None, Some(body)).await;
        assert_eq!(s, StatusCode::OK, "{signed}");
        let id = signed["device_id"].as_str().unwrap().to_owned();
        let refresh = json!({ "refresh_token": signed["refresh_token"] });
        let (s, renewed) = call(&app, "POST", "/auth/refresh", None, Some(refresh)).await;
        assert_eq!(s, StatusCode::OK, "{renewed}");
        let token = renewed["access_token"].as_str().unwrap().to_owned();

        for (method, path) in [
            ("GET", "/devices".to_owned()),
            ("GET", "/sync/pull?cursor=0".to_owned()),
            ("DELETE", "/profile".to_owned()),
            ("DELETE", format!("/devices/{phone_id}")),
            ("DELETE", format!("/devices/{phone_id}?leave=true")),
            ("DELETE", format!("/devices/{phone_id}?forget=true")),
            ("DELETE", format!("/devices/{id}")),
            ("DELETE", format!("/devices/{id}?leave=false")),
            ("DELETE", format!("/devices/{id}?forget=true")),
            // Renaming, the only change a device can ask for to a device's record.
            ("PATCH", format!("/devices/{id}")),
        ] {
            let renamed = (method == "PATCH").then(|| json!({ "name": "New name" }));
            let (s, v) = call(&app, method, &path, Some(&token), renamed).await;
            assert_eq!(s, StatusCode::FORBIDDEN, "{platform} {method} {path}");
            assert_eq!(v["reason"], crate::tv::PLAYERS_ONLY, "{v}");
        }
        // Nothing changed: both are still signed in, under their own names.
        let (s, v) = call(&app, "GET", "/devices", Some(&phone_token), None).await;
        assert_eq!(s, StatusCode::OK, "{v}");
        let devices = v["devices"].as_array().unwrap();
        assert_eq!(devices.len(), 2, "{v}");
        for d in devices {
            assert_eq!(d["revoked"], false, "{v}");
            assert_ne!(d["name"], "New name", "{v}");
        }
        assert_eq!(state.db.status().unwrap().profiles, 1);

        let own = format!("/devices/{id}?leave=true");
        let (s, _) = call(&app, "DELETE", &own, Some(&token), None).await;
        assert_eq!(s, StatusCode::NO_CONTENT);
        let (s, _) = call(&app, "GET", "/tv/mixes", Some(&token), None).await;
        assert_eq!(s, StatusCode::UNAUTHORIZED);
        let (_, v) = call(&app, "GET", "/devices", Some(&phone_token), None).await;
        assert_eq!(v["devices"].as_array().unwrap().len(), 1, "{v}");
    }
}

/// The platform is the device's own word at sign-in. A player signed in before the rule
/// is held to it at once (its record already says what it is). Only a new sign-in, which
/// needs the media server's sign-in, can say something else (ADR server-0003).
#[tokio::test]
async fn the_limit_follows_what_the_device_last_signed_in_as() {
    let (app, state) = server();
    sign_in(&app, "good-sam", "phone").await;
    let profile = state.db.profile_names().unwrap()[0].0;
    // A record and a token as an older server left them.
    let (_, old) = state
        .db
        .sign_in_device(profile, "old-tv", "TV", "webos", now_ms(), state.ttl())
        .unwrap();
    let (s, _) = call(&app, "GET", "/devices", Some(&old.access), None).await;
    assert_eq!(s, StatusCode::FORBIDDEN);
    let (s, _) = call(&app, "GET", "/tv/mixes", Some(&old.access), None).await;
    assert_eq!(s, StatusCode::OK);

    // The same install signing in as an app: a new pair, and the old one stops.
    let again = sign_in(&app, "good-sam", "old-tv").await;
    let token = again["access_token"].as_str().unwrap().to_owned();
    let (s, _) = call(&app, "GET", "/devices", Some(&token), None).await;
    assert_eq!(s, StatusCode::OK);
    let (s, _) = call(&app, "GET", "/tv/mixes", Some(&old.access), None).await;
    assert_eq!(s, StatusCode::UNAUTHORIZED);
}

/// The live link refuses a player before the socket opens; an app's opens.
#[tokio::test(flavor = "multi_thread", worker_threads = 2)]
async fn a_player_opens_no_live_link() {
    let (app, state) = server();
    let addr = serve(&state).await;
    for platform in PLAYERS {
        let (token, _) = sign_in_player(&app, "good-sam", platform).await;
        match connect(addr, &token).await {
            Err(tungstenite::Error::Http(reply)) => {
                assert_eq!(reply.status().as_u16(), 403, "{platform}");
            }
            other => panic!("{platform}: {other:?}"),
        }
    }
    let phone = sign_in(&app, "good-sam", "phone").await;
    let mut ws = connect(addr, phone["access_token"].as_str().unwrap())
        .await
        .unwrap();
    let welcome = next_of(&mut ws, "welcome", SOON).await.unwrap();
    // No player is on the link.
    assert_eq!(welcome["devices"], json!([]), "{welcome}");
}

/// A playlist edit the device marked (made under Private listening, or with learning off)
/// teaches the server's picks nothing; an unmarked one does.
#[test]
fn a_marked_playlist_edit_teaches_nothing() {
    let add = |id: &str, payload: Value| db::Event {
        id: id.into(),
        device_id: "d".into(),
        kind: "playlistAdd".into(),
        hlc: id.into(),
        version: 0,
        payload,
        created_utc_ms: 1,
    };
    let history = history_from(
        &[
            add("a", json!({ "songKeys": ["kept"] })),
            add("b", json!({ "songKeys": ["private"], "learn": false })),
        ],
        &encore_recs::Catalog::new(Vec::new()),
    );
    assert_eq!(history.added, [("kept".to_owned(), 1)]);
}
