//! One mix's own actions (ADR core-0029): rename, other songs, and the quiet swap after
//! three early skips, through the public API on the Jellyfin recording.

use encore_store::PlayEventRecord;

use super::*;

/// A past year in the log becomes a capsule that opens like any mix.
#[test]
fn a_past_year_makes_a_time_capsule() {
    let dir = temp_dir("capsules");
    let (core, _) = core_on_recording(&dir);
    signed_in(&core);
    block(core.sync_library()).unwrap();
    assert!(core.time_capsules(false).unwrap().is_empty());
    let songs = core.songs(SongSort::Title, 0, 1000).unwrap();
    listen(&core, &[songs[0].id], 1);
    {
        let p = core.inner.profile().unwrap();
        let store = p.store.lock().unwrap();
        let first = store.recent_play_events(1).unwrap().remove(0);
        for (n, song) in songs.iter().take(60).enumerate() {
            let track = store.track(song.id).unwrap();
            store
                .insert_play_event(&PlayEventRecord {
                    id: format!("old-{n}"),
                    hlc: format!("old-{n}"),
                    song_key: track.song_key,
                    source_item_id: track.source_item_id,
                    started_utc_ms: first.started_utc_ms - 400 * 86_400_000 + n as i64 * 600_000,
                    listened_ms: track.duration_ms,
                    end_reason: "finished".into(),
                    signal: Some("finished".into()),
                    ..first.clone()
                })
                .unwrap();
        }
        *p.recs.lock().unwrap() = None;
    }
    let capsules = core.time_capsules(false).unwrap();
    let year = capsules
        .iter()
        .find(|c| c.mix_id.starts_with("capsule-year-"))
        .expect("a year capsule");
    assert_eq!(year.kind, MixKind::Capsule);
    let page = core.mix(year.mix_id.clone()).unwrap();
    assert!(page.songs.len() >= 10);
    assert!(matches!(
        core.refresh_mix(year.mix_id.clone()),
        Err(EncoreError::NotAllowed { .. })
    ));
}

#[test]
fn a_mix_can_be_renamed_and_refreshed_and_is_swapped_after_three_skips() {
    let dir = temp_dir("mix-actions");
    let (core, _) = core_on_recording(&dir);
    signed_in(&core);
    block(core.sync_library()).unwrap();
    let ids: Vec<i64> = core
        .songs(SongSort::Title, 0, 1000)
        .unwrap()
        .iter()
        .map(|s| s.id)
        .collect();
    listen(&core, &ids[..60], 60);
    let home = block(core.regenerate_mixes()).unwrap();
    let first = home.made_for_you.mixes[0].clone();
    let songs_of = |core: &EncoreCore| -> Vec<i64> {
        core.mix(first.mix_id.clone())
            .unwrap()
            .songs
            .iter()
            .map(|s| s.song.id)
            .collect()
    };

    // Rename: kept on the page, on Home and in a saved playlist; empty undoes it.
    core.rename_mix(first.mix_id.clone(), "  My   Own Name ".into())
        .unwrap();
    assert_eq!(
        core.mix(first.mix_id.clone()).unwrap().summary.title,
        "My Own Name"
    );
    let home = block(core.home()).unwrap();
    assert_eq!(home.made_for_you.mixes[0].title, "My Own Name");
    assert!(matches!(
        core.rename_mix(first.mix_id.clone(), "x".repeat(61)),
        Err(EncoreError::NotAllowed { .. })
    ));
    core.rename_mix(first.mix_id.clone(), String::new())
        .unwrap();
    assert_eq!(
        core.mix(first.mix_id.clone()).unwrap().summary.title,
        first.title
    );

    // Refresh: other songs, the same mix, the others untouched.
    let before = songs_of(&core);
    let page = core.refresh_mix(first.mix_id.clone()).unwrap();
    let after: Vec<i64> = page.songs.iter().map(|s| s.song.id).collect();
    assert_ne!(before, after);
    assert!(after.iter().any(|s| !before.contains(s)));
    assert_eq!(songs_of(&core), after);
    assert!(matches!(
        core.refresh_mix("mix-0-none".into()),
        Err(EncoreError::NotFound { .. })
    ));

    // Three early skips in a row inside the mix swap what is left of it.
    core.play(
        after.clone(),
        0,
        StartedFrom::Mix,
        Some(first.mix_id.clone()),
    )
    .unwrap();
    core.playback_started(core.queue().unwrap().current.unwrap().uid, 0)
        .unwrap();
    let queued = core.queue().unwrap();
    {
        let p = core.inner.profile().unwrap();
        let store = p.store.lock().unwrap();
        let open = store.recent_play_events(1).unwrap().remove(0);
        for (n, &id) in after.iter().enumerate().skip(1).take(3) {
            let song = store.track(id).unwrap();
            store
                .insert_play_event(&PlayEventRecord {
                    id: format!("skip-{n}"),
                    hlc: format!("skip-{n}"),
                    song_key: song.song_key,
                    source_item_id: song.source_item_id,
                    started_utc_ms: open.started_utc_ms - 20_000 * n as i64,
                    listened_ms: 5_000,
                    end_reason: "skipped".into(),
                    signal: Some("skippedUserPick".into()),
                    ..open.clone()
                })
                .unwrap();
        }
    }
    core.inner.swap_skipped_mix().unwrap();
    let swapped = core.queue().unwrap();
    assert_eq!(swapped.current, queued.current);
    assert_eq!(swapped.up_next.len(), queued.up_next.len());
    let old: Vec<i64> = queued.up_next.iter().map(|e| e.song.id).collect();
    let new: Vec<i64> = swapped.up_next.iter().map(|e| e.song.id).collect();
    assert_ne!(old, new, "what is left of the mix changed");
    assert!(swapped.up_next.iter().any(|e| e.chosen_by == ChosenBy::App));
}
