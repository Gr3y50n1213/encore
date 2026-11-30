//! MPRIS as another program sees it. Needs a session bus (core.yml gives one and runs
//! `--ignored`).
#![cfg(target_os = "linux")]

use std::collections::HashMap;
use std::sync::mpsc;
use std::time::Duration;

use encore_desktop::{MediaCommand, MediaControls, MediaRepeat, MediaStatus, MediaTrack, PlayState};
use zbus::zvariant::OwnedValue;

const PATH: &str = "/org/mpris/MediaPlayer2";
const PLAYER: &str = "org.mpris.MediaPlayer2.Player";

fn text(value: &OwnedValue) -> String {
    value.try_clone().unwrap().try_into().unwrap()
}

#[test]
#[ignore = "needs a session bus"]
fn another_program_reads_the_song_and_presses_the_keys() {
    let (tell, heard) = mpsc::channel();
    let controls = MediaControls::start("Name From The Core", move |c| {
        let _ = tell.send(c);
    })
    .unwrap();
    controls
        .set_track(Some(&MediaTrack {
            id: 7,
            title: "Made-up Song".into(),
            artist: "Nobody".into(),
            album: "Examples".into(),
            art_path: Some("/tmp/a cover.png".into()),
            duration_ms: 200_000,
        }))
        .unwrap();
    controls
        .set_status(&MediaStatus {
            state: PlayState::Playing,
            position_ms: 5_000,
            can_next: true,
            can_previous: false,
            shuffle: true,
            repeat: MediaRepeat::All,
            volume: 0.5,
        })
        .unwrap();

    let runtime = tokio::runtime::Builder::new_current_thread()
        .enable_all()
        .build()
        .unwrap();
    runtime.block_on(async {
        let bus = zbus::Connection::session().await.unwrap();
        let player = zbus::Proxy::new(&bus, controls.address(), PATH, PLAYER)
            .await
            .unwrap();
        let status: String = player.get_property("PlaybackStatus").await.unwrap();
        assert_eq!(status, "Playing");
        let loops: String = player.get_property("LoopStatus").await.unwrap();
        assert_eq!(loops, "Playlist");
        let position: i64 = player.get_property("Position").await.unwrap();
        assert!((5_000_000..60_000_000).contains(&position), "{position}");
        let metadata: HashMap<String, OwnedValue> =
            player.get_property("Metadata").await.unwrap();
        assert_eq!(text(&metadata["xesam:title"]), "Made-up Song");
        assert_eq!(text(&metadata["mpris:artUrl"]), "file:///tmp/a%20cover.png");
        assert!(!player.get_property::<bool>("CanGoPrevious").await.unwrap());

        player.call_method("PlayPause", &()).await.unwrap();
        player.call_method("Next", &()).await.unwrap();
        player.call_method("Seek", &(10_000_000i64)).await.unwrap();
        player.set_property("Volume", 0.25f64).await.unwrap();
    });
    let mut got = Vec::new();
    while got.len() < 4 {
        got.push(heard.recv_timeout(Duration::from_secs(10)).unwrap());
    }
    for expected in [
        MediaCommand::PlayPause,
        MediaCommand::Next,
        MediaCommand::SeekBy(10_000),
        MediaCommand::SetVolume(0.25),
    ] {
        assert!(got.contains(&expected), "{expected:?} not in {got:?}");
    }
}
