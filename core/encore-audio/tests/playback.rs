//! The engine on generated tones, with its output taken by hand: what comes out is compared
//! sample for sample.

mod common;

use std::thread;
use std::time::Duration;

use common::*;
use encore_audio::{Engine, EngineConfig, Event, FailKind, Item, OutputFormat, OutputKind, Source};

/// Long enough for the decoder to have written a ready next song into its buffer.
fn settle() {
    thread::sleep(Duration::from_millis(150));
}

#[test]
fn a_file_plays_bit_for_bit_and_says_how_far_it_is() {
    let folder = Folder::new();
    let samples = tone(RATE as usize, RATE);
    let (engine, output, mut log) = manual(RATE);
    let ticket = engine.load(folder.item(7, &samples, RATE), true);
    assert_eq!(
        log.ready(ticket),
        Event::Ready {
            ticket,
            id: 7,
            duration_ms: Some(1_000)
        }
    );
    let mut out = output.pull(4_800, Duration::from_secs(5));
    log.wait(|e| {
        matches!(
            e,
            Event::Position {
                position_ms: 100,
                listened_ms: 100,
                ..
            }
        )
    });
    out.extend(drain(&output, &mut log, ticket));
    assert_same(&out, &samples, 0.0);
    let started = log.started_at(ticket).expect("started");
    let ended = log.ended_at(ticket).expect("ended");
    assert!(started < ended);
    assert_eq!(
        log.seen[ended],
        Event::Ended {
            ticket,
            id: 7,
            position_ms: 1_000,
            listened_ms: 1_000,
            crossfade_ms: 0
        }
    );
    let positions: Vec<i64> = log
        .seen
        .iter()
        .filter_map(|e| match e {
            Event::Position { position_ms, .. } => Some(*position_ms),
            _ => None,
        })
        .collect();
    assert!(!positions.is_empty());
    assert!(positions.is_sorted(), "{positions:?}");
    assert_eq!(engine.status(), None);
}

#[test]
fn the_next_song_follows_without_a_gap() {
    let folder = Folder::new();
    let whole = tone(2 * RATE as usize, RATE);
    // Not on any packet boundary.
    let (first, second) = whole.split_at(48_007 * 2);
    let (engine, output, mut log) = manual(RATE);
    let a = engine.load(folder.item(1, first, RATE), true);
    let b = engine
        .set_next(Some(folder.item(2, second, RATE)))
        .expect("a ticket");
    log.ready(a);
    log.ready(b);
    let out = drain(&output, &mut log, b);
    assert_same(&out, &whole, 0.0);
    let order = [
        log.started_at(a),
        log.ended_at(a),
        log.started_at(b),
        log.ended_at(b),
    ];
    assert!(
        order.iter().all(Option::is_some) && order.is_sorted(),
        "{:?}",
        log.seen
    );
}

#[test]
fn the_join_stays_smooth_when_the_rate_is_converted() {
    let folder = Folder::new();
    let whole = tone(2 * 44_100, 44_100);
    let (first, second) = whole.split_at(30_011 * 2);

    let (engine, output, mut log) = manual(RATE);
    let one = engine.load(folder.item(1, &whole, 44_100), true);
    log.ready(one);
    let reference = drain(&output, &mut log, one);
    assert_eq!(reference.len(), 2 * 2 * RATE as usize);

    let (engine, output, mut log) = manual(RATE);
    let a = engine.load(folder.item(2, first, 44_100), true);
    let b = engine
        .set_next(Some(folder.item(3, second, 44_100)))
        .expect("a ticket");
    log.ready(a);
    log.ready(b);
    let out = drain(&output, &mut log, b);
    assert_same(&out, &reference, 1e-6);
    assert!(log.ended_at(a) < log.started_at(b), "{:?}", log.seen);
}

#[test]
fn a_seek_goes_to_the_sample_both_ways() {
    let folder = Folder::new();
    let (engine, output, mut log) = manual(RATE);
    let ticket = engine.load(folder.item(1, &ramp(3 * RATE as usize), RATE), true);
    log.ready(ticket);
    assert_eq!(output.pull(4_800, Duration::from_secs(5)).len(), 9_600);

    for (to, frame) in [(2_000, 96_000), (500, 24_000)] {
        engine.seek(to);
        log.wait(|e| matches!(e, Event::Position { position_ms, .. } if *position_ms == to));
        let heard = output.pull(100, Duration::from_secs(5));
        assert_eq!(frame_of(heard[0]), frame, "seek to {to} ms");
        assert_eq!(frame_of(heard[198]), frame + 99);
        log.seen.clear();
    }

    let rest = drain(&output, &mut log, ticket);
    assert_eq!(rest.len() / 2, 3 * 48_000 - 24_000 - 100);
    let Some(Event::Ended {
        position_ms,
        listened_ms,
        ..
    }) = log.ended_at(ticket).map(|at| log.seen[at].clone())
    else {
        panic!("no end: {:?}", log.seen);
    };
    assert_eq!(position_ms, 3_000);
    // 100 ms, then 100 frames twice, then the last 2.5 s: seeks are not listening.
    assert!((2_595..=2_606).contains(&listened_ms), "{listened_ms}");
}

