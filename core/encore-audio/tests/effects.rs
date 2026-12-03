//! The equalizer and crossfade (docs/adr/windows-0010), through the engine on generated
//! sound, with the output taken by hand and compared sample for sample.

mod common;

use std::f64::consts::{FRAC_PI_2, TAU};
use std::thread;
use std::time::{Duration, Instant};

use common::*;
use encore_audio::{EQ_BANDS, Engine, EqSettings, Event, ManualOutput};

/// `frames` of a sine at `hz`, the same in both channels.
fn sine(frames: usize, hz: f64, amp: f64) -> Vec<f32> {
    (0..frames)
        .flat_map(|i| {
            let v = (amp * (TAU * hz * i as f64 / f64::from(RATE)).sin()) as f32;
            [v, v]
        })
        .collect()
}

/// RMS of `got` against `want`, in dB.
fn level_db(got: &[f32], want: &[f32]) -> f64 {
    let rms =
        |a: &[f32]| (a.iter().map(|s| f64::from(*s).powi(2)).sum::<f64>() / a.len() as f64).sqrt();
    20.0 * (rms(got) / rms(want)).log10()
}

fn band(i: usize, db: f64) -> EqSettings {
    let mut s = EqSettings {
        enabled: true,
        ..EqSettings::default()
    };
    s.gains_db[i] = db;
    s
}

/// Takes the sound a piece at a time, a few times faster than it plays, as a device would
/// (only faster), until `stop` (given whether the last piece was empty) says so.
fn paced(output: &ManualOutput, log: &mut Log, stop: impl Fn(&mut Log, bool) -> bool) -> Vec<f32> {
    let mut all = Vec::new();
    let until = Instant::now() + Duration::from_secs(60);
    loop {
        let part = output.pull(480, Duration::from_millis(20));
        let empty = part.is_empty();
        all.extend(part);
        if stop(log, empty) {
            return all;
        }
        assert!(Instant::now() < until, "no end: {:?}", log.seen);
        thread::sleep(Duration::from_millis(2));
    }
}

/// All the sound until the ticket's song is over.
fn to_end(output: &ManualOutput, log: &mut Log, ticket: u64) -> Vec<f32> {
    paced(output, log, |log, empty| empty && ended(log, ticket))
}

fn ended(log: &mut Log, ticket: u64) -> bool {
    log.find(|e| matches!(e, Event::Ended { ticket: t, .. } | Event::Failed { ticket: t, .. } if *t == ticket))
        .is_some()
}

/// The `Ended` event of a ticket: position, listened and crossfade.
fn end_of(log: &mut Log, ticket: u64) -> (i64, i64, i64) {
    match log.ended_at(ticket).map(|at| log.seen[at].clone()) {
        Some(Event::Ended {
            position_ms,
            listened_ms,
            crossfade_ms,
            ..
        }) => (position_ms, listened_ms, crossfade_ms),
        _ => panic!("no end: {:?}", log.seen),
    }
}

fn load_pair(
    engine: &Engine,
    folder: &Folder,
    a: &[f32],
    b: &[f32],
    crossfade_ms: i64,
) -> (u64, u64) {
    let first = engine.load(folder.item(1, a, RATE), true);
    let mut next = folder.item(2, b, RATE);
    next.crossfade_ms = crossfade_ms;
    let second = engine.set_next(Some(next)).expect("a ticket");
    (first, second)
}

#[test]
fn the_equalizer_is_heard_at_once_and_off_is_bit_exact_again() {
    let folder = Folder::new();
    let input = sine(3 * RATE as usize, 1_000.0, 0.25);
    let (engine, output, mut log) = manual(RATE);
    // 1 kHz is band 5: cut by 6 dB.
    engine.set_equalizer(band(5, -6.0));
    let ticket = engine.load(folder.item(1, &input, RATE), true);
    log.ready(ticket);
    let first = output.pull(RATE as usize / 2, Duration::from_secs(5));
    let n = first.len();
    let cut = level_db(&first[n / 2..], &input[n / 2..n]);
    assert!((cut + 6.0).abs() < 0.5, "{cut} dB");

    // Off: after the 30 ms hand-over, every sample is the song's own again.
    engine.set_equalizer(EqSettings::default());
    let change = output.pull(RATE as usize / 10, Duration::from_secs(5));
    let from = n + change.len();
    let after = output.pull(RATE as usize / 2, Duration::from_secs(5));
    assert_same(&after, &input[from..from + after.len()], 0.0);
}

