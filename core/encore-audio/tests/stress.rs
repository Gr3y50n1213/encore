//! Stress: many random runs of the engine's controls (load, queue the next song with or
//! without a crossfade, pause, seek, stop, equalizer, a device taking sound in odd amounts).
//! Through all of it the engine must not panic or stall, must end each song at most once,
//! must not fail a good file, and must not send a sample outside full scale. The runs are
//! seeded, so a failure names the run that repeats it.

mod common;

use std::collections::HashMap;
use std::sync::Arc;
use std::sync::mpsc::{RecvTimeoutError, channel};
use std::thread;
use std::time::Duration;

use common::*;
use encore_audio::{EQ_BANDS, EqSettings, Event, Item, ManualOutput};

const RUNS: u64 = 40;
const STEPS: usize = 120;
/// A run that takes longer than this has stalled.
const PATIENCE_PER_RUN: Duration = Duration::from_secs(90);

/// xorshift: the same numbers for the same seed, everywhere.
struct Rng(u64);

impl Rng {
    fn below(&mut self, n: u64) -> u64 {
        self.0 ^= self.0 << 13;
        self.0 ^= self.0 >> 7;
        self.0 ^= self.0 << 17;
        self.0 % n
    }

    fn pick<T: Copy>(&mut self, of: &[T]) -> T {
        of[self.below(of.len() as u64) as usize]
    }
}

/// Songs of different lengths, rates and loudness. The last is short and quiet, for the end
/// of a run.
fn songs(folder: &Folder) -> Vec<Item> {
    let mut id = 0;
    let mut songs = Vec::new();
    let mut add = |samples: Vec<f32>, rate: u32| {
        id += 1;
        songs.push(folder.item(id, &samples, rate));
    };
    for rate in [44_100u32, 48_000, 96_000] {
        for ms in [40u64, 900, 2_500, 9_000] {
            add(tone((u64::from(rate) * ms / 1000) as usize, rate), rate);
        }
    }
    // As loud as a file can be: crossfades and equalizer boosts must still stay in range.
    add(level(48_000 * 3, 1.0), RATE);
    add(level(48_000 * 4, -1.0), RATE);
    add(tone(48_000, RATE), RATE);
    songs
}

fn equalizer(rng: &mut Rng) -> EqSettings {
    let mut s = EqSettings {
        enabled: rng.below(4) != 0,
        ..EqSettings::default()
    };
    let flat = rng.below(5) == 0;
    for i in 0..EQ_BANDS {
        s.gains_db[i] = if flat {
            0.0
        } else {
            rng.below(25) as f64 - 12.0
        };
    }
    s.preamp_db = rng.below(25) as f64 - 12.0;
    s
}

fn in_range(sound: &[f32], seed: u64, step: usize) {
    if let Some(bad) = sound.iter().find(|s| !s.is_finite() || s.abs() > 1.0) {
        panic!("run {seed}, step {step}: a sample of {bad}");
    }
}

fn take(output: &ManualOutput, frames: usize, patience_ms: u64, seed: u64, step: usize) {
    let sound = output.pull(frames, Duration::from_millis(patience_ms));
    in_range(&sound, seed, step);
}

fn run(seed: u64, songs: &[Item]) {
    let mut rng = Rng(seed.wrapping_mul(0x9E37_79B9_7F4A_7C15) | 1);
    let (engine, output, mut log) = manual(RATE);
    let mut next_id = 1_000;
    let mut song = |rng: &mut Rng| {
        let mut item = songs[rng.below(songs.len() as u64) as usize].clone();
        next_id += 1;
        item.id = next_id;
        item
    };
    for step in 0..STEPS {
        match rng.below(20) {
            0..=3 => {
                let frames = 1 + rng.below(4_000) as usize;
                take(&output, frames, 3, seed, step);
            }
            4..=6 => {
                let frames = RATE as usize / 2 + rng.below(u64::from(RATE) * 3) as usize;
                take(&output, frames, 15, seed, step);
            }
            7 => {
                let item = song(&mut rng);
                engine.load(item, rng.below(5) != 0);
            }
            8..=10 => {
                let mut item = song(&mut rng);
                item.crossfade_ms =
                    rng.pick(&[0, 0, 500, 1_000, 1_500, 3_000, 8_000, 12_000, 60_000]);
                engine.set_next(Some(item));
            }
            11 => {
                engine.set_next(None);
            }
            12 => engine.pause(),
            13 => engine.play(),
            14 => engine.seek(rng.below(12_000) as i64),
            15 => {
                if rng.below(3) == 0 {
                    engine.stop();
                }
            }
            16 => engine.set_equalizer(equalizer(&mut rng)),
            17 => engine.set_volume(rng.below(11) as f32 / 10.0),
            _ => thread::sleep(Duration::from_millis(rng.below(12))),
        }
        in_range(&output.render(64), seed, step);
        log.poll();
    }

    // Whatever happened, a song loaded now plays to its end.
    engine.set_volume(1.0);
    let last = songs.last().expect("songs").clone();
    let ticket = engine.load(last, true);
    in_range(&drain(&output, &mut log, ticket), seed, STEPS);
    assert!(
        log.ended_at(ticket).is_some(),
        "run {seed}: the last song didn't end: {:?}",
        log.seen
    );

    let mut endings: HashMap<u64, usize> = HashMap::new();
    for e in &log.seen {
        match e {
            Event::Ended {
                ticket,
                position_ms,
                listened_ms,
                crossfade_ms,
                ..
            } => {
                *endings.entry(*ticket).or_default() += 1;
                assert!(
                    *position_ms >= 0 && *listened_ms >= 0 && *crossfade_ms >= 0,
                    "run {seed}: {e:?}"
                );
                assert!(*crossfade_ms <= 12_000, "run {seed}: {e:?}");
            }
            Event::Failed { .. } => panic!("run {seed}: a good file failed: {e:?}"),
            _ => {}
        }
    }
    if let Some((ticket, n)) = endings.iter().find(|(_, n)| **n > 1) {
        panic!(
            "run {seed}: ticket {ticket} ended {n} times: {:?}",
            log.seen
        );
    }
}

#[test]
fn random_control_sequences_never_stall_or_break_the_sound() {
    let folder = Folder::new();
    let songs = Arc::new(songs(&folder));
    for seed in 1..=RUNS {
        let (done, finished) = channel();
        let songs = Arc::clone(&songs);
        let worker = thread::spawn(move || {
            run(seed, &songs);
            let _ = done.send(());
        });
        match finished.recv_timeout(PATIENCE_PER_RUN) {
            Ok(()) => {}
            Err(RecvTimeoutError::Timeout) => panic!("run {seed} stalled"),
            Err(RecvTimeoutError::Disconnected) => {
                if let Err(e) = worker.join() {
                    std::panic::resume_unwind(e);
                }
            }
        }
    }
}