#[test]
fn a_song_can_start_part_way_and_paused() {
    let folder = Folder::new();
    let (engine, output, mut log) = manual(RATE);
    let mut item = folder.item(1, &ramp(3 * RATE as usize), RATE);
    item.start_ms = 2_500;
    let ticket = engine.load(item, false);
    log.ready(ticket);
    settle();
    assert!(output.render(480).iter().all(|s| *s == 0.0), "paused");
    let status = engine.status().expect("loaded");
    assert_eq!((status.position_ms, status.playing), (2_500, false));
    assert_eq!(log.started_at(ticket), None);
    engine.play();
    let heard = output.pull(4_800, Duration::from_secs(5));
    // The 5 ms fade in is over; each frame is where it should be.
    assert_eq!(frame_of(heard[2 * 1_000]), 120_000 + 1_000);
}

#[test]
fn volume_and_pause() {
    let folder = Folder::new();
    let (engine, output, mut log) = manual(RATE);
    engine.set_volume(0.5);
    let ticket = engine.load(folder.item(1, &level(2 * RATE as usize, 0.5), RATE), true);
    log.ready(ticket);
    let heard = output.pull(4_800, Duration::from_secs(5));
    assert!((heard[heard.len() - 1] - 0.0625).abs() < 1e-6);

    engine.pause();
    output.render(960);
    let still = engine.status().expect("loaded").position_ms;
    assert!(output.render(960).iter().all(|s| *s == 0.0));
    let status = engine.status().expect("loaded");
    assert_eq!((status.position_ms, status.playing), (still, false));

    engine.play();
    let heard = output.pull(960, Duration::from_secs(5));
    assert!((heard[heard.len() - 1] - 0.0625).abs() < 1e-6);
}

#[test]
fn replay_gain_is_applied_and_never_clips() {
    let folder = Folder::new();
    for (db, expect) in [(-6.0206, Some(0.25)), (12.0, None)] {
        let (engine, output, mut log) = manual(RATE);
        let mut item = folder.item(1, &level(4_800, 0.5), RATE);
        item.replay_gain_db = Some(db);
        let ticket = engine.load(item, true);
        log.ready(ticket);
        let out = drain(&output, &mut log, ticket);
        assert_eq!(out.len(), 9_600);
        match expect {
            Some(level) => assert!(out.iter().all(|s| (s - level).abs() < 1e-4)),
            None => assert!(out.iter().all(|s| *s > 0.95 && *s <= 1.0), "{}", out[0]),
        }
    }
}

#[test]
fn another_next_song_replaces_one_already_buffered() {
    let folder = Folder::new();
    let a_sound = level(RATE as usize, 0.1);
    let c_sound = level(RATE as usize / 2, 0.3);
    let (engine, output, mut log) = manual(RATE);
    let a = engine.load(folder.item(1, &a_sound, RATE), true);
    let b = engine
        .set_next(Some(folder.item(2, &level(RATE as usize, 0.2), RATE)))
        .expect("a ticket");
    log.ready(a);
    log.ready(b);
    settle();
    let c = engine
        .set_next(Some(folder.item(3, &c_sound, RATE)))
        .expect("a ticket");
    log.ready(c);
    let out = drain(&output, &mut log, c);
    assert_same(&out, &[a_sound, c_sound].concat(), 0.0);
    assert_eq!(log.started_at(b), None, "{:?}", log.seen);
}

#[test]
fn the_next_song_can_be_taken_away() {
    let folder = Folder::new();
    let a_sound = level(RATE as usize, 0.1);
    let (engine, output, mut log) = manual(RATE);
    let a = engine.load(folder.item(1, &a_sound, RATE), true);
    let b = engine
        .set_next(Some(folder.item(2, &level(RATE as usize, 0.2), RATE)))
        .expect("a ticket");
    log.ready(b);
    settle();
    assert_eq!(engine.set_next(None), None);
    settle();
    let out = drain(&output, &mut log, a);
    assert_same(&out, &a_sound, 0.0);
    assert_eq!(log.started_at(b), None);
}

#[test]
fn a_seek_after_the_join_was_buffered_keeps_both_songs() {
    let folder = Folder::new();
    let b_sound = level(RATE as usize / 2, 0.5);
    let (engine, output, mut log) = manual(RATE);
    let a = engine.load(folder.item(1, &ramp(2 * RATE as usize), RATE), true);
    let b = engine
        .set_next(Some(folder.item(2, &b_sound, RATE)))
        .expect("a ticket");
    log.ready(b);
    settle();
    output.pull(480, Duration::from_secs(5));
    engine.seek(1_500);
    log.wait(|e| matches!(e, Event::Position { ticket, position_ms: 1_500, .. } if *ticket == a));
    let out = drain(&output, &mut log, b);
    assert_eq!(out.len(), (24_000 + 24_000) * 2);
    assert_eq!(frame_of(out[0]), 72_000);
    assert_same(&out[48_000..], &b_sound, 0.0);
    assert!(log.ended_at(a) < log.started_at(b), "{:?}", log.seen);
}

