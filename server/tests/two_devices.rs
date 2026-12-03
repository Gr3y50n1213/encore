//! Phase 4's "done when", core part, end to end: two real cores (a phone and a
//! Mac, each with its own data folder) signed in to the recorded Jellyfin, and a
//! real `encore-server` on loopback between them.
//!
//! - A like on the phone shows on the Mac within a second (timed).
//! - An unlike follows, and a play on the phone joins the Mac's history.
//! - Revoking the phone from the Mac signs it out, and its data stays.
//!
//! The media-server check is a stand-in that accepts the recording's token; the
//! real check (`JellyfinCheck`) is tested on Jellyfin's replies in the server's
//! unit tests.

use std::net::SocketAddr;
use std::sync::{Arc, Mutex};
use std::time::{Duration, Instant};

use encore_core::api::{
    CoreConfig, CoreEvent, CoreListener, EncoreCore, EndReason, EventKind, SongSort, SourceToken,
    StartedFrom, SyncState,
};
use encore_server::{AppState, CheckFuture, CheckedUser, Config, DB_FILE, MediaCheck};
use encore_sources::transport::{BoxFuture, Request, Response};
use encore_sources::{FixtureTransport, Transport};

const RECORDED: &str = include_str!("../../tools/fixtures/jellyfin/recorded.json");

/// Accepts any token on any server as one user (the recording's).
#[derive(Debug)]
struct AnyToken;

impl MediaCheck for AnyToken {
    fn check<'a>(&'a self, _server_id: &'a str, _token: &'a str) -> CheckFuture<'a> {
        Box::pin(async {
            Ok(CheckedUser {
                user_id: "recorded-user".into(),
                user_name: "Recorded".into(),
            })
        })
    }
}

/// The companion over real HTTP on loopback; everything else from the recording, except a
/// song's audio (the recording has none): bytes that are not audio, so an analysis ends at once
/// with the song marked unreadable. Audio requests are counted.
#[derive(Debug)]
struct Split {
    companion: SocketAddr,
    http: encore_sources::http::HttpTransport,
    recording: FixtureTransport,
    audio_requests: Arc<std::sync::atomic::AtomicUsize>,
    /// With `Some`, one song serves real audio: the first one asked for, kept here.
    real: Option<Mutex<Option<String>>>,
}

/// A 9.5 s mono WAV at 16 kHz: a tone and a click every half second.
fn tone_wav() -> Vec<u8> {
    let rate = 16_000u32;
    let n = (9.5 * rate as f32) as usize;
    let data: Vec<u8> = (0..n)
        .flat_map(|i| {
            let t = i as f32 / rate as f32;
            let click = if (i % 8_000) < 300 { 0.5 } else { 0.0 };
            let v = 0.2 * (2.0 * std::f32::consts::PI * 440.0 * t).sin() + click;
            ((v.clamp(-1.0, 1.0) * 32_000.0) as i16).to_le_bytes()
        })
        .collect();
    let mut out = Vec::new();
    out.extend_from_slice(b"RIFF");
    out.extend_from_slice(&(36 + data.len() as u32).to_le_bytes());
    out.extend_from_slice(b"WAVEfmt ");
    out.extend_from_slice(&16u32.to_le_bytes());
    out.extend_from_slice(&1u16.to_le_bytes());
    out.extend_from_slice(&1u16.to_le_bytes());
    out.extend_from_slice(&rate.to_le_bytes());
    out.extend_from_slice(&(rate * 2).to_le_bytes());
    out.extend_from_slice(&2u16.to_le_bytes());
    out.extend_from_slice(&16u16.to_le_bytes());
    out.extend_from_slice(b"data");
    out.extend_from_slice(&(data.len() as u32).to_le_bytes());
    out.extend_from_slice(&data);
    out
}

impl Transport for Split {
    fn send(&self, req: Request) -> BoxFuture<'_, encore_sources::Result<Response>> {
        let to_companion = req.url.port() == Some(self.companion.port())
            && req.url.host_str() == Some("127.0.0.1");
        let audio = req.url.path().starts_with("/Audio/") && req.url.path().ends_with("/stream");
        if to_companion {
            self.http.send(req)
        } else if audio {
            self.audio_requests
                .fetch_add(1, std::sync::atomic::Ordering::SeqCst);
            let real = self.real.as_ref().is_some_and(|chosen| {
                let path = req.url.path().to_owned();
                *chosen.lock().unwrap().get_or_insert_with(|| path.clone()) == path
            });
            Box::pin(async move {
                Ok(Response {
                    // The whole file whatever range is asked, as some servers answer.
                    status: 200,
                    body: if real { tone_wav() } else { vec![0x42; 3_000] },
                    server_date_utc_ms: None,
                    content_range_total: None,
                    retry_after_s: None,
                })
            })
        } else {
            self.recording.send(req)
        }
    }
}

#[derive(Default)]
struct Events(Mutex<Vec<CoreEvent>>);

impl CoreListener for Events {
    fn on_event(&self, event: CoreEvent) {
        self.0.lock().unwrap().push(event);
    }
}

impl Events {
    /// The `n`th event (from 1) that `matches`, waiting up to `limit` for it.
    fn wait_nth(
        &self,
        limit: Duration,
        n: usize,
        matches: impl Fn(&CoreEvent) -> bool,
    ) -> Option<CoreEvent> {
        let t = Instant::now();
        while t.elapsed() < limit {
            if let Some(e) = self
                .0
                .lock()
                .unwrap()
                .iter()
                .filter(|e| matches(e))
                .nth(n - 1)
            {
                return Some(e.clone());
            }
            std::thread::sleep(Duration::from_millis(2));
        }
        None
    }

    /// Wait (up to `limit`) for an event that `matches`; how long it took.
    fn wait_for(&self, limit: Duration, matches: impl Fn(&CoreEvent) -> bool) -> Option<Duration> {
        let t = Instant::now();
        while t.elapsed() < limit {
            if self.0.lock().unwrap().iter().any(&matches) {
                return Some(t.elapsed());
            }
            std::thread::sleep(Duration::from_millis(5));
        }
        None
    }

    fn latest_token(&self) -> Option<String> {
        self.0
            .lock()
            .unwrap()
            .iter()
            .rev()
            .find_map(|e| e.credential.as_ref().map(|c| c.token.clone()))
    }
}

struct TempDir(std::path::PathBuf);

impl Drop for TempDir {
    fn drop(&mut self) {
        let _ = std::fs::remove_dir_all(&self.0);
    }
}

fn temp_dir(name: &str) -> TempDir {
    let nanos = std::time::SystemTime::now()
        .duration_since(std::time::UNIX_EPOCH)
        .unwrap()
        .as_nanos();
    // Every test names its devices "phone" and "mac", and tests run at once: a
    // counter keeps two of them from ever sharing a folder.
    static NEXT: std::sync::atomic::AtomicU64 = std::sync::atomic::AtomicU64::new(0);
    let n = NEXT.fetch_add(1, std::sync::atomic::Ordering::Relaxed);
    let d = std::env::temp_dir().join(format!(
        "encore-e2e-{name}-{}-{nanos}-{n}",
        std::process::id()
    ));
    std::fs::create_dir_all(&d).unwrap();
    TempDir(d)
}

