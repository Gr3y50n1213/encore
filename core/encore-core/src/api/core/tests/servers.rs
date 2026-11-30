//! Several media servers in one profile (ADR core-0031) through the public API: the
//! Jellyfin recording, and the Subsonic stand-in at another address added to it.

use encore_sources::FixtureExchange;
use serde_json::Value;

use super::*;

const SUBSONIC_SIGN_IN: &str =
    include_str!("../../../../../../tools/fixtures/subsonic/server.json");
const SUBSONIC_LIBRARY: &str =
    include_str!("../../../../../../tools/fixtures/subsonic/library.json");
const OTHER: &str = "https://music.example/";

/// Both servers' replies, each answering at its own address only. The stand-in's two
/// album pages become one (the core here asks for pages of 50).
fn both_servers() -> Vec<FixtureExchange> {
    let at = |json: &str, origin: &str| -> Vec<FixtureExchange> {
        let mut list: Vec<FixtureExchange> = serde_json::from_str(json).unwrap();
        for x in &mut list {
            x.origin = Some(origin.to_owned());
        }
        list
    };
    let mut all = at(RECORDED, "http://jellyfin.local:8096");
    all.extend(at(SUBSONIC_SIGN_IN, "https://music.example"));
    let mut library = at(SUBSONIC_LIBRARY, "https://music.example");
    let albums = |x: &FixtureExchange| -> Vec<Value> {
        x.body.as_ref().unwrap()["subsonic-response"]["albumList2"]["album"]
            .as_array()
            .cloned()
            .unwrap_or_default()
    };
    let every: Vec<Value> = library
        .iter()
        .filter(|x| x.path.ends_with("getAlbumList2.view"))
        .flat_map(albums)
        .collect();
    library.retain(|x| {
        !x.path.ends_with("getAlbumList2.view")
            || x.query.get("offset").map(String::as_str) == Some("0")
    });
    for x in &mut library {
        if x.path.ends_with("getAlbumList2.view") {
            x.query.remove("size");
            x.body.as_mut().unwrap()["subsonic-response"]["albumList2"]["album"] =
                Value::Array(every.clone());
        }
    }
    all.extend(library);
    all
}

/// The account screens' calls (boards 14, 18 and 19): a server's own name and health,
/// what was contacted, a profile's picture, and signing out a profile that isn't open.
#[test]
fn account_screens_names_health_contacts_picture_and_sign_out() {
    let dir = temp_dir("account");
    let (core, _) = core_on_recording(&dir);
    let s = signed_in(&core);
    block(core.sync_library()).unwrap();

    core.rename_server(s.source_id, Some("  The   attic ".into()))
        .unwrap();
    assert_eq!(core.servers().unwrap()[0].name, "The attic");
    assert!(matches!(
        core.rename_server(s.source_id, Some("x".repeat(61))),
        Err(EncoreError::NotAllowed { .. })
    ));
    core.rename_server(s.source_id, None).unwrap();
    assert_ne!(core.servers().unwrap()[0].name, "The attic");

    // The recording holds no /Users/Me for this check or it answers: either way the
    // health and the problems agree.
    let health = block(core.check_server(s.source_id)).unwrap();
    assert_eq!(health.ok, core.server_problems().unwrap().is_empty());
    assert_eq!(health.ok, health.reason.is_none());

    let contacted = core.connections().unwrap();
    let server = contacted
        .iter()
        .find(|c| c.address == "http://jellyfin.local:8096")
        .expect("the media server is listed");
    assert!(server.count > 3);
    core.record_connection("https://tv.example:8008/secret/path?api_key=x".into());
    core.record_connection("file:///music/a.flac".into());
    let contacted = core.connections().unwrap();
    assert!(
        contacted
            .iter()
            .any(|c| c.address == "https://tv.example:8008")
    );
    assert!(contacted.iter().all(|c| !c.address.contains("secret")));
    assert!(contacted.iter().all(|c| !c.address.starts_with("file")));

    // Sync listening: on until turned off.
    assert!(core.sync_listening().unwrap());
    core.set_sync_listening(false).unwrap();
    assert!(!core.sync_listening().unwrap());
    core.set_sync_listening(true).unwrap();
    assert!(core.sync_listening().unwrap());

    // A picture of the profile's own, then the server's again.
    let png = dir.0.join("me.png");
    std::fs::write(&png, b"\x89PNG\r\n\x1a\nrest").unwrap();
    let path = png.to_string_lossy().into_owned();
    core.set_profile_avatar(s.profile_id.clone(), Some(path))
        .unwrap();
    let url = core.profiles().unwrap()[0].avatar_url.clone().unwrap();
    assert!(url.starts_with("file:") && url.ends_with(".png"), "{url}");
    let not_a_picture = dir.0.join("notes.txt");
    std::fs::write(&not_a_picture, b"hello").unwrap();
    assert!(matches!(
        core.set_profile_avatar(
            s.profile_id.clone(),
            Some(not_a_picture.to_string_lossy().into_owned())
        ),
        Err(EncoreError::NotAllowed { .. })
    ));
    core.set_profile_avatar(s.profile_id.clone(), None).unwrap();
    assert!(
        core.profiles().unwrap()[0]
            .avatar_url
            .as_ref()
            .is_none_or(|u| !u.starts_with("file:"))
    );

    // Signed out while closed: it stays, and asks to sign in again.
    core.close_profile().unwrap();
    block(core.sign_out_profile(
        s.profile_id.clone(),
        vec![SourceToken {
            source_id: s.source_id,
            token: s.token.clone(),
        }],
    ))
    .unwrap();
    let profiles = core.profiles().unwrap();
    assert_eq!(profiles.len(), 1);
    assert!(profiles[0].needs_sign_in);
}