#[test]
fn the_equalizer_moves_its_own_band_and_leaves_far_tones_alone() {
    let folder = Folder::new();
    for (hz, db, want) in [
        (1_000.0, -6.0, -6.0),
        (62.5, -6.0, 0.0),
        (16_000.0, -6.0, 0.0),
    ] {
        let input = sine(RATE as usize, hz, 0.25);
        let (engine, output, mut log) = manual(RATE);
        engine.set_equalizer(band(5, db));
        let ticket = engine.load(folder.item(1, &input, RATE), true);
        log.ready(ticket);
        let out = drain(&output, &mut log, ticket);
        let half = out.len() / 2;
        let got = level_db(&out[half..], &input[half..]);
        assert!((got - want).abs() < 0.3, "{hz} Hz: {got} dB");
    }
    // A boost: headroom brings the whole curve down, and the band stands 6 dB above the rest.
    let mut levels = Vec::new();
    for hz in [1_000.0, 62.5] {
        let input = sine(RATE as usize, hz, 0.25);
        let (engine, output, mut log) = manual(RATE);
        engine.set_equalizer(band(5, 6.0));
        let ticket = engine.load(folder.item(1, &input, RATE), true);
        log.ready(ticket);
        let out = drain(&output, &mut log, ticket);
        let half = out.len() / 2;
        levels.push(level_db(&out[half..], &input[half..]));
    }
    assert!((levels[0] - levels[1] - 6.0).abs() < 0.3, "{levels:?}");
    assert!(levels[0] <= 0.3, "{levels:?}");
}

#[test]
fn everything_up_never_clips() {
    let folder = Folder::new();
    let loud: Vec<f32> = sine(RATE as usize, 60.0, 0.5)
        .iter()
        .zip(sine(RATE as usize, 5_000.0, 0.5))
        .map(|(a, b)| a + b)
        .collect();
    let (engine, output, mut log) = manual(RATE);
    engine.set_equalizer(EqSettings {
        enabled: true,
        gains_db: [12.0; EQ_BANDS],
        preamp_db: 12.0,
    });
    let ticket = engine.load(folder.item(1, &loud, RATE), true);
    log.ready(ticket);
    let out = drain(&output, &mut log, ticket);
    let worst = out.iter().fold(0.0f32, |m, s| m.max(s.abs()));
    assert!(worst <= 0.977 + 1e-6, "loudest sample {worst}");
}

#[test]
fn a_crossfade_mixes_the_end_of_one_song_into_the_start_of_the_next() {
    let folder = Folder::new();
    let (a_level, b_level) = (0.4f32, 0.2f32);
    let (a_frames, b_frames) = (6 * RATE as usize, 4 * RATE as usize);
    let (engine, output, mut log) = manual(RATE);
    let (a, b) = load_pair(
        &engine,
        &folder,
        &level(a_frames, a_level),
        &level(b_frames, b_level),
        2_000,
    );
    log.ready(a);
    log.ready(b);
    let out = to_end(&output, &mut log, b);
    let frames = out.len() / 2;
    // Both songs whole, less the overlap.
    let overlap = a_frames + b_frames - frames;
    assert!(
        (RATE as usize..=2 * RATE as usize).contains(&overlap),
        "overlap {overlap} frames"
    );
    let lead = a_frames - overlap;
    assert_same(&out[..lead * 2], &level(lead, a_level), 0.0);
    // Equal power: the first song falls as the second rises.
    for k in 0..overlap {
        let x = k as f64 / overlap as f64 * FRAC_PI_2;
        let want = b_level * x.sin() as f32 + a_level * x.cos() as f32;
        for c in 0..2 {
            let got = out[(lead + k) * 2 + c];
            assert!(
                (got - want).abs() < 1e-6,
                "frame {k} of the overlap: {got} instead of {want}"
            );
        }
    }
    assert_same(
        &out[(lead + overlap) * 2..],
        &level(b_frames - overlap, b_level),
        0.0,
    );

    // The first song ends once, as the second starts, played to its end.
    let (position, listened, crossfade) = end_of(&mut log, a);
    assert_eq!(crossfade, (overlap * 1_000 / RATE as usize) as i64);
    assert!((5_999..=6_000).contains(&position), "{position}");
    assert!((5_999..=6_000).contains(&listened), "{listened}");
    assert_eq!(
        log.seen
            .iter()
            .filter(|e| matches!(e, Event::Ended { ticket, .. } if *ticket == a))
            .count(),
        1
    );
    assert!(log.ended_at(a) < log.started_at(b), "{:?}", log.seen);
    let (position, _, crossfade) = end_of(&mut log, b);
    assert_eq!((position, crossfade), (4_000, 0));
}