fn block<T>(f: impl std::future::Future<Output = T>) -> T {
    tokio::runtime::Builder::new_current_thread()
        .enable_all()
        .build()
        .unwrap()
        .block_on(f)
}

/// Start a companion server on a free loopback port, on its own runtime.
fn start_server(data: &TempDir) -> (SocketAddr, tokio::runtime::Runtime) {
    start_server_at(data, 0)
}

/// The same on `port` (0: any free one). Dropping the runtime stops the server.
fn start_server_at(data: &TempDir, port: u16) -> (SocketAddr, tokio::runtime::Runtime) {
    start_server_with(data, port, None)
}

/// A server that asks `lyrics` (a stand-in for LRCLIB) for online lyrics.
fn start_server_with(
    data: &TempDir,
    port: u16,
    lyrics: Option<Arc<dyn Transport>>,
) -> (SocketAddr, tokio::runtime::Runtime) {
    let rt = tokio::runtime::Builder::new_multi_thread()
        .worker_threads(2)
        .enable_all()
        .build()
        .unwrap();
    let config = Config::from_env(|k| match k {
        "ENCORE_JELLYFIN_URLS" => Some("http://jellyfin.local:8096".into()),
        "ENCORE_DATA_DIR" => Some(data.0.to_string_lossy().into_owned()),
        _ => None,
    })
    .unwrap();
    let mut state = AppState::open(config, Arc::new(AnyToken)).unwrap();
    if let Some(t) = lyrics {
        state = state.with_lyrics(t, "https://lrclib.test");
    }
    let state = Arc::new(state);
    let listener = rt
        .block_on(tokio::net::TcpListener::bind(("127.0.0.1", port)))
        .unwrap();
    let addr = listener.local_addr().unwrap();
    rt.spawn(async move {
        axum::serve(
            listener,
            encore_server::app(state).into_make_service_with_connect_info::<SocketAddr>(),
        )
        .await
        .unwrap();
    });
    (addr, rt)
}

fn device(name: &str, companion: SocketAddr) -> (TempDir, Arc<EncoreCore>, Arc<Events>, String) {
    let (dir, core, events, profile, _) = device_counting_audio(name, companion);
    (dir, core, events, profile)
}

type CountedDevice = (
    TempDir,
    Arc<EncoreCore>,
    Arc<Events>,
    String,
    Arc<std::sync::atomic::AtomicUsize>,
);

/// A device, and how many audio requests it made.
fn device_counting_audio(name: &str, companion: SocketAddr) -> CountedDevice {
    device_with_audio(name, companion, false)
}

/// [`device_counting_audio`]; with `one_real`, the first song asked for is real audio.
fn device_with_audio(name: &str, companion: SocketAddr, one_real: bool) -> CountedDevice {
    let dir = temp_dir(name);
    let audio_requests = Arc::new(std::sync::atomic::AtomicUsize::new(0));
    let transport = Arc::new(Split {
        companion,
        http: encore_sources::http::HttpTransport::new(None, Duration::from_secs(5)).unwrap(),
        recording: FixtureTransport::from_json(RECORDED).unwrap(),
        audio_requests: audio_requests.clone(),
        real: one_real.then(|| Mutex::new(None)),
    });
    let core = EncoreCore::with_transport_for_tests(
        CoreConfig {
            data_dir: dir.0.to_string_lossy().into_owned(),
            device_id: format!("{name}-device"),
            device_name: name.into(),
            platform: "test".into(),
        },
        transport,
    )
    .unwrap();
    let events = Arc::new(Events::default());
    core.set_listener(events.clone());
    let check = block(core.check_address("http://jellyfin.local:8096".into())).unwrap();
    block(core.quick_connect_start(check.base_url)).unwrap();
    let signed = block(core.quick_connect_wait()).unwrap();
    block(core.sync_library()).unwrap();
    (dir, core, events, signed.profile_id, audio_requests)
}

#[test]
fn a_like_on_the_phone_shows_on_the_mac_within_a_second() {
    let server_dir = temp_dir("server");
    let (addr, _server) = start_server(&server_dir);
    let url = format!("http://127.0.0.1:{}", addr.port());
    let (_pd, phone, phone_events, profile) = device("phone", addr);
    let (_md, mac, mac_events, _) = device("mac", addr);

    let status = block(phone.connect_companion(url.clone())).unwrap();
    assert_eq!(status.server_url.as_deref(), Some(url.as_str()));
    block(mac.connect_companion(url.clone())).unwrap();
    assert!(
        phone_events
            .latest_token()
            .is_some_and(|t| t.starts_with("ert_"))
    );
    // Both loops running (each has pulled once, so the Mac is waiting on the server).
    for e in [&phone_events, &mac_events] {
        assert!(
            e.wait_for(Duration::from_secs(10), |e| e
                .sync_status
                .as_ref()
                .is_some_and(|s| s.state == SyncState::Idle))
                .is_some(),
            "sync is idle"
        );
    }

    let songs = phone.songs(SongSort::Title, 0, 1000).unwrap();
    let song = songs
        .iter()
        .find(|s| !phone.are_liked(vec![s.id]).unwrap()[0])
        .expect("a song that isn't liked yet")
        .id;
    assert!(!mac.are_liked(vec![song]).unwrap()[0]);

    // The like.
    let liked_at = Instant::now();
    phone.like(vec![song]).unwrap();
    let seen = mac_events.wait_for(Duration::from_secs(5), |e| {
        e.kind == EventKind::RemoteChange
            && e.remote_change
                .as_ref()
                .is_some_and(|c| c.liked_song_ids.contains(&song))
    });
    let latency = liked_at.elapsed();
    assert!(seen.is_some(), "the Mac never heard of the like");
    println!(
        "a like on the phone showed on the Mac in {:.1} ms",
        latency.as_secs_f64() * 1e3
    );
    assert!(latency < Duration::from_secs(1), "{latency:?}");
    assert!(
        mac.are_liked(vec![song]).unwrap()[0],
        "the Mac's heart is filled"
    );

    // The unlike follows the same way.
    phone.unlike(vec![song]).unwrap();
    assert!(
        mac_events
            .wait_for(Duration::from_secs(5), |e| e
                .remote_change
                .as_ref()
                .is_some_and(|c| c.unliked_song_ids.contains(&song)))
            .is_some()
    );
    assert!(!mac.are_liked(vec![song]).unwrap()[0]);

    // A play on the phone joins the Mac's history.
    let state = phone
        .play(vec![songs[0].id], 0, StartedFrom::Songs, None)
        .unwrap();
    phone
        .playback_started(state.current.unwrap().uid, 60)
        .unwrap();
    phone.playback_ended(EndReason::Finished, 200_000).unwrap();
    block(phone.sync_now()).unwrap();
    assert!(
        mac_events
            .wait_for(Duration::from_secs(5), |e| e
                .remote_change
                .as_ref()
                .is_some_and(|c| c.history))
            .is_some(),
        "the Mac got the play"
    );
    let export = _md.0.join("mac-export.json");
    let summary = mac
        .export_profile(profile.clone(), export.to_string_lossy().into_owned())
        .unwrap();
    assert_eq!(summary.plays, 1, "the phone's play is in the Mac's log");

    // From the Mac, sign the lost phone out: it stops, says so, keeps its data.
    let devices = block(mac.companion_devices()).unwrap();
    assert_eq!(devices.len(), 2);
    let phone_device = devices.iter().find(|d| !d.this_device).unwrap();
    assert_eq!(phone_device.name, "phone");
    block(mac.revoke_device(phone_device.device_id.clone())).unwrap();
    phone.like(vec![song]).unwrap();
    assert!(
        phone_events
            .wait_for(Duration::from_secs(10), |e| e
                .sync_status
                .as_ref()
                .is_some_and(|s| s.state == SyncState::SignedOut))
            .is_some(),
        "the phone hears it was signed out"
    );
    assert_eq!(
        phone_events.latest_token().as_deref(),
        Some(""),
        "forget the token"
    );
    assert!(phone.are_liked(vec![song]).unwrap()[0], "local data stays");
    assert_eq!(phone.sync_status().unwrap().state, SyncState::SignedOut);

    // Still signed out after the app restarts, so it can offer "Connect again".
    phone.close_profile().unwrap();
    phone
        .open_profile(
            profile,
            vec![SourceToken {
                source_id: 1,
                token: "anonymized-token".into(),
            }],
        )
        .unwrap();
    assert_eq!(phone.sync_status().unwrap().state, SyncState::SignedOut);

    // It can't sign itself back in with the media sign-in it still holds; once the Mac
    // forgets it (it was found), it can.
    assert!(block(phone.connect_companion(url.clone())).is_err());
    block(mac.forget_device(phone_device.device_id.clone())).unwrap();
    assert!(
        block(mac.companion_devices())
            .unwrap()
            .iter()
            .all(|d| d.device_id != phone_device.device_id)
    );
    block(phone.connect_companion(url)).unwrap();
    assert_ne!(phone.sync_status().unwrap().state, SyncState::SignedOut);
}

