//! What is recorded (listening.rs): Learn from my listening is the profile's and holds by
//! itself on every opening; Private listening sits on top of it and goes back to it; Guest
//! can't be made to record; Private ends on time with an event and survives a restart.

use super::*;

fn listening_events(events: &Events) -> Vec<ListeningState> {
    events
        .take()
        .into_iter()
        .filter(|e| e.kind == EventKind::ListeningChanged)
        .filter_map(|e| e.listening)
        .collect()
}

#[test]
fn learning_off_holds_by_itself_on_every_opening() {
    let dir = temp_dir("learning-off");
    let (core, events) = core_on_recording(&dir);
    let s = signed_in(&core);
    let st = core.set_learning(false).unwrap();
    assert_eq!(st.mode, ListeningMode::LearningOff);
    assert!(!st.learning);
    assert_eq!(listening_events(&events).last(), Some(&st));
    // Closed and opened again (as a switch does): still off, whatever the app re-applies.
    core.close_profile().unwrap();
    core.open_profile(s.profile_id.clone(), tokens_of(&s.profile_id))
        .unwrap();
    assert_eq!(
        core.listening_state().unwrap().mode,
        ListeningMode::LearningOff
    );
    let back = core.set_learning(true).unwrap();
    assert_eq!(back.mode, ListeningMode::Normal);
}

#[test]
fn private_goes_back_to_the_profiles_choice_and_learning_leaves_it_on() {
    let dir = temp_dir("private-choice");
    let (core, _) = core_on_recording(&dir);
    signed_in(&core);
    core.set_learning(false).unwrap();
    let on = core.set_private_listening(true).unwrap();
    assert_eq!(on.mode, ListeningMode::Private);
    assert!(on.private_ends_if_idle_utc_ms.is_some());
    // Turning learning on doesn't end Private.
    let st = core.set_learning(true).unwrap();
    assert!(st.private_listening && st.learning);
    core.set_learning(false).unwrap();
    // Private off goes back to the choice: learning off, not on.
    let off = core.set_private_listening(false).unwrap();
    assert_eq!(off.mode, ListeningMode::LearningOff);
    // The old call: LearningOff keeps Private as it is.
    core.set_private_listening(true).unwrap();
    core.set_listening_mode(ListeningMode::LearningOff).unwrap();
    assert!(core.listening_state().unwrap().private_listening);
}

#[test]
fn nothing_starts_recording_a_guest() {
    let dir = temp_dir("guest-mode");
    let (core, _) = core_on_recording(&dir);
    signed_in(&core);
    core.start_guest().unwrap();
    for mode in [
        ListeningMode::Normal,
        ListeningMode::Private,
        ListeningMode::LearningOff,
    ] {
        assert!(
            matches!(
                core.set_listening_mode(mode),
                Err(EncoreError::NotAllowed { .. })
            ),
            "{mode:?}"
        );
    }
    assert!(core.set_private_listening(true).is_err());
    assert!(core.set_learning(true).is_err());
    assert_eq!(core.listening_state().unwrap().mode, ListeningMode::Guest);
    core.end_guest().unwrap();
    assert_eq!(core.listening_state().unwrap().mode, ListeningMode::Normal);
}

#[test]
fn private_survives_a_restart_and_ends_on_time_with_an_event() {
    let dir = temp_dir("private-restart");
    let s = {
        let (core, _) = core_on_recording(&dir);
        let s = signed_in(&core);
        core.set_private_listening(true).unwrap();
        core.close_profile().unwrap();
        s
    };
    let (core, events) = core_on_recording(&dir);
    core.open_profile(s.profile_id.clone(), tokens_of(&s.profile_id))
        .unwrap();
    assert!(core.listening_state().unwrap().private_listening);
    // Two hours and a minute of silence (set as if it had passed).
    lock(&core.inner.profile().unwrap().playback)
        .unwrap()
        .private_last_activity_utc_ms = Some(now_ms() - tokens().private_ends_after_ms - 60_000);
    events.take();
    let st = core.listening_state().unwrap();
    assert_eq!(st.mode, ListeningMode::Normal);
    let sent = listening_events(&events);
    assert_eq!(sent.last().map(|s| s.mode), Some(ListeningMode::Normal));
    // And it doesn't come back at the next opening.
    core.close_profile().unwrap();
    core.open_profile(s.profile_id.clone(), tokens_of(&s.profile_id))
        .unwrap();
    assert!(!core.listening_state().unwrap().private_listening);
}

/// ADR android-0018: a play delivered afterwards (from a watch) is written once, and
/// never while nothing is recorded.
#[test]
fn a_play_delivered_later_is_written_once() {
    let dir = temp_dir("offline-play");
    let (core, _) = core_on_recording(&dir);
    signed_in(&core);
    block(core.sync_library()).unwrap();
    let song = core.songs(SongSort::Title, 0, 1).unwrap().remove(0);
    let then = 1_700_000_000_000;
    let record = |at: i64| core.record_offline_play(song.id, at, 60, 60_000, OfflineEnd::Finished);
    assert!(record(then).unwrap());
    assert!(!record(then).unwrap());
    core.set_private_listening(true).unwrap();
    assert!(!record(then + 100_000).unwrap());
    core.set_private_listening(false).unwrap();
    assert!(record(then + 100_000).unwrap());
    assert!(matches!(
        core.record_offline_play(-1, then, 0, 1, OfflineEnd::Skipped),
        Err(EncoreError::NotFound { .. })
    ));
    // Cleared: a play from before the Clear, delivered afterwards, stays gone; one made
    // after it counts.
    core.clear_listening_history().unwrap();
    assert!(!record(then + 200_000).unwrap());
    assert!(record(now_ms()).unwrap());
}

/// Section 21: songs added to a playlist while nothing is learned teach nothing.
#[test]
fn playlist_adds_while_nothing_is_learned_teach_nothing() {
    let dir = temp_dir("private-adds");
    let (core, _) = core_on_recording(&dir);
    signed_in(&core);
    block(core.sync_library()).unwrap();
    let songs: Vec<i64> = core
        .songs(SongSort::Title, 0, 6)
        .unwrap()
        .iter()
        .map(|s| s.id)
        .collect();
    let new_list = |two: &[i64]| {
        let target = DropTarget {
            kind: DropTargetKind::NewPlaylist,
            id: None,
        };
        core.add_to(target, two.to_vec(), None, false)
            .unwrap()
            .added
    };
    let learned = || {
        let p = core.inner.profile().unwrap();
        let adds = lock(&p.store).unwrap().playlist_adds().unwrap();
        adds.len()
    };
    core.set_private_listening(true).unwrap();
    assert_eq!(new_list(&songs[..2]), 2, "the songs are still added");
    core.set_private_listening(false).unwrap();
    core.set_learning(false).unwrap();
    new_list(&songs[2..4]);
    assert_eq!(learned(), 0);
    core.set_learning(true).unwrap();
    new_list(&songs[4..6]);
    assert_eq!(learned(), 2);
}
