//! The 10-band equalizer, the Android app's own (docs/adr/android-0011, docs/adr/windows-0010):
//! ten peaking filters an octave apart, -12 to +12 dB, a preamp, headroom so the bands alone
//! never make the loudest part louder, and a peak limiter for the rest.
//!
//! It runs in the sound device's callback ([`crate::output`]), after the ring, so a change is
//! heard within one device buffer. Nothing there waits or allocates: the engine's calls work
//! out the filters and hand them over through [`EqSlot`], a sequence lock of plain atomics.
//! Off, or on and flat, the samples pass through untouched, bit for bit.

use std::f64::consts::{PI, SQRT_2};
use std::sync::atomic::{AtomicU64, Ordering, fence};

/// How many bands.
pub const EQ_BANDS: usize = 10;

/// The bands' centres: octaves of 1 kHz, from 31 Hz to 16 kHz.
pub const EQ_CENTERS_HZ: [f64; EQ_BANDS] = [
    31.25, 62.5, 125.0, 250.0, 500.0, 1_000.0, 2_000.0, 4_000.0, 8_000.0, 16_000.0,
];

/// Each band and the preamp move from -12 dB to +12 dB.
pub const EQ_MIN_DB: f64 = -12.0;
pub const EQ_MAX_DB: f64 = 12.0;

/// One octave wide: Q = 2^(1/2) / (2^1 - 1). Neighbouring bands meet near -3 dB.
const Q: f64 = SQRT_2;
/// A band this close to half the sample rate can't be drawn by a peaking filter: left out.
const NYQUIST_SHARE: f64 = 0.45;
/// A band at or below this is flat: no filter for it.
const FLAT_DB: f64 = 0.01;
/// Where the headroom check looks: 240 points from 20 Hz to 20 kHz.
const GRID_POINTS: usize = 240;
/// A change of settings crossfades from the old curve to the new over this long.
const SWAP_SECONDS: f64 = 0.03;
/// No sample leaves the equalizer above this (about -0.2 dBFS).
pub(crate) const CEILING: f64 = 0.977;
/// The limiter lets go over this long.
const RELEASE_SECONDS: f64 = 0.08;

/// What the listener chose: on or off, the ten band gains and the preamp, in dB.
#[derive(Debug, Clone, Copy, PartialEq)]
pub struct EqSettings {
    pub enabled: bool,
    pub gains_db: [f64; EQ_BANDS],
    pub preamp_db: f64,
}

impl Default for EqSettings {
    /// Off, every band at 0 dB.
    fn default() -> Self {
        EqSettings {
            enabled: false,
            gains_db: [0.0; EQ_BANDS],
            preamp_db: 0.0,
        }
    }
}

impl EqSettings {
    /// Off, or on with every band and the preamp at 0 dB: the sound is untouched.
    pub fn is_flat(&self) -> bool {
        !self.enabled
            || (self.gains_db.iter().all(|g| g.abs() < FLAT_DB) && self.preamp_db.abs() < FLAT_DB)
    }

    /// Every value within -12 to +12 dB; one that is not a number is 0.
    pub(crate) fn clean(self) -> EqSettings {
        let held = |db: f64| {
            if db.is_finite() {
                db.clamp(EQ_MIN_DB, EQ_MAX_DB)
            } else {
                0.0
            }
        };
        EqSettings {
            enabled: self.enabled,
            gains_db: self.gains_db.map(held),
            preamp_db: held(self.preamp_db),
        }
    }
}

/// A second-order filter's coefficients, normalised so a0 is 1.
#[derive(Debug, Clone, Copy, PartialEq, Default)]
pub(crate) struct Biquad {
    b0: f64,
    b1: f64,
    b2: f64,
    a1: f64,
    a2: f64,
}

impl Biquad {
    /// A peaking filter (R. Bristow-Johnson's Audio EQ Cookbook): `gain_db` at `hz`.
    pub(crate) fn peaking(hz: f64, gain_db: f64, rate: u32) -> Biquad {
        let a = 10f64.powf(gain_db / 40.0);
        let w0 = 2.0 * PI * hz / f64::from(rate);
        let alpha = w0.sin() / (2.0 * Q);
        let cw = w0.cos();
        let a0 = 1.0 + alpha / a;
        Biquad {
            b0: (1.0 + alpha * a) / a0,
            b1: -2.0 * cw / a0,
            b2: (1.0 - alpha * a) / a0,
            a1: -2.0 * cw / a0,
            a2: (1.0 - alpha / a) / a0,
        }
    }