/// Replace the files of `to` with those of `from` (the server must be stopped).
/// The server's data as SQLite sees it, whether or not the stopped server has let go of its
/// files yet. Copying them one by one could miss what was still only in the write-ahead log (a
/// sign-in) when the database finished closing mid-copy, and the restored server then turned
/// the phone away (seen on Windows build servers, 3 December 2026).
fn back_up(server: &std::path::Path, backup: &std::path::Path) {
    let db = rusqlite::Connection::open(server.join(DB_FILE)).unwrap();
    db.busy_timeout(Duration::from_secs(10)).unwrap();
    let to = backup.join(DB_FILE);
    db.execute("VACUUM INTO ?1", [to.to_str().unwrap()])
        .unwrap();
    for file in std::fs::read_dir(server).unwrap().map(|e| e.unwrap()) {
        if !file.file_name().to_string_lossy().starts_with(DB_FILE) {
            std::fs::copy(file.path(), backup.join(file.file_name())).unwrap();
        }
    }
}

fn copy_files(from: &std::path::Path, to: &std::path::Path) {
    let files = |d: &std::path::Path| {
        std::fs::read_dir(d)
            .unwrap()
            .map(|e| e.unwrap())
            .filter(|e| e.file_type().unwrap().is_file())
            .collect::<Vec<_>>()
    };
    for old in files(to) {
        std::fs::remove_file(old.path()).unwrap();
    }
    for file in files(from) {
        std::fs::copy(file.path(), to.join(file.file_name())).unwrap();
    }
}

/// 28 November 2026: a phone that couldn't reach its companion server kept days of
/// listening to itself and said nothing. Away, it says so and keeps everything waiting;
/// told that the network changed, it sends at once; and when the server is restored from
/// an older backup, it sends again what the server forgot.
#[test]
fn changes_wait_while_the_server_is_away_and_arrive_when_it_is_back() {
    use encore_core::api::Network;
    let server_dir = temp_dir("server-away");
    let backup = temp_dir("server-backup");
    let (addr, server) = start_server(&server_dir);
    let url = format!("http://127.0.0.1:{}", addr.port());
    let (_pd, phone, phone_events, _) = device("phone", addr);
    let (_md, mac, mac_events, _) = device("mac", addr);
    block(phone.connect_companion(url.clone())).unwrap();
    block(mac.connect_companion(url.clone())).unwrap();
    for e in [&phone_events, &mac_events] {
        assert!(
            e.wait_for(Duration::from_secs(10), |e| e
                .sync_status
                .as_ref()
                .is_some_and(|s| s.state == SyncState::Idle))
                .is_some(),
            "sync is idle"
        );
    }

    // The server goes away; a backup of it as it is now is restored further down.
    drop(server);
    back_up(&server_dir.0, &backup.0);
    let song = phone
        .songs(SongSort::Title, 0, 1000)
        .unwrap()
        .into_iter()
        .find(|s| !phone.are_liked(vec![s.id]).unwrap()[0])
        .expect("a song that isn't liked yet")
        .id;
    phone.like(vec![song]).unwrap();
    assert!(
        phone_events
            .wait_for(Duration::from_secs(10), |e| e
                .sync_status
                .as_ref()
                .is_some_and(|s| s.state == SyncState::Offline))
            .is_some(),
        "the phone says it can't reach the server"
    );
    // Long enough that the next retry by itself is many seconds off.
    std::thread::sleep(Duration::from_secs(16));
    let status = phone.sync_status().unwrap();
    assert_eq!(status.state, SyncState::Offline);
    assert!(status.pending >= 1, "{status:?}");
    assert!(
        status
            .reason
            .as_deref()
            .is_some_and(|r| r.contains("home network address")),
        "{status:?}"
    );

    // It is back, and the platform reports the network: nothing waits for the next retry.
    let (_, server) = start_server_at(&server_dir, addr.port());
    for core in [&phone, &mac] {
        core.set_connectivity(true, Network::Wifi, Vec::new())
            .unwrap();
    }
    let liked = move |e: &CoreEvent| {
        e.remote_change
            .as_ref()
            .is_some_and(|c| c.liked_song_ids.contains(&song))
    };
    assert!(
        mac_events.wait_for(Duration::from_secs(5), liked).is_some(),
        "the like arrives as soon as the network is reported"
    );
    block(phone.sync_now()).unwrap();
    let status = phone.sync_status().unwrap();
    assert_eq!((status.state, status.pending), (SyncState::Idle, 0));

    // The server is restored from the backup, which never saw the like.
    drop(server);
    copy_files(&backup.0, &server_dir.0);
    // Before the phone can look, another device pushes the restored log well past the
    // phone's cursor (here on another port, which the phone doesn't know).
    {
        let (other_addr, _other) = start_server(&server_dir);
        let (_dir, laptop, _, _) = device("laptop", other_addr);
        block(laptop.connect_companion(format!("http://127.0.0.1:{}", other_addr.port()))).unwrap();
        let spare = laptop
            .songs(SongSort::Title, 0, 1000)
            .unwrap()
            .into_iter()
            .find(|s| s.id != song)
            .expect("another song")
            .id;
        for _ in 0..20 {
            laptop.like(vec![spare]).unwrap();
            laptop.unlike(vec![spare]).unwrap();
        }
        block(laptop.sync_now()).unwrap();
        assert_eq!(laptop.sync_status().unwrap().pending, 0);
        block(laptop.disconnect_companion()).unwrap();
    }
    let (_, _server) = start_server_at(&server_dir, addr.port());
    phone
        .set_connectivity(true, Network::Wifi, Vec::new())
        .unwrap();
    block(phone.sync_now()).unwrap();
    // A device that joins now still gets it: the phone noticed and sent it again.
    let (_td, tablet, tablet_events, _) = device("tablet", addr);
    block(tablet.connect_companion(url)).unwrap();
    assert!(
        tablet_events
            .wait_for(Duration::from_secs(30), liked)
            .is_some(),
        "the restored server has the like again"
    );
}