#[test]
fn a_second_server_joins_the_profile_and_leaves_it() {
    let dir = temp_dir("two-servers");
    let t: Arc<dyn Transport> = Arc::new(FixtureTransport::new(both_servers()));
    let config = CoreConfig {
        data_dir: dir.0.to_string_lossy().into_owned(),
        device_id: "device-test".into(),
        device_name: "Test".into(),
        platform: "test".into(),
    };
    let core = EncoreCore::build(config, Duration::ZERO, 50, Some(t)).unwrap();
    let first = signed_in(&core);
    block(core.sync_library()).unwrap();
    let all = |core: &EncoreCore| core.songs(SongSort::Title, 0, 1000).unwrap();
    assert_eq!(all(&core).len(), 150);

    let added = block(core.add_server(
        OTHER.into(),
        "listener".into(),
        "correct horse battery".into(),
    ))
    .unwrap();
    assert_eq!(added.profile_id, first.profile_id);
    assert_ne!(added.source_id, first.source_id);
    assert_ne!(added.credential_key, first.credential_key);
    assert_eq!(core.current_profile(), Some(first.profile_id.clone()));
    assert_eq!(core.profiles().unwrap().len(), 1);
    assert_eq!(core.profiles().unwrap()[0].credentials.len(), 2);

    let synced = block(core.sync_library()).unwrap();
    assert_eq!(synced.len(), 2);
    assert!(core.server_problems().unwrap().is_empty());
    let both = all(&core);
    let theirs: Vec<&Song> = both
        .iter()
        .filter(|s| s.source_id == added.source_id)
        .collect();
    assert!(!theirs.is_empty());
    assert_eq!(both.len(), 150 + theirs.len());
    let rows = core.servers().unwrap();
    assert!(rows.len() == 2 && rows.iter().all(|r| r.signed_in));
    // Everything answers: nothing is out of reach.
    assert!(core.songs_out_of_reach().unwrap().is_empty());
    // Each song streams from its own server.
    let stream = core.stream_for(theirs[0].id, Network::Wifi).unwrap();
    assert!(stream.url.starts_with(OTHER), "{}", stream.url);
    assert!(
        core.stream_fallbacks(theirs[0].id, Network::Wifi)
            .unwrap()
            .is_empty()
    );

    // Opened again with both tokens, both are signed in; with one, the other is not.
    core.close_profile().unwrap();
    core.open_profile(
        first.profile_id.clone(),
        vec![SourceToken {
            source_id: first.source_id,
            token: first.token.clone(),
        }],
    )
    .unwrap();
    let rows = core.servers().unwrap();
    assert_eq!(rows.iter().filter(|r| r.signed_in).count(), 1);
    // The signed-out server's songs are out of reach; the others, and a song both
    // servers have, are not.
    let away = core.songs_out_of_reach().unwrap();
    assert!(!away.is_empty());
    let listed = all(&core);
    assert!(away.iter().all(|id| {
        listed
            .iter()
            .any(|s| s.id == *id && s.source_id == added.source_id)
    }));

    core.remove_server(added.source_id).unwrap();
    assert_eq!(all(&core).len(), 150);
    assert_eq!(core.servers().unwrap().len(), 1);
}