    /// |H| at `hz`, as a plain ratio.
    pub(crate) fn magnitude(&self, hz: f64, rate: u32) -> f64 {
        let w = 2.0 * PI * hz / f64::from(rate);
        let (s1, c1) = w.sin_cos();
        let (s2, c2) = (2.0 * w).sin_cos();
        // H(e^jw) = (b0 + b1 e^-jw + b2 e^-2jw) / (1 + a1 e^-jw + a2 e^-2jw)
        let nr = self.b0 + self.b1 * c1 + self.b2 * c2;
        let ni = -(self.b1 * s1 + self.b2 * s2);
        let dr = 1.0 + self.a1 * c1 + self.a2 * c2;
        let di = -(self.a1 * s1 + self.a2 * s2);
        ((nr * nr + ni * ni) / (dr * dr + di * di)).sqrt()
    }
}

/// The filters for some settings at one sample rate, and the gain after them.
#[derive(Debug, Clone, Copy, PartialEq)]
pub(crate) struct Design {
    rate: u32,
    /// How many of `filters` do something.
    count: usize,
    filters: [Biquad; EQ_BANDS],
    /// The preamp less the headroom, as a ratio.
    gain: f64,
}

impl Design {
    /// None when the settings leave the sound as it is (off, or flat).
    pub(crate) fn new(settings: &EqSettings, rate: u32) -> Option<Design> {
        if settings.is_flat() || rate == 0 {
            return None;
        }
        let mut design = Design {
            rate,
            count: 0,
            filters: [Biquad::default(); EQ_BANDS],
            gain: 1.0,
        };
        for (hz, db) in EQ_CENTERS_HZ.iter().zip(settings.gains_db) {
            if db.abs() >= FLAT_DB && *hz < f64::from(rate) * NYQUIST_SHARE {
                design.filters[design.count] = Biquad::peaking(*hz, db, rate);
                design.count += 1;
            }
        }
        // When the bands lift the curve above 0 dB anywhere, all of it comes down by as much.
        let headroom = grid(rate)
            .map(|hz| design.bands_db(hz))
            .fold(0.0f64, f64::max);
        design.gain = db_to_gain(settings.preamp_db - headroom);
        Some(design)
    }

    /// The bands' response at `hz`, in dB, before the preamp and headroom.
    pub(crate) fn bands_db(&self, hz: f64) -> f64 {
        let ratio: f64 = self.filters[..self.count]
            .iter()
            .map(|f| f.magnitude(hz, self.rate))
            .product();
        20.0 * ratio.log10()
    }

    /// What is heard at `hz`, in dB: the bands, the preamp and the headroom.
    #[cfg(test)]
    pub(crate) fn response_db(&self, hz: f64) -> f64 {
        self.bands_db(hz) + 20.0 * self.gain.log10()
    }
}

fn db_to_gain(db: f64) -> f64 {
    10f64.powf(db / 20.0)
}

/// 240 frequencies, evenly spread on a log scale from 20 Hz to 20 kHz (or just under half the
/// sample rate).
fn grid(rate: u32) -> impl Iterator<Item = f64> {
    let top = (f64::from(rate) * 0.49).min(20_000.0);
    let lo = 20f64.log10();
    let hi = top.log10();
    (0..GRID_POINTS).map(move |i| 10f64.powf(lo + (hi - lo) * i as f64 / (GRID_POINTS - 1) as f64))
}

/// Words in an [`EqSlot`]: the rate, the filter count plus one (0: no design), the gain, then
/// five coefficients per band.
const WORDS: usize = 3 + EQ_BANDS * 5;

/// Hands a [`Design`] from the engine's calls to the device callback without a lock: a
/// sequence number that is odd while a write is under way, and the design in plain atomics.
pub(crate) struct EqSlot {
    sequence: AtomicU64,
    words: [AtomicU64; WORDS],
}

impl Default for EqSlot {
    fn default() -> Self {
        EqSlot::new()
    }
}

impl EqSlot {
    pub(crate) fn new() -> EqSlot {
        EqSlot {
            sequence: AtomicU64::new(0),
            words: std::array::from_fn(|_| AtomicU64::new(0)),
        }
    }