#[test]
fn a_profile_reopened_with_its_kept_token_syncs_again() {
    let server_dir = temp_dir("server-reopen");
    let (addr, _server) = start_server(&server_dir);
    let url = format!("http://127.0.0.1:{}", addr.port());
    let (_pd, phone, phone_events, profile) = device("phone", addr);
    let (_md, mac, mac_events, _) = device("mac", addr);
    block(phone.connect_companion(url.clone())).unwrap();
    block(mac.connect_companion(url)).unwrap();

    // The app closes; the keychain kept the latest refresh token.
    let summary = phone
        .profiles()
        .unwrap()
        .into_iter()
        .find(|p| p.profile_id == profile)
        .unwrap();
    assert!(
        summary.credentials.iter().any(|c| c.source_id == 0),
        "a companion key"
    );
    phone.close_profile().unwrap();
    let token = phone_events.latest_token().unwrap();
    // Liked while the phone was closed: it arrives when the phone reopens.
    let song = mac.songs(SongSort::Title, 0, 5).unwrap()[3].id;
    mac.like(vec![song]).unwrap();
    std::thread::sleep(Duration::from_millis(300));
    // The Jellyfin token comes from the keychain too; the recording accepts any.
    phone
        .open_profile(
            profile,
            vec![
                SourceToken {
                    source_id: 1,
                    token: "anonymized-token".into(),
                },
                SourceToken {
                    source_id: 0,
                    token,
                },
            ],
        )
        .unwrap();
    assert!(
        phone_events
            .wait_for(Duration::from_secs(10), |e| e
                .remote_change
                .as_ref()
                .is_some_and(|c| c.liked_song_ids.contains(&song)))
            .is_some(),
        "the like made while closed arrives"
    );
    assert!(phone.are_liked(vec![song]).unwrap()[0]);
    let _ = mac_events;
}

/// Board 19: deleting while the companion is away. The profile goes from this device at
/// once and its server part waits ("Waiting to finish on server"); handed the kept token
/// once the server is back, it finishes, and every other device is signed out.
#[test]
fn a_delete_while_the_server_is_away_finishes_when_it_is_back() {
    use encore_core::api::PendingDeleteState;
    let server_dir = temp_dir("server-queued-delete");
    let (addr, server) = start_server(&server_dir);
    let url = format!("http://127.0.0.1:{}", addr.port());
    let (pd, phone, phone_events, profile) = device("phone", addr);
    let (_md, mac, mac_events, _) = device("mac", addr);
    block(phone.connect_companion(url.clone())).unwrap();
    block(mac.connect_companion(url)).unwrap();
    let name = phone.profiles().unwrap()[0].display_name.clone();
    drop(server);

    let done = block(phone.delete_profile_everywhere_or_queue(profile.clone(), name)).unwrap();
    assert!(!done.finished);
    let waiting = done.waiting.expect("the server part waits");
    assert_eq!(waiting.state, PendingDeleteState::Waiting);
    assert!(waiting.reason.is_some());
    assert!(phone.current_profile().is_none());
    assert!(!pd.0.join("profiles").join(&profile).exists());
    assert_ne!(
        phone_events.latest_token().as_deref(),
        Some(""),
        "the companion token is kept to finish"
    );
    assert_eq!(
        phone.pending_profile_deletes().unwrap(),
        vec![waiting.clone()]
    );
    let token = phone_events.latest_token().unwrap();

    // Still away: it keeps waiting.
    let again = block(phone.finish_profile_delete(profile.clone(), token.clone())).unwrap();
    assert!(!again.finished);
    assert_eq!(phone.pending_profile_deletes().unwrap().len(), 1);

    let (_addr, _server) = start_server_at(&server_dir, addr.port());
    let done = block(phone.finish_profile_delete(profile.clone(), token)).unwrap();
    assert!(done.finished, "{done:?}");
    assert!(phone.pending_profile_deletes().unwrap().is_empty());
    // The Mac is signed out by the server.
    let _ = block(mac.sync_now());
    assert!(
        mac_events
            .wait_for(Duration::from_secs(15), |e| e
                .sync_status
                .as_ref()
                .is_some_and(|s| s.state == SyncState::SignedOut))
            .is_some(),
        "the other device is signed out once it finishes"
    );
}

/// LRCLIB as a stand-in: every song has the same two synced lines; it counts requests.
#[derive(Debug, Default)]
struct FakeLrclib(std::sync::atomic::AtomicUsize);

impl Transport for FakeLrclib {
    fn send(&self, req: Request) -> BoxFuture<'_, encore_sources::Result<Response>> {
        self.0.fetch_add(1, std::sync::atomic::Ordering::SeqCst);
        assert_eq!(
            req.url.host_str(),
            Some("lrclib.test"),
            "only the server asks"
        );
        Box::pin(async {
            Ok(Response {
                status: 200,
                body: serde_json::json!({
                    "instrumental": false,
                    "plainLyrics": "First line
                Second line",
                    "syncedLyrics": "[00:01.00]First line
                [00:05.00]Second line",
                })
                .to_string()
                .into_bytes(),
                server_date_utc_ms: None,
                content_range_total: None,
                retry_after_s: None,
            })
        })
    }
}