#[test]
fn a_new_song_or_stop_ends_the_old_one_quietly() {
    let folder = Folder::new();
    let (engine, output, mut log) = manual(RATE);
    let a = engine.load(folder.item(1, &level(RATE as usize, 0.1), RATE), true);
    log.ready(a);
    output.pull(480, Duration::from_secs(5));
    let second = level(4_800, 0.2);
    let b = engine.load(folder.item(2, &second, RATE), true);
    log.ready(b);
    let out = drain(&output, &mut log, b);
    assert_same(&out, &second, 0.0);
    assert_eq!(log.ended_at(a), None);

    let c = engine.load(folder.item(3, &level(RATE as usize, 0.3), RATE), true);
    log.ready(c);
    engine.stop();
    settle();
    assert_eq!(engine.status(), None);
    assert!(output.pull(480, Duration::from_millis(50)).is_empty());
    assert_eq!(log.ended_at(c), None);
    assert_eq!(engine.set_next(None), None);
}

#[test]
fn what_cannot_be_played_says_why() {
    let folder = Folder::new();
    let (engine, output, mut log) = manual(RATE);
    let missing = Item::new(1, Source::from_address("no-such-folder/gone.flac", vec![]));
    let ticket = engine.load(missing.clone(), true);
    let event = log.wait(|e| matches!(e, Event::Failed { .. }));
    assert!(
        matches!(&event, Event::Failed { ticket: t, id: 1, failure, .. }
            if *t == ticket && failure.kind == FailKind::File),
        "{event:?}"
    );
    assert_eq!(engine.status(), None);

    log.seen.clear();
    let words = folder.file("words.flac", &b"no music here ".repeat(2_000));
    engine.load(Item::new(2, Source::File(words)), true);
    let event = log.wait(|e| matches!(e, Event::Failed { .. }));
    assert!(
        matches!(&event, Event::Failed { failure, .. } if failure.kind == FailKind::Unsupported),
        "{event:?}"
    );

    // A next song that can't open leaves the current one alone.
    let sound = level(RATE as usize, 0.1);
    let a = engine.load(folder.item(3, &sound, RATE), true);
    let next = engine.set_next(Some(missing)).expect("a ticket");
    let event = log.wait(|e| matches!(e, Event::NextFailed { .. }));
    assert!(matches!(event, Event::NextFailed { ticket, .. } if ticket == next));
    let out = drain(&output, &mut log, a);
    assert_same(&out, &sound, 0.0);
    assert!(log.ended_at(a).is_some());
}

#[test]
fn the_silent_output_plays_in_real_time() {
    let folder = Folder::new();
    let (listener, mut log) = Log::channel();
    let engine = Engine::new(
        EngineConfig::default(),
        OutputKind::Silent(OutputFormat::default()),
        listener,
    )
    .expect("an engine");
    let began = std::time::Instant::now();
    let ticket = engine.load(folder.item(1, &tone(24_000, 48_000), 48_000), true);
    let event = log.wait(|e| matches!(e, Event::Ended { .. }));
    assert!(began.elapsed() >= Duration::from_millis(400));
    assert_eq!(
        event,
        Event::Ended {
            ticket,
            id: 1,
            position_ms: 500,
            listened_ms: 500,
            crossfade_ms: 0
        }
    );
    assert!(log.started_at(ticket).is_some());
}

/// With or without a sound device the engine starts, says what it has, and stops.
#[test]
fn the_system_output_says_what_it_has() {
    let (listener, mut log) = Log::channel();
    let engine =
        Engine::new(EngineConfig::default(), OutputKind::System, listener).expect("an engine");
    log.wait(|e| matches!(e, Event::Output { .. }));
    drop(engine);
}

/// Needs a default output. CI runs it on Linux with ALSA's `null` device
/// (`--ignored`), which takes sound without a sound card.
#[test]
#[ignore = "needs a sound output (CI gives Linux a null one)"]
fn the_system_output_plays() {
    let folder = Folder::new();
    let (listener, mut log) = Log::channel();
    let engine =
        Engine::new(EngineConfig::default(), OutputKind::System, listener).expect("an engine");
    engine.set_volume(0.0);
    let ticket = engine.load(folder.item(1, &tone(24_000, 48_000), 48_000), true);
    let event = log.wait(|e| matches!(e, Event::Output { .. }));
    assert!(
        matches!(
            event,
            Event::Output {
                available: true,
                ..
            }
        ),
        "{event:?}"
    );
    log.wait(|e| matches!(e, Event::Ended { ticket: t, .. } if *t == ticket));
}