    /// The design for `rate` (None: leave the sound as it is). One writer at a time: the
    /// caller holds the settings' lock.
    pub(crate) fn publish(&self, rate: u32, design: Option<&Design>) {
        let mut words = [0u64; WORDS];
        words[0] = u64::from(rate);
        if let Some(d) = design {
            words[1] = d.count as u64 + 1;
            words[2] = d.gain.to_bits();
            for (i, f) in d.filters.iter().enumerate() {
                let at = 3 + i * 5;
                words[at] = f.b0.to_bits();
                words[at + 1] = f.b1.to_bits();
                words[at + 2] = f.b2.to_bits();
                words[at + 3] = f.a1.to_bits();
                words[at + 4] = f.a2.to_bits();
            }
        }
        let s = self.sequence.load(Ordering::Relaxed);
        self.sequence.store(s.wrapping_add(1), Ordering::Relaxed);
        fence(Ordering::Release);
        for (slot, word) in self.words.iter().zip(words) {
            slot.store(word, Ordering::Relaxed);
        }
        self.sequence.store(s.wrapping_add(2), Ordering::Release);
    }

    /// A design published since sequence `seen`: its sequence, its rate and the design. None
    /// when there is nothing new, or a write is under way (it is read on the next call).
    pub(crate) fn read(&self, seen: u64) -> Option<(u64, u32, Option<Design>)> {
        let before = self.sequence.load(Ordering::Acquire);
        if before == seen || before & 1 == 1 {
            return None;
        }
        let mut words = [0u64; WORDS];
        for (word, slot) in words.iter_mut().zip(&self.words) {
            *word = slot.load(Ordering::Relaxed);
        }
        fence(Ordering::Acquire);
        if self.sequence.load(Ordering::Relaxed) != before {
            return None;
        }
        let rate = u32::try_from(words[0]).unwrap_or(0);
        if words[1] == 0 {
            return Some((before, rate, None));
        }
        let mut design = Design {
            rate,
            count: (words[1] as usize - 1).min(EQ_BANDS),
            filters: [Biquad::default(); EQ_BANDS],
            gain: f64::from_bits(words[2]),
        };
        for (i, f) in design.filters.iter_mut().enumerate() {
            let at = 3 + i * 5;
            *f = Biquad {
                b0: f64::from_bits(words[at]),
                b1: f64::from_bits(words[at + 1]),
                b2: f64::from_bits(words[at + 2]),
                a1: f64::from_bits(words[at + 3]),
                a2: f64::from_bits(words[at + 4]),
            };
        }
        Some((before, rate, Some(design)))
    }
}

/// One curve's filters and their memory, per channel (transposed direct form II, in doubles).
struct Chain {
    design: Option<Design>,
    z1: Vec<f64>,
    z2: Vec<f64>,
}

impl Chain {
    fn new(channels: usize) -> Chain {
        Chain {
            design: None,
            z1: vec![0.0; EQ_BANDS * channels],
            z2: vec![0.0; EQ_BANDS * channels],
        }
    }

    fn count(&self) -> Option<usize> {
        self.design.as_ref().map(|d| d.count)
    }

    /// One sample of one channel through every band, then the gain. No design: as it is.
    fn run(&mut self, x: f64, channel: usize) -> f64 {
        let Some(d) = &self.design else {
            return x;
        };
        let mut y = x;
        let base = channel * EQ_BANDS;
        for (i, f) in d.filters[..d.count].iter().enumerate() {
            let k = base + i;
            let out = f.b0 * y + self.z1[k];
            self.z1[k] = f.b1 * y - f.a1 * out + self.z2[k];
            self.z2[k] = f.b2 * y - f.a2 * out;
            y = out;
        }
        y * d.gain
    }
}

/// Holds every sample under [`CEILING`]: an instant attack and an 80 ms release, linked
/// across channels.
struct Limiter {
    release: f64,
    gain: f64,
}

impl Limiter {
    fn new(rate: u32) -> Limiter {
        Limiter {
            release: (-1.0 / (RELEASE_SECONDS * f64::from(rate.max(1)))).exp(),
            gain: 1.0,
        }
    }

    /// The gain for a frame whose loudest sample is `peak`.
    fn next(&mut self, peak: f64) -> f64 {
        self.gain = 1.0 - (1.0 - self.gain) * self.release;
        if peak * self.gain > CEILING {
            self.gain = CEILING / peak;
        }
        self.gain
    }