/// ADR core-0027: a song with no lyrics on the media server gets LRCLIB's, through the
/// companion server, once the profile turns it on; without a companion it says it needs
/// one; the server asks LRCLIB once for every device.
#[test]
fn lyrics_come_from_lrclib_through_the_companion_when_turned_on() {
    use encore_core::api::{LyricsOrigin, LyricsSync, OnlineLyricsState};
    let fake = Arc::new(FakeLrclib::default());
    let server_dir = temp_dir("server-lyrics");
    let (addr, _server) = start_server_with(&server_dir, 0, Some(fake.clone()));
    let url = format!("http://127.0.0.1:{}", addr.port());
    let (_pd, phone, _pe, _) = device("phone", addr);
    let (_md, mac, _me, _) = device("mac", addr);
    let song = phone
        .songs(SongSort::Title, 0, 10_000)
        .unwrap()
        .into_iter()
        .find(|s| !s.has_lyrics)
        .expect("a song with no lyrics on the media server");
    // Off by default: nothing is asked.
    assert_eq!(phone.online_lyrics().unwrap().state, OnlineLyricsState::Off);
    assert!(block(phone.lyrics(song.id)).unwrap().is_none());
    // On without a companion: it says it needs one.
    let st = phone.set_online_lyrics(true).unwrap();
    assert_eq!(st.state, OnlineLyricsState::NeedsCompanion);
    assert!(st.privacy.contains("LRCLIB") && st.privacy.contains("title, artist, album"));
    assert!(block(phone.lyrics(song.id)).unwrap().is_none());
    assert_eq!(fake.0.load(std::sync::atomic::Ordering::SeqCst), 0);

    block(phone.connect_companion(url.clone())).unwrap();
    assert_eq!(
        phone.online_lyrics().unwrap().state,
        OnlineLyricsState::Ready
    );
    let l = block(phone.lyrics(song.id))
        .unwrap()
        .expect("LRCLIB's lyrics");
    assert_eq!(l.origin, LyricsOrigin::Provider);
    assert_eq!(l.provider.as_deref(), Some("LRCLIB"));
    assert_eq!(l.sync_level, LyricsSync::Line);
    assert_eq!(l.lines[1].text, "Second line");
    // Kept on the phone; the Mac's ask is answered from the server's cache.
    assert!(block(phone.lyrics(song.id)).unwrap().is_some());
    block(mac.connect_companion(url)).unwrap();
    mac.set_online_lyrics(true).unwrap();
    assert!(block(mac.lyrics(song.id)).unwrap().is_some());
    assert_eq!(fake.0.load(std::sync::atomic::Ordering::SeqCst), 1);
}

/// ADR core-0028: the server builds the same recap a device builds from the same plays
/// (the same log hash, story and look); a play another device syncs later is in the next
/// build; and the card a profile stopped at reaches the other device.
#[test]
fn the_server_and_a_device_make_the_same_recap_and_the_card_is_shared() {
    let server_dir = temp_dir("server-recap");
    let (addr, _server) = start_server(&server_dir);
    let url = format!("http://127.0.0.1:{}", addr.port());
    let (_pd, phone, _pe, _) = device("phone", addr);
    let (_md, mac, mac_events, _) = device("mac", addr);
    let songs = phone.songs(SongSort::Title, 0, 1000).unwrap();
    let ids: Vec<i64> = songs.iter().map(|s| s.id).collect();
    // Both recaps are drawn from the same cover colours: have them all before the first,
    // or a busy runner can build the phone's with seeded colours.
    let albums: std::collections::BTreeSet<i64> = songs.iter().filter_map(|s| s.album_id).collect();
    for album in albums {
        block(phone.album_palette(album)).unwrap();
    }
    for k in 0..12 {
        let state = phone
            .play(vec![ids[k % ids.len()]], 0, StartedFrom::Songs, None)
            .unwrap();
        phone
            .playback_started(state.current.unwrap().uid, 60)
            .unwrap();
        phone.playback_ended(EndReason::Finished, 200_000).unwrap();
    }
    let packs: Vec<String> = ["editorial", "tide", "bloom", "glass"]
        .iter()
        .map(|s| s.to_string())
        .collect();
    let year: i32 = {
        let days = std::time::SystemTime::now()
            .duration_since(std::time::UNIX_EPOCH)
            .unwrap()
            .as_millis() as i64;
        encore_core::recap_input::day_of(days, 60)[..4]
            .parse()
            .unwrap()
    };
    // Built on the phone with no server.
    let local = block(phone.recap(year, packs.clone(), false, 60)).unwrap();
    block(phone.connect_companion(url.clone())).unwrap();
    block(phone.sync_now()).unwrap();
    block(phone.sync_library()).unwrap();
    let served = block(phone.recap(year, packs.clone(), false, 60)).unwrap();
    let a: serde_json::Value = serde_json::from_str(&local).unwrap();
    let b: serde_json::Value = serde_json::from_str(&served).unwrap();
    assert_eq!(a["kind"], "short", "{local}");
    for field in [
        "kind", "logHash", "totals", "pack", "seed", "palette", "beats",
    ] {
        assert_eq!(a[field], b[field], "{field}");
    }
    // A late play from another device is in the next build.
    block(mac.connect_companion(url)).unwrap();
    let state = mac.play(vec![ids[0]], 0, StartedFrom::Songs, None).unwrap();
    mac.playback_started(state.current.unwrap().uid, 60)
        .unwrap();
    mac.playback_ended(EndReason::Finished, 200_000).unwrap();
    block(mac.sync_now()).unwrap();
    let again: serde_json::Value =
        serde_json::from_str(&block(phone.recap(year, packs, false, 60)).unwrap()).unwrap();
    assert_eq!(again["totals"]["plays"], 13);

    // The phone stopped at card 4; the Mac resumes there.
    phone.set_recap_progress(year, 4, false).unwrap();
    block(phone.sync_now()).unwrap();
    let _ = mac_events;
    let mut on_mac = None;
    for _ in 0..50 {
        block(mac.sync_now()).unwrap();
        on_mac = mac.recap_progress(year).unwrap();
        if on_mac.is_some() {
            break;
        }
        std::thread::sleep(Duration::from_millis(100));
    }
    let on_mac = on_mac.expect("the card position reached the Mac");
    assert_eq!((on_mac.card, on_mac.finished), (4, false));
}

#[test]
fn deleting_the_profile_everywhere_signs_every_device_out_and_clears_this_one() {
    let server_dir = temp_dir("server-delete");
    let (addr, _server) = start_server(&server_dir);
    let url = format!("http://127.0.0.1:{}", addr.port());
    let (_pd, phone, phone_events, _) = device("phone", addr);
    let (md, mac, mac_events, profile) = device("mac", addr);
    block(phone.connect_companion(url.clone())).unwrap();
    block(mac.connect_companion(url)).unwrap();
    let song = mac.songs(SongSort::Title, 0, 5).unwrap()[1].id;
    mac.like(vec![song]).unwrap();
    block(mac.sync_now()).unwrap();

    // The confirm sheet asks for the profile's name.
    let wrong = block(mac.delete_profile_everywhere(profile.clone(), "nope".into()));
    assert!(matches!(
        wrong,
        Err(encore_core::api::EncoreError::NotAllowed { .. })
    ));
    let name = mac.profiles().unwrap()[0].display_name.clone();
    block(mac.delete_profile_everywhere(profile.clone(), name)).unwrap();

    assert!(mac.current_profile().is_none());
    assert!(
        !md.0.join("profiles").join(&profile).exists(),
        "this device's copy is gone"
    );
    assert!(mac.profiles().unwrap().is_empty());
    assert_eq!(mac_events.latest_token().as_deref(), Some(""));
    // The phone is signed out by the server, and keeps its own copy until removed.
    phone.like(vec![song]).unwrap();
    assert!(
        phone_events
            .wait_for(Duration::from_secs(10), |e| e
                .sync_status
                .as_ref()
                .is_some_and(|s| s.state == SyncState::SignedOut))
            .is_some()
    );
    assert!(phone.current_profile().is_some());
}