#[test]
fn without_a_crossfade_the_join_stays_gapless_and_bit_exact() {
    let folder = Folder::new();
    let whole = tone(5 * RATE as usize, RATE);
    // Not on any packet boundary.
    let (first, second) = whole.split_at((3 * RATE as usize + 7) * 2);
    let (engine, output, mut log) = manual(RATE);
    // A crossfade asked for, then not (the next song turned out to be the album's next).
    let (a, faded) = load_pair(&engine, &folder, first, second, 1_500);
    log.ready(faded);
    thread::sleep(Duration::from_millis(150));
    let b = engine
        .set_next(Some(folder.item(3, second, RATE)))
        .expect("a ticket");
    log.ready(b);
    let out = to_end(&output, &mut log, b);
    assert_same(&out, &whole, 0.0);
    assert_eq!(end_of(&mut log, a).2, 0);
    assert_eq!(log.started_at(faded), None);
}

#[test]
fn taking_back_a_song_that_began_to_fade_in_gives_the_first_its_end_back() {
    let folder = Folder::new();
    let a_sound = level(6 * RATE as usize, 0.4);
    let c_sound = level(RATE as usize, 0.3);
    let (engine, output, mut log) = manual(RATE);
    let (a, b) = load_pair(
        &engine,
        &folder,
        &a_sound,
        &level(4 * RATE as usize, 0.2),
        2_000,
    );
    log.ready(a);
    log.ready(b);
    thread::sleep(Duration::from_millis(150));
    // A second and a half heard: the first song has been decoded to its end, and the second
    // has begun to fade in over it, in the buffer.
    let mut out = Vec::new();
    while out.len() < 3 * RATE as usize {
        out.extend(output.pull(480, Duration::from_secs(5)));
        thread::sleep(Duration::from_millis(2));
    }
    thread::sleep(Duration::from_millis(150));
    let c = engine
        .set_next(Some(folder.item(3, &c_sound, RATE)))
        .expect("a ticket");
    log.ready(c);
    out.extend(to_end(&output, &mut log, c));
    assert_same(&out, &[a_sound, c_sound].concat(), 0.0);
    assert_eq!(end_of(&mut log, a), (6_000, 6_000, 0));
    assert_eq!(log.started_at(b), None, "{:?}", log.seen);
}

#[test]
fn a_seek_during_the_fade_ends_it_and_the_new_song_plays_at_full() {
    let folder = Folder::new();
    let b_sound = level(4 * RATE as usize, 0.2);
    let (engine, output, mut log) = manual(RATE);
    let (a, b) = load_pair(
        &engine,
        &folder,
        &level(6 * RATE as usize, 0.4),
        &b_sound,
        2_000,
    );
    log.ready(a);
    log.ready(b);
    paced(&output, &mut log, |log, _| ended(log, a));
    assert!(end_of(&mut log, a).2 >= 1_000, "{:?}", log.seen);
    engine.seek(1_000);
    log.wait(|e| matches!(e, Event::Position { ticket, position_ms: 1_000, .. } if *ticket == b));
    let heard = output.pull(4_800, Duration::from_secs(5));
    assert_same(&heard, &b_sound[..heard.len()], 0.0);
}