    fn idle(&self) -> bool {
        self.gain >= 1.0 - 1e-6
    }
}

/// The equalizer as the device callback runs it. Made (and its memory sized) outside the
/// callback, for one output format; [`EqDsp::poll`] and [`EqDsp::process`] never allocate.
pub(crate) struct EqDsp {
    rate: u32,
    channels: usize,
    /// The slot's sequence last read.
    seen: u64,
    current: Chain,
    previous: Chain,
    /// Frames left of the change from `previous` to `current`.
    swap_left: usize,
    swap_frames: usize,
    limiter: Limiter,
    frame: Vec<f64>,
}

impl EqDsp {
    pub(crate) fn new(rate: u32, channels: usize) -> EqDsp {
        let channels = channels.max(1);
        EqDsp {
            rate,
            channels,
            seen: 0,
            current: Chain::new(channels),
            previous: Chain::new(channels),
            swap_left: 0,
            swap_frames: ((f64::from(rate) * SWAP_SECONDS) as usize).max(1),
            limiter: Limiter::new(rate),
            frame: vec![0.0; channels],
        }
    }

    /// Takes a new design from `slot`, if there is one for this rate.
    pub(crate) fn poll(&mut self, slot: &EqSlot) {
        let Some((sequence, rate, design)) = slot.read(self.seen) else {
            return;
        };
        self.seen = sequence;
        if rate == self.rate {
            self.set(design);
        }
    }

    /// The curve to sound like from now on: the old one hands over to it in 30 ms, keeping
    /// the filters' memory where the number of bands is the same, so a change never clicks.
    fn set(&mut self, design: Option<Design>) {
        if design == self.current.design {
            return;
        }
        std::mem::swap(&mut self.current, &mut self.previous);
        self.current.design = design;
        if self.current.count().is_some() && self.current.count() == self.previous.count() {
            self.current.z1.copy_from_slice(&self.previous.z1);
            self.current.z2.copy_from_slice(&self.previous.z2);
        } else {
            self.current.z1.fill(0.0);
            self.current.z2.fill(0.0);
        }
        self.swap_left = self.swap_frames;
    }

    /// Nothing to do: no curve, no change under way, the limiter at rest.
    fn bypassed(&self) -> bool {
        self.current.design.is_none() && self.swap_left == 0 && self.limiter.idle()
    }