/// The like within a second through a server outside this process: the Docker
/// image in CI (core.yml, the server-image job), whose sign-in check asks the
/// replay Jellyfin over real HTTP. `ENCORE_COMPANION_URL` is its address on
/// 127.0.0.1.
#[test]
#[ignore = "needs ENCORE_COMPANION_URL: the server-image job in core.yml"]
fn a_like_shows_on_the_mac_within_a_second_through_the_docker_image() {
    let url = std::env::var("ENCORE_COMPANION_URL").expect("set ENCORE_COMPANION_URL");
    let port = url::Url::parse(&url).unwrap().port().expect("a port");
    let addr: SocketAddr = format!("127.0.0.1:{port}").parse().unwrap();
    let (_pd, phone, _pe, _) = device("phone", addr);
    let (_md, mac, mac_events, _) = device("mac", addr);
    block(phone.connect_companion(url.clone())).unwrap();
    block(mac.connect_companion(url)).unwrap();
    assert!(
        mac_events
            .wait_for(Duration::from_secs(15), |e| e
                .sync_status
                .as_ref()
                .is_some_and(|s| s.state == SyncState::Idle))
            .is_some()
    );
    let song = phone
        .songs(SongSort::Title, 0, 1000)
        .unwrap()
        .into_iter()
        .find(|s| !phone.are_liked(vec![s.id]).unwrap()[0])
        .unwrap()
        .id;
    let liked_at = Instant::now();
    phone.like(vec![song]).unwrap();
    let seen = mac_events.wait_for(Duration::from_secs(5), |e| {
        e.remote_change
            .as_ref()
            .is_some_and(|c| c.liked_song_ids.contains(&song))
    });
    let latency = liked_at.elapsed();
    assert!(seen.is_some(), "the Mac never heard of the like");
    println!(
        "through the Docker image: a like on the phone showed on the Mac in {:.1} ms",
        latency.as_secs_f64() * 1e3
    );
    assert!(latency < Duration::from_secs(1), "{latency:?}");
    assert!(mac.are_liked(vec![song]).unwrap()[0]);
}

/// Phase 5, the owner's choice: the mixes are built on the companion server, and
/// every device of the profile shows the same set; with the server gone, a device
/// builds its own.
#[test]
fn the_mixes_come_from_the_companion_server_and_the_device_builds_them_without_it() {
    let server_dir = temp_dir("server-mixes");
    let (addr, server) = start_server(&server_dir);
    let url = format!("http://127.0.0.1:{}", addr.port());
    let (_pd, phone, _pe, _) = device("phone", addr);
    let (_md, mac, _me, _) = device("mac", addr);
    block(phone.connect_companion(url.clone())).unwrap();
    block(mac.connect_companion(url)).unwrap();

    // The phone listens to 60 songs; its plays and its song list reach the server.
    let ids: Vec<i64> = phone
        .songs(SongSort::Title, 0, 1000)
        .unwrap()
        .iter()
        .map(|s| s.id)
        .collect();
    for k in 0..60 {
        let state = phone
            .play(vec![ids[k % ids.len()]], 0, StartedFrom::Songs, None)
            .unwrap();
        phone
            .playback_started(state.current.unwrap().uid, 60)
            .unwrap();
        phone.playback_ended(EndReason::Finished, 200_000).unwrap();
    }
    block(phone.sync_now()).unwrap();
    block(phone.sync_library()).unwrap();
    block(mac.sync_now()).unwrap();

    let on_phone = block(phone.home()).unwrap().made_for_you;
    let on_mac = block(mac.home()).unwrap().made_for_you;
    assert!(
        on_phone.from_companion && on_mac.from_companion,
        "both from the server"
    );
    assert!(!on_phone.mixes.is_empty(), "{on_phone:?}");
    let titles = |s: &encore_core::api::MixShelf| {
        s.mixes
            .iter()
            .map(|m| (m.mix_id.clone(), m.title.clone()))
            .collect::<Vec<_>>()
    };
    assert_eq!(
        titles(&on_phone),
        titles(&on_mac),
        "every device shows the same set"
    );

    // The server goes away: the phone builds its own set, from the same log.
    drop(server);
    let alone = block(phone.regenerate_mixes()).unwrap().made_for_you;
    assert!(!alone.from_companion);
    assert!(!alone.mixes.is_empty());
}

/// Phase 10 (docs/adr/core-0019): a song is analysed once per media server. The phone works
/// through the library and sends what it found; the Mac then takes all of it from the server
/// without asking the media server for one song's audio.
#[test]
fn sound_analysis_is_done_once_and_shared_through_the_server() {
    use encore_core::api::{Network, PowerState, SoundSettings, SoundStop};
    const MODEL: &str = concat!(
        env!("CARGO_MANIFEST_DIR"),
        "/../core/encore-analysis/model/yamnet-v1.bin"
    );
    let server_dir = temp_dir("server-sound");
    let (addr, _server) = start_server(&server_dir);
    let url = format!("http://127.0.0.1:{}", addr.port());
    let (_pd, phone, _pe, _, phone_audio) = device_counting_audio("phone", addr);
    let (_md, mac, _me, _, mac_audio) = device_counting_audio("mac", addr);
    let on = SoundSettings {
        enabled: true,
        wifi_only: true,
        charging_only: true,
    };
    let power = PowerState {
        charging: true,
        battery_saver: false,
        hot: false,
    };
    for core in [&phone, &mac] {
        block(core.connect_companion(url.clone())).unwrap();
        core.set_sound_model(MODEL.into()).unwrap();
        core.set_sound_settings(on).unwrap();
    }

    let run = block(phone.run_sound_analysis(Network::Wifi, power)).unwrap();
    assert_eq!(run.stop, SoundStop::Done, "{run:?}");
    let songs = phone.sound_status().unwrap().songs;
    assert!(songs > 0);
    assert_eq!(run.unreadable, songs, "every song read (and none is audio)");
    assert!(phone_audio.load(std::sync::atomic::Ordering::SeqCst) >= songs as usize);

    let run = block(mac.run_sound_analysis(Network::Wifi, power)).unwrap();
    assert_eq!(run.stop, SoundStop::Done, "{run:?}");
    assert_eq!((run.analysed, run.unreadable), (0, 0), "nothing done twice");
    assert_eq!(
        mac_audio.load(std::sync::atomic::Ordering::SeqCst),
        0,
        "the media server was not asked again"
    );
    let status = mac.sound_status().unwrap();
    assert_eq!(status.unavailable, songs, "{status:?}");
}

