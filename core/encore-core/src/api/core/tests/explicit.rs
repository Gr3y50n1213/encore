//! Hide explicit songs (ADR core-0026) through the public API, on the Jellyfin recording
//! with one song marked by hand (Jellyfin itself has no mark): every list, search, the
//! queue, single-song calls and Home leave it out; turning the filter off needs the PIN.

use super::*;

fn ids(list: &[Song]) -> Vec<i64> {
    list.iter().map(|s| s.id).collect()
}

#[test]
fn hidden_explicit_songs_never_show_or_play() {
    let dir = temp_dir("explicit");
    let (core, _) = core_on_recording(&dir);
    let s = signed_in(&core);
    block(core.sync_library()).unwrap();
    let album = core
        .albums(AlbumSort::Title, 0, 1000)
        .unwrap()
        .into_iter()
        .find(|a| a.song_count >= 3)
        .expect("an album of three songs or more");
    let songs = core.album(album.id).unwrap().songs;
    let marked = songs[1].clone();
    let shown = songs[0].clone();

    // Nothing is hidden before the filter is on, whatever the marks say.
    {
        let p = core.inner.profile().unwrap();
        let store = p.store.lock().unwrap();
        let key = store.track(marked.id).unwrap().song_key;
        store
            .set_explicit_mark(marked.source_id, &key, true)
            .unwrap();
    }
    let f = core.explicit_filter().unwrap();
    assert!(!f.hide_explicit);
    assert_eq!(f.marked_songs, 1);
    let jf = &f.sources[0];
    assert!(!jf.can_mark, "Jellyfin has no explicit mark");
    assert!(jf.note.as_deref().unwrap().contains("no explicit mark"));
    assert!(ids(&core.album(album.id).unwrap().songs).contains(&marked.id));

    // The marked song is playing when the filter goes on: it gives way at once.
    let all = ids(&songs);
    core.play(all.clone(), 1, StartedFrom::Album, None).unwrap();
    core.playback_started(core.queue().unwrap().current.unwrap().uid, 0)
        .unwrap();
    let f = core.set_hide_explicit(true, None).unwrap();
    assert!(f.hide_explicit);
    let q = core.queue().unwrap();
    let in_queue: Vec<i64> = q
        .history
        .iter()
        .chain(q.current.iter())
        .chain(q.up_next.iter())
        .chain(q.autoplay.iter())
        .map(|e| e.song.id)
        .collect();
    assert!(!in_queue.contains(&marked.id), "{in_queue:?}");
    assert_ne!(q.current.as_ref().map(|e| e.song.id), Some(marked.id));

    // Lists and search leave it out.
    let detail = core.album(album.id).unwrap();
    assert!(!ids(&detail.songs).contains(&marked.id));
    assert_eq!(detail.album.song_count as usize, songs.len() - 1);
    assert!(!ids(&core.songs(SongSort::Title, 0, 100_000).unwrap()).contains(&marked.id));
    let found = core.search(marked.title.clone()).unwrap();
    assert!(!ids(&found.songs).contains(&marked.id));
    assert!(
        found
            .top
            .and_then(|t| t.song)
            .is_none_or(|t| t.id != marked.id)
    );
    let home = block(core.home()).unwrap();
    for shelf in [
        &home.recently_played,
        &home.recently_added,
        &home.most_played,
    ] {
        assert!(!ids(shelf).contains(&marked.id));
    }

    // Single-song calls refuse it; adding it does nothing; a tap on it is refused.
    let refused = |r: Result<QueueState, EncoreError>| {
        assert!(matches!(r, Err(EncoreError::NotAllowed { .. })), "{r:?}");
    };
    assert!(matches!(
        core.stream_for(marked.id, Network::Wifi),
        Err(EncoreError::NotAllowed { .. })
    ));
    assert!(matches!(
        core.song(marked.id),
        Err(EncoreError::NotAllowed { .. })
    ));
    assert!(block(core.lyrics(marked.id)).unwrap().is_none());
    refused(core.play(all.clone(), 1, StartedFrom::Album, None));
    refused(core.play_next(vec![marked.id]));
    refused(core.add_to_up_next(vec![marked.id]));
    let q = core.play(all.clone(), 0, StartedFrom::Album, None).unwrap();
    assert_eq!(q.current.unwrap().song.id, shown.id);
    assert!(q.up_next.iter().all(|e| e.song.id != marked.id));
    assert!(core.stream_for(shown.id, Network::Wifi).is_ok());

    // It stays hidden after the profile opens again.
    core.close_profile().unwrap();
    core.open_profile(s.profile_id.clone(), tokens_of(&s.profile_id))
        .unwrap();
    assert!(core.explicit_filter().unwrap().hide_explicit);
    assert!(!ids(&core.album(album.id).unwrap().songs).contains(&marked.id));

    // With a PIN, turning it off needs the PIN; a wrong one is refused.
    core.set_profile_pin(s.profile_id.clone(), "2468".into())
        .unwrap();
    assert!(core.explicit_filter().unwrap().pin_needed_to_turn_off);
    assert!(matches!(
        core.set_hide_explicit(false, None),
        Err(EncoreError::NotAllowed { .. })
    ));
    assert!(matches!(
        core.set_hide_explicit(false, Some("1111".into())),
        Err(EncoreError::NotAllowed { .. })
    ));
    assert!(core.explicit_filter().unwrap().hide_explicit);
    let f = core.set_hide_explicit(false, Some("2468".into())).unwrap();
    assert!(!f.hide_explicit);
    assert!(ids(&core.album(album.id).unwrap().songs).contains(&marked.id));
    assert!(core.stream_for(marked.id, Network::Wifi).is_ok());
}