    /// Interleaved frames in `samples`, in place.
    pub(crate) fn process(&mut self, samples: &mut [f32]) {
        if self.bypassed() {
            return;
        }
        for frame in samples.chunks_exact_mut(self.channels) {
            let w = if self.swap_left > 0 {
                1.0 - self.swap_left as f64 / self.swap_frames as f64
            } else {
                1.0
            };
            let mut peak = 0.0f64;
            for (c, s) in frame.iter().enumerate() {
                let x = f64::from(*s);
                let wet = self.current.run(x, c);
                let y = if self.swap_left > 0 {
                    let old = self.previous.run(x, c);
                    old + (wet - old) * w
                } else {
                    wet
                };
                self.frame[c] = y;
                peak = peak.max(y.abs());
            }
            if self.swap_left > 0 {
                self.swap_left -= 1;
                if self.swap_left == 0 {
                    self.previous.design = None;
                }
            }
            let g = self.limiter.next(peak);
            for (s, y) in frame.iter_mut().zip(&self.frame) {
                *s = (y * g) as f32;
            }
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    const RATE: u32 = 48_000;

    fn band(i: usize, db: f64) -> EqSettings {
        let mut s = EqSettings {
            enabled: true,
            ..EqSettings::default()
        };
        s.gains_db[i] = db;
        s
    }

    /// `seconds` of a sine at `hz`, the same in both channels.
    fn tone(hz: f64, amp: f64, seconds: f64) -> Vec<f32> {
        let frames = (f64::from(RATE) * seconds) as usize;
        (0..frames)
            .flat_map(|i| {
                let v = (amp * (2.0 * PI * hz * i as f64 / f64::from(RATE)).sin()) as f32;
                [v, v]
            })
            .collect()
    }

    /// Runs `samples` through an equalizer set to `settings`, as the device callback does.
    fn run(settings: &EqSettings, samples: &[f32]) -> Vec<f32> {
        let slot = EqSlot::new();
        slot.publish(RATE, Design::new(&settings.clean(), RATE).as_ref());
        let mut dsp = EqDsp::new(RATE, 2);
        dsp.poll(&slot);
        let mut out = samples.to_vec();
        // In device-sized pieces.
        for piece in out.chunks_mut(960) {
            dsp.process(piece);
        }
        out
    }

    /// The level of the second half (the filters have settled), in dB against `reference`.
    fn level_db(out: &[f32], reference: &[f32]) -> f64 {
        let rms = |a: &[f32]| {
            let half = &a[a.len() / 2..];
            (half.iter().map(|s| f64::from(*s).powi(2)).sum::<f64>() / half.len() as f64).sqrt()
        };
        20.0 * (rms(out) / rms(reference)).log10()
    }

    fn gain_at(hz: f64, settings: &EqSettings) -> f64 {
        let input = tone(hz, 0.25, 1.0);
        level_db(&run(settings, &input), &input)
    }

    #[test]
    fn a_peaking_filter_has_its_gain_at_its_centre_and_little_far_away() {
        for db in [-12.0, -6.0, 3.0, 12.0] {
            let f = Biquad::peaking(1_000.0, db, RATE);
            assert!((20.0 * f.magnitude(1_000.0, RATE).log10() - db).abs() < 0.01);
            assert!((20.0 * f.magnitude(62.5, RATE).log10()).abs() < 0.5);
        }
    }

    #[test]
    fn each_band_cuts_its_own_frequency_by_what_it_says() {
        for (i, hz) in EQ_CENTERS_HZ.iter().enumerate() {
            let measured = gain_at(*hz, &band(i, -9.0));
            assert!((measured + 9.0).abs() < 0.5, "band {hz} Hz: {measured} dB");
        }
    }

    #[test]
    fn a_cut_leaves_far_frequencies_alone() {
        let eq = band(5, -6.0);
        assert!((gain_at(1_000.0, &eq) + 6.0).abs() < 0.3);
        assert!(gain_at(62.5, &eq).abs() < 0.3);
        assert!(gain_at(16_000.0, &eq).abs() < 0.3);
    }

    #[test]
    fn a_six_decibel_boost_raises_its_centre_six_decibels_over_the_rest() {
        let eq = band(5, 6.0);
        let centre = gain_at(1_000.0, &eq);
        let low = gain_at(62.5, &eq);
        let high = gain_at(16_000.0, &eq);
        assert!((centre - low - 6.0).abs() < 0.3, "{centre} against {low}");
        assert!((centre - high - 6.0).abs() < 0.3, "{centre} against {high}");
        // Headroom: the whole curve comes down so the boosted band ends at 0 dB.
        assert!(centre.abs() < 0.3, "{centre}");
        assert!((low + 6.0).abs() < 0.3, "{low}");
    }

    #[test]
    fn the_preamp_moves_everything() {
        let eq = EqSettings {
            enabled: true,
            preamp_db: -6.0,
            ..EqSettings::default()
        };
        assert!((gain_at(250.0, &eq) + 6.0).abs() < 0.05);
        assert!((gain_at(8_000.0, &eq) + 6.0).abs() < 0.05);
    }

    #[test]
    fn the_curve_matches_what_is_heard() {
        // Android's Rock preset, with the preamp at -2 dB.
        let eq = EqSettings {
            enabled: true,
            gains_db: [5.0, 4.0, 2.0, -1.0, -2.0, -1.0, 1.0, 3.0, 4.0, 5.0],
            preamp_db: -2.0,
        };
        let design = Design::new(&eq, RATE).expect("a curve");
        for hz in [62.5, 500.0, 4_000.0] {
            assert!(
                (design.response_db(hz) - gain_at(hz, &eq)).abs() < 0.3,
                "{hz} Hz"
            );
        }
    }

    #[test]
    fn a_band_too_close_to_half_the_rate_is_left_out() {
        let design = Design::new(&band(9, 12.0), 32_000).expect("a design");
        assert_eq!(design.count, 0);
    }

    #[test]
    fn everything_up_at_full_scale_never_goes_over_the_ceiling() {
        let eq = EqSettings {
            enabled: true,
            gains_db: [12.0; EQ_BANDS],
            preamp_db: 12.0,
        };
        let input: Vec<f32> = tone(60.0, 1.0, 0.5)
            .into_iter()
            .zip(tone(5_000.0, 1.0, 0.5))
            .map(|(a, b)| a + b)
            .collect();
        let worst = run(&eq, &input).iter().fold(0.0f32, |m, s| m.max(s.abs()));
        assert!(f64::from(worst) <= CEILING + 1e-6, "loudest sample {worst}");
    }

    #[test]
    fn off_or_flat_is_bit_exact() {
        let mut seed = 11u32;
        let noise: Vec<f32> = (0..8_192)
            .map(|_| {
                seed = seed.wrapping_mul(1_664_525).wrapping_add(1_013_904_223);
                (seed >> 8) as f32 / (1 << 23) as f32 - 1.0
            })
            .collect();
        let off = EqSettings {
            enabled: false,
            gains_db: [6.0; EQ_BANDS],
            preamp_db: 6.0,
        };
        let flat = EqSettings {
            enabled: true,
            ..EqSettings::default()
        };
        for eq in [off, flat, EqSettings::default()] {
            let out = run(&eq, &noise);
            assert!(
                out.iter()
                    .zip(&noise)
                    .all(|(a, b)| a.to_bits() == b.to_bits()),
                "{eq:?}"
            );
        }
    }

    #[test]
    fn turning_it_off_comes_back_to_bit_exact() {
        let slot = EqSlot::new();
        let mut dsp = EqDsp::new(RATE, 2);
        let quiet = tone(300.0, 0.1, 0.1);
        let boost = EqSettings {
            enabled: true,
            gains_db: [6.0, 5.0, 4.0, 2.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0],
            preamp_db: 0.0,
        };
        slot.publish(RATE, Design::new(&boost, RATE).as_ref());
        dsp.poll(&slot);
        let mut a = quiet.clone();
        dsp.process(&mut a);
        assert_ne!(a, quiet);
        slot.publish(RATE, None);
        dsp.poll(&slot);
        // The 30 ms change back to off.
        let mut b = quiet.clone();
        dsp.process(&mut b);
        let mut c = quiet.clone();
        dsp.process(&mut c);
        assert_eq!(c, quiet);
    }

    #[test]
    fn a_change_while_playing_has_no_gap_and_no_click() {
        let slot = EqSlot::new();
        let mut dsp = EqDsp::new(RATE, 2);
        let (hz, amp) = (200.0, 0.5);
        let mut sound = tone(hz, amp, 0.5);
        let half = sound.len() / 2;
        let flat = EqSettings {
            enabled: true,
            ..EqSettings::default()
        };
        slot.publish(RATE, Design::new(&flat, RATE).as_ref());
        dsp.poll(&slot);
        dsp.process(&mut sound[..half]);
        slot.publish(RATE, Design::new(&band(3, -12.0), RATE).as_ref());
        dsp.poll(&slot);
        dsp.process(&mut sound[half..]);
        let left: Vec<f32> = sound.iter().step_by(2).copied().collect();
        // A sine's own biggest step from one sample to the next; a click or a gap is far bigger.
        let natural = 2.0 * PI * hz * amp / f64::from(RATE);
        let worst = left
            .windows(2)
            .map(|w| f64::from((w[1] - w[0]).abs()))
            .fold(0.0, f64::max);
        assert!(worst <= natural * 2.0, "step {worst} against {natural}");
        assert!(
            left[100..]
                .chunks(200)
                .all(|w| w.iter().fold(0.0f32, |m, s| m.max(s.abs())) > 0.05)
        );
    }

    #[test]
    fn a_design_for_another_rate_is_not_used() {
        let slot = EqSlot::new();
        slot.publish(44_100, Design::new(&band(5, -12.0), 44_100).as_ref());
        let mut dsp = EqDsp::new(RATE, 2);
        dsp.poll(&slot);
        let input = tone(1_000.0, 0.25, 0.05);
        let mut out = input.clone();
        dsp.process(&mut out);
        assert_eq!(out, input);
    }

    #[test]
    fn settings_are_held_to_the_range() {
        let wild = EqSettings {
            enabled: true,
            gains_db: [40.0, -40.0, f64::NAN, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0],
            preamp_db: f64::INFINITY,
        }
        .clean();
        assert_eq!(wild.gains_db[..3], [12.0, -12.0, 0.0]);
        assert_eq!(wild.preamp_db, 0.0);
    }
}