/// Asked for by the Phase 10 review: a real analysis, with its embedding, is made on one
/// device, kept by the server and arrives on the other, which never reads the audio.
#[test]
fn a_real_sound_embedding_reaches_the_other_device() {
    use encore_core::api::{Network, PowerState, SoundSettings, SoundStop};
    const MODEL: &str = concat!(
        env!("CARGO_MANIFEST_DIR"),
        "/../core/encore-analysis/model/yamnet-v1.bin"
    );
    let server_dir = temp_dir("server-embedding");
    let (addr, _server) = start_server(&server_dir);
    let url = format!("http://127.0.0.1:{}", addr.port());
    let (_pd, phone, _pe, profile, _) = device_with_audio("phone", addr, true);
    let (md, mac, _me, _, mac_audio) = device_counting_audio("mac", addr);
    let on = SoundSettings {
        enabled: true,
        wifi_only: true,
        charging_only: true,
    };
    let power = PowerState {
        charging: true,
        battery_saver: false,
        hot: false,
    };
    for core in [&phone, &mac] {
        block(core.connect_companion(url.clone())).unwrap();
        core.set_sound_model(MODEL.into()).unwrap();
        core.set_sound_settings(on).unwrap();
    }
    let run = block(phone.run_sound_analysis(Network::Wifi, power)).unwrap();
    assert_eq!(run.stop, SoundStop::Done, "{run:?}");
    assert_eq!(run.analysed, 1, "{run:?}");

    let run = block(mac.run_sound_analysis(Network::Wifi, power)).unwrap();
    assert_eq!(run.stop, SoundStop::Done, "{run:?}");
    assert_eq!(mac_audio.load(std::sync::atomic::Ordering::SeqCst), 0);
    assert_eq!(mac.sound_status().unwrap().analysed, 1);
    // The embedding itself is in the Mac's database, byte for byte as the phone made it.
    let embedding = |core: &EncoreCore, to: std::path::PathBuf| -> (String, Vec<u8>) {
        core.backup_profile(profile.clone(), to.to_string_lossy().into_owned())
            .unwrap();
        rusqlite::Connection::open(&to)
            .unwrap()
            .query_row(
                "SELECT song_key, embedding FROM sound_profiles WHERE embedding IS NOT NULL",
                [],
                |r| Ok((r.get(0)?, r.get(1)?)),
            )
            .unwrap()
    };
    let made = embedding(&phone, md.0.join("phone.sqlite"));
    let got = embedding(&mac, md.0.join("mac.sqlite"));
    assert!(made.1.len() > 1_000, "{} bytes", made.1.len());
    assert_eq!(made, got);
}

/// Phase 7's "done when", core part: phone-to-desktop transfer starts in under 1
/// second (here: from the tap to the Mac's confirmation, through a real server and
/// real WebSockets; the Mac's "player" is ready at once, as with a cached track).
/// Then the play counts once, the phone pulls it back, the Mac remote-controls the
/// phone, a failed handoff leaves the phone playing, and a rename shows everywhere.
#[test]
fn playback_moves_between_devices_and_is_counted_once() {
    use encore_core::api::{
        AlbumSort, DeviceState, OutputState, RemoteCommand, RemoteCommandKind, SleepTimerMode,
        SleepTimerSpec,
    };
    let server_dir = temp_dir("server-handoff");
    let (addr, _server) = start_server(&server_dir);
    let url = format!("http://127.0.0.1:{}", addr.port());
    let (_pd, phone, phone_events, profile) = device("phone", addr);
    let (md, mac, mac_events, _) = device("mac", addr);
    block(phone.connect_companion(url.clone())).unwrap();
    block(mac.connect_companion(url)).unwrap();

    // Both live links up: each sees the other.
    let ready = |c: &EncoreCore| {
        let t = Instant::now();
        while t.elapsed() < Duration::from_secs(15) {
            let o = c.output_devices().unwrap();
            if o.state == OutputState::Ready && o.devices.len() == 2 {
                return o;
            }
            std::thread::sleep(Duration::from_millis(20));
        }
        panic!("no other device: {:?}", c.output_devices().unwrap());
    };
    let mac_id = ready(&phone)
        .devices
        .into_iter()
        .find(|d| !d.this_device)
        .unwrap()
        .device_id;
    let phone_id = ready(&mac)
        .devices
        .into_iter()
        .find(|d| !d.this_device)
        .unwrap()
        .device_id;

    // The phone plays an album, 30 s in.
    let album = phone
        .albums(AlbumSort::Title, 0, 100)
        .unwrap()
        .into_iter()
        .find(|a| a.song_count >= 3)
        .unwrap();
    let songs = phone.album(album.id).unwrap().songs;
    let state = phone
        .play(
            songs.iter().map(|s| s.id).collect(),
            0,
            StartedFrom::Album,
            Some("ctx".into()),
        )
        .unwrap();
    phone
        .playback_started(state.current.unwrap().uid, 60)
        .unwrap();
    phone.playback_progress(30_000, 30_000).unwrap();

    // The Mac sees it playing, and offers "Continue from phone" once.
    let offered = mac_events
        .wait_nth(Duration::from_secs(5), 1, |e| {
            e.kind == EventKind::ContinueAvailable
        })
        .expect("Continue from phone");
    assert_eq!(offered.device.as_ref().unwrap().name, "phone");
    // The 30 s position follows the first presence within moments.
    let t = Instant::now();
    let row = loop {
        let row = mac
            .output_devices()
            .unwrap()
            .devices
            .into_iter()
            .find(|d| d.device_id == phone_id)
            .unwrap();
        if row.position_ms >= 30_000 || t.elapsed() > Duration::from_secs(2) {
            break row;
        }
        std::thread::sleep(Duration::from_millis(10));
    };
    assert_eq!(row.state, DeviceState::Playing);
    assert_eq!(row.song.as_ref().unwrap().title, songs[0].title);
    assert!(row.position_ms >= 30_000, "{}", row.position_ms);

    // Push: the Mac's player loads the song and starts at the position it's given.
    let platform = |core: Arc<EncoreCore>, events: Arc<Events>, nth: usize, fail: bool| {
        std::thread::spawn(move || {
            let e = events
                .wait_nth(Duration::from_secs(5), nth, |e| {
                    e.kind == EventKind::HandoffIncoming
                })
                .expect("HandoffIncoming");
            let info = e.handoff.unwrap();
            if fail {
                core.handoff_failed(info.transfer_id.clone(), "Can't play that here".into())
                    .unwrap();
                return (info, -1);
            }
            let pos = core.handoff_ready(info.transfer_id.clone()).unwrap();
            core.playback_started(info.entry.as_ref().unwrap().uid, 60)
                .unwrap();
            (info, pos)
        })
    };
    // A sleep timer on the phone (Phase 9) goes with the music.
    phone
        .set_sleep_timer(SleepTimerSpec {
            mode: SleepTimerMode::Minutes,
            minutes: 30,
        })
        .unwrap();
    let mac_player = platform(mac.clone(), mac_events.clone(), 1, false);
    let tapped = Instant::now();
    block(phone.hand_off_to(mac_id.clone())).unwrap();
    let took = tapped.elapsed();
    let (info, pos) = mac_player.join().unwrap();
    println!(
        "handoff: from the tap to the Mac's confirmation in {:.1} ms (the Mac started at {pos} ms)",
        took.as_secs_f64() * 1e3
    );
    assert!(took < Duration::from_secs(1), "{took:?}");
    assert_eq!(info.entry.as_ref().unwrap().song.title, songs[0].title);
    assert!(info.playing && info.unknown_songs == 0);
    // The position goes with the music (it was 30 s, plus what played on the way),
    // not back to the start. A slow CI machine took 2.7 s (Windows, 27 November 2026).
    assert!((30_000..35_000).contains(&pos), "{pos}");
    assert!(
        phone_events
            .wait_nth(Duration::from_secs(2), 1, |e| e.kind
                == EventKind::HandoffConfirmed)
            .is_some(),
        "the phone fades out"
    );
    assert_eq!(
        phone.sleep_timer().unwrap(),
        None,
        "the phone's sleep timer ended with the handoff"
    );
    let q = mac.queue().unwrap();
    assert_eq!(q.current.unwrap().song.title, songs[0].title);
    assert_eq!(q.up_next.len(), songs.len() - 1);

    // Counted once: the phone's part is "handedOff", the Mac's play carries its time.
    mac.playback_ended(EndReason::Finished, 170_000).unwrap();
    block(phone.sync_now()).unwrap();
    block(mac.sync_now()).unwrap();
    let export = md.0.join("handoff-export.json");
    let t = Instant::now();
    let plays = loop {
        mac.export_profile(profile.clone(), export.to_string_lossy().into_owned())
            .unwrap();
        let v: serde_json::Value =
            serde_json::from_str(&std::fs::read_to_string(&export).unwrap()).unwrap();
        let plays = v["plays"].as_array().cloned().unwrap_or_default();
        if plays.len() >= 2 || t.elapsed() > Duration::from_secs(5) {
            break plays;
        }
        std::thread::sleep(Duration::from_millis(50));
    };
    let handed: Vec<_> = plays
        .iter()
        .filter(|p| p["end_reason"] == "handedOff")
        .collect();
    let finished: Vec<_> = plays
        .iter()
        .filter(|p| p["end_reason"] == "finished")
        .collect();
    assert_eq!((handed.len(), finished.len()), (1, 1), "{plays:#?}");
    assert_eq!(
        finished[0]["listened_ms"], 200_000,
        "30 s on the phone + 170 s on the Mac"
    );

    // Pull: the Mac plays the next song; the phone pulls it back. The Mac is listening
    // privately, so the phone does too once the music is its own.
    mac.set_private_listening(true).unwrap();
    assert!(!phone.listening_state().unwrap().private_listening);
    let next = mac.queue().unwrap().current.unwrap();
    mac.playback_started(next.uid, 60).unwrap();
    mac.playback_progress(5_000, 5_000).unwrap();
    std::thread::sleep(Duration::from_millis(100));
    let phone_player = platform(phone.clone(), phone_events.clone(), 1, false);
    block(phone.pull_from(mac_id.clone())).unwrap();
    let (pulled, _) = phone_player.join().unwrap();
    assert_eq!(pulled.entry.unwrap().song.title, next.song.title);
    assert!(
        phone.listening_state().unwrap().private_listening,
        "Private listening went with the music"
    );
    phone.set_private_listening(false).unwrap();
    mac.set_private_listening(false).unwrap();
    assert!(
        mac_events
            .wait_nth(Duration::from_secs(2), 1, |e| e.kind
                == EventKind::HandoffConfirmed)
            .is_some(),
        "the Mac fades out"
    );

    // Remote control from the Mac: pause goes to the phone's player; a queue edit
    // is done by the phone's core.
    block(mac.remote_command(
        phone_id.clone(),
        RemoteCommand::of(RemoteCommandKind::Pause),
    ))
    .unwrap();
    assert!(
        phone_events
            .wait_nth(Duration::from_secs(2), 1, |e| e.remote_command
                == Some(RemoteCommand::of(RemoteCommandKind::Pause)))
            .is_some()
    );
    // A swipe back on the controller arrives as a swipe, not as the button.
    block(mac.remote_command(
        phone_id.clone(),
        RemoteCommand {
            swipe: true,
            ..RemoteCommand::of(RemoteCommandKind::Previous)
        },
    ))
    .unwrap();
    assert!(
        phone_events
            .wait_nth(Duration::from_secs(2), 1, |e| e
                .remote_command
                .as_ref()
                .is_some_and(|c| c.kind == RemoteCommandKind::Previous && c.swipe))
            .is_some(),
        "the swipe arrived as a swipe"
    );
    let remote = block(mac.remote_queue(phone_id.clone())).unwrap();
    assert_eq!(remote.current.unwrap().song.title, next.song.title);
    let extra = mac.songs(SongSort::Title, 0, 1).unwrap()[0].clone();
    block(mac.remote_command(
        phone_id.clone(),
        RemoteCommand {
            song_ids: vec![extra.id],
            ..RemoteCommand::of(RemoteCommandKind::PlayNext)
        },
    ))
    .unwrap();
    assert_eq!(phone.queue().unwrap().up_next[0].song.title, extra.title);

    // A handoff the Mac can't take: the phone keeps playing and says why.
    phone.playback_resumed(6_000).unwrap();
    let mac_refuses = platform(mac.clone(), mac_events.clone(), 2, true);
    let refused = block(phone.hand_off_to(mac_id.clone()));
    mac_refuses.join().unwrap();
    assert!(refused.is_err());
    let failed = phone_events
        .wait_nth(Duration::from_secs(2), 1, |e| {
            e.kind == EventKind::HandoffFailed
        })
        .unwrap();
    assert_eq!(
        failed.handoff.unwrap().reason.as_deref(),
        Some("Can't play that here")
    );
    let me = phone
        .output_devices()
        .unwrap()
        .devices
        .into_iter()
        .find(|d| d.this_device)
        .unwrap();
    assert_eq!(me.state, DeviceState::Playing, "the phone kept playing");

    // Rename from the Mac; the phone sees it.
    block(mac.rename_device(mac_id.clone(), "Living Room Mac".into())).unwrap();
    let t = Instant::now();
    while t.elapsed() < Duration::from_secs(5) {
        if phone
            .output_devices()
            .unwrap()
            .devices
            .iter()
            .any(|d| d.name == "Living Room Mac")
        {
            break;
        }
        std::thread::sleep(Duration::from_millis(20));
    }
    assert!(
        phone
            .output_devices()
            .unwrap()
            .devices
            .iter()
            .any(|d| d.name == "Living Room Mac")
    );
}
