//! Sample-rate conversion to the output device's rate: a windowed-sinc filter written here
//! (the plan allows no resampling crate). Good enough for music: 16 zero crossings each side,
//! a Blackman window, and a cut-off a little under the lower Nyquist frequency.
//!
//! Positions are exact integers: output frame `k` sits at input position `k * in / out`, so a
//! long song never drifts, and a stream of `n` input frames gives exactly
//! `ceil(n * out / in)` output frames once [`Resampler::finish`] has run. The engine uses that
//! to know the exact output frame where one song ends and the next begins.

/// Zero crossings of the sinc on each side, at the narrower of the two rates.
const ZERO_CROSSINGS: f64 = 16.0;
/// The filter's fractional positions; between two of them the coefficients are interpolated.
const PHASES: usize = 256;
/// The cut-off as a share of the lower of the two Nyquist frequencies.
const CUTOFF: f64 = 0.94;

pub(crate) struct Resampler {
    channels: usize,
    in_rate: u64,
    out_rate: u64,
    /// Taps on each side of the centre, in input frames.
    half: usize,
    /// `PHASES + 1` rows of `2 * half` coefficients.
    table: Vec<f32>,
    /// One interpolated row, reused for every output frame.
    coeffs: Vec<f32>,
    /// Input frames from `buf_start` on, interleaved.
    buf: Vec<f32>,
    buf_start: u64,
    /// Input frames received.
    in_total: u64,
    /// The next output frame.
    out_next: u64,
}

impl Resampler {
    pub(crate) fn new(in_rate: u32, out_rate: u32, channels: usize) -> Resampler {
        let in_rate = u64::from(in_rate.max(1));
        let out_rate = u64::from(out_rate.max(1));
        // Below 1 when the rate goes down: the filter then cuts at the output's Nyquist.
        let ratio = (out_rate as f64 / in_rate as f64).min(1.0);
        let cutoff = CUTOFF * ratio;
        let half = (ZERO_CROSSINGS / ratio).ceil() as usize;
        let taps = 2 * half;
        let mut table = vec![0f32; (PHASES + 1) * taps];
        for (p, row) in table.chunks_exact_mut(taps).enumerate() {
            let frac = p as f64 / PHASES as f64;
            let mut sum = 0.0;
            let mut values = vec![0f64; taps];
            for (i, v) in values.iter_mut().enumerate() {
                // Tap i weighs input frame (centre - half + 1 + i), at distance t from the
                // output's position.
                let t = frac + half as f64 - 1.0 - i as f64;
                *v = kernel(t, cutoff, half as f64);
                sum += *v;
            }
            for (r, v) in row.iter_mut().zip(values) {
                // Each row sums to one: a constant goes through unchanged.
                *r = (if sum.abs() > 1e-12 { v / sum } else { v }) as f32;
            }
        }
        Resampler {
            channels: channels.max(1),
            in_rate,
            out_rate,
            half,
            table,
            coeffs: vec![0f32; taps],
            buf: Vec::new(),
            buf_start: 0,
            in_total: 0,
            out_next: 0,
        }
    }

    /// Adds interleaved input frames and appends every output frame they make ready.
    pub(crate) fn process(&mut self, input: &[f32], out: &mut Vec<f32>) {
        let frames = input.len() / self.channels;
        self.buf.extend_from_slice(&input[..frames * self.channels]);
        self.in_total += frames as u64;
        self.produce(out, false);
    }

    pub(crate) fn in_rate(&self) -> u32 {
        self.in_rate as u32
    }

    /// Output frames still to come for the input received so far: what a following song
    /// (fed to the same resampler, for a gapless join) starts after.
    pub(crate) fn frames_owed(&self) -> u64 {
        let total = (u128::from(self.in_total) * u128::from(self.out_rate))
            .div_ceil(u128::from(self.in_rate)) as u64;
        total.saturating_sub(self.out_next)
    }

    /// The end of the stream: the last output frames, computed as if silence followed.
    pub(crate) fn finish(&mut self, out: &mut Vec<f32>) {
        self.produce(out, true);
    }

    /// The input position of output frame `k`: its whole input frame and the fraction after it.
    fn position(&self, k: u64) -> (u64, u64) {
        let num = u128::from(k) * u128::from(self.in_rate);
        let whole = (num / u128::from(self.out_rate)) as u64;
        let rem = (num % u128::from(self.out_rate)) as u64;
        (whole, rem)
    }

    fn produce(&mut self, out: &mut Vec<f32>, flushing: bool) {
        let ch = self.channels;
        let taps = 2 * self.half;
        loop {
            let (centre, rem) = self.position(self.out_next);
            if flushing {
                if centre >= self.in_total {
                    break;
                }
            } else if centre + self.half as u64 >= self.in_total {
                // Not enough input after this point yet.
                break;
            }
            let pos = rem as f64 / self.out_rate as f64 * PHASES as f64;
            let p = (pos as usize).min(PHASES - 1);
            let a = (pos - p as f64) as f32;
            let row0 = &self.table[p * taps..(p + 1) * taps];
            let row1 = &self.table[(p + 1) * taps..(p + 2) * taps];
            for ((c, r0), r1) in self.coeffs.iter_mut().zip(row0).zip(row1) {
                *c = r0 + (r1 - r0) * a;
            }
            let first = centre as i64 + 1 - self.half as i64;
            for channel in 0..ch {
                let mut acc = 0f32;
                for (i, k) in self.coeffs.iter().enumerate() {
                    let n = first + i as i64;
                    // Before the stream's first frame, or past its last: silence.
                    if n < self.buf_start as i64 || n >= self.in_total as i64 {
                        continue;
                    }
                    let at = (n as u64 - self.buf_start) as usize * ch + channel;
                    acc += self.buf[at] * k;
                }
                out.push(acc);
            }
            self.out_next += 1;
        }
        // Keep only the input the next output frame still needs.
        let (centre, _) = self.position(self.out_next);
        let keep_from = (centre + 1).saturating_sub(self.half as u64);
        if keep_from > self.buf_start {
            let drop = ((keep_from - self.buf_start) as usize).min(self.buf.len() / ch);
            self.buf.drain(..drop * ch);
            self.buf_start += drop as u64;
        }
    }
}

/// The windowed sinc at distance `t` (in input frames): a low-pass at `cutoff` (a share of the
/// input's Nyquist frequency), Blackman window over `-half..half`.
fn kernel(t: f64, cutoff: f64, half: f64) -> f64 {
    use std::f64::consts::PI;
    if t.abs() >= half {
        return 0.0;
    }
    let x = cutoff * t;
    let sinc = if x.abs() < 1e-9 {
        1.0
    } else {
        (PI * x).sin() / (PI * x)
    };
    let w = 0.42 + 0.5 * (PI * t / half).cos() + 0.08 * (2.0 * PI * t / half).cos();
    cutoff * sinc * w
}

/// Output frames that `in_frames` input frames become at the end of a stream.
#[cfg(test)]
pub(crate) fn out_frames(in_frames: u64, in_rate: u32, out_rate: u32) -> u64 {
    if in_rate == out_rate {
        return in_frames;
    }
    (u128::from(in_frames) * u128::from(out_rate)).div_ceil(u128::from(in_rate.max(1))) as u64
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::f64::consts::PI;

    fn sine(freq: f64, rate: u32, frames: usize) -> Vec<f32> {
        (0..frames)
            .map(|i| (0.5 * (2.0 * PI * freq * i as f64 / f64::from(rate)).sin()) as f32)
            .collect()
    }

    fn resample_all(input: &[f32], in_rate: u32, out_rate: u32, channels: usize) -> Vec<f32> {
        let mut r = Resampler::new(in_rate, out_rate, channels);
        let mut out = Vec::new();
        r.process(input, &mut out);
        r.finish(&mut out);
        out
    }

    /// The root-mean-square difference from the ideal sine, away from the two ends.
    fn error_from_ideal(out: &[f32], freq: f64, rate: u32) -> f64 {
        let edge = 200;
        let body = &out[edge..out.len() - edge];
        let sum: f64 = body
            .iter()
            .enumerate()
            .map(|(i, s)| {
                let t = (i + edge) as f64 / f64::from(rate);
                let ideal = 0.5 * (2.0 * PI * freq * t).sin();
                (f64::from(*s) - ideal).powi(2)
            })
            .sum();
        (sum / body.len() as f64).sqrt()
    }

    #[test]
    fn up_and_down_the_tone_stays_the_same_tone() {
        for (from, to) in [
            (44_100, 48_000),
            (48_000, 44_100),
            (22_050, 48_000),
            (96_000, 48_000),
            (8_000, 44_100),
        ] {
            let input = sine(1_000.0, from, from as usize);
            let out = resample_all(&input, from, to, 1);
            assert_eq!(
                out.len() as u64,
                out_frames(input.len() as u64, from, to),
                "{from} to {to}"
            );
            let err = error_from_ideal(&out, 1_000.0, to);
            assert!(err < 2e-3, "{from} to {to}: error {err}");
        }
    }

    #[test]
    fn the_length_is_exact() {
        assert_eq!(out_frames(30_870, 44_100, 48_000), 33_600);
        assert_eq!(out_frames(1, 44_100, 48_000), 2);
        assert_eq!(out_frames(441, 44_100, 48_000), 480);
        assert_eq!(out_frames(1_000, 48_000, 48_000), 1_000);
        for n in [1usize, 2, 17, 999, 4_410] {
            let out = resample_all(&vec![0.25; n], 44_100, 48_000, 1);
            assert_eq!(
                out.len() as u64,
                out_frames(n as u64, 44_100, 48_000),
                "{n} frames"
            );
        }
    }

    #[test]
    fn chunks_of_any_size_give_the_same_samples() {
        let input = sine(3_000.0, 44_100, 9_000);
        let whole = resample_all(&input, 44_100, 48_000, 1);
        let mut r = Resampler::new(44_100, 48_000, 1);
        let mut out = Vec::new();
        let mut at = 0;
        for size in [1usize, 7, 300, 1, 4_096].iter().cycle() {
            if at >= input.len() {
                break;
            }
            let end = (at + size).min(input.len());
            r.process(&input[at..end], &mut out);
            at = end;
        }
        r.finish(&mut out);
        assert_eq!(out.len(), whole.len());
        let worst = out
            .iter()
            .zip(&whole)
            .map(|(a, b)| (a - b).abs())
            .fold(0f32, f32::max);
        assert!(worst < 1e-6, "chunked output differs by {worst}");
    }

    #[test]
    fn channels_stay_apart() {
        let left = sine(500.0, 44_100, 4_410);
        let input: Vec<f32> = left.iter().flat_map(|s| [*s, 0.0]).collect();
        let out = resample_all(&input, 44_100, 48_000, 2);
        let right_peak = out
            .iter()
            .skip(1)
            .step_by(2)
            .fold(0f32, |m, s| m.max(s.abs()));
        let left_peak = out.iter().step_by(2).fold(0f32, |m, s| m.max(s.abs()));
        assert!(right_peak < 1e-6, "the silent channel got {right_peak}");
        assert!((left_peak - 0.5).abs() < 0.01, "left peak {left_peak}");
    }

    #[test]
    fn a_tone_above_the_new_nyquist_is_filtered_out() {
        // 30 kHz at 96 kHz would fold back to 18 kHz at 48 kHz without the filter.
        let input = sine(30_000.0, 96_000, 96_000);
        let out = resample_all(&input, 96_000, 48_000, 1);
        let body = &out[500..out.len() - 500];
        let rms =
            (body.iter().map(|s| f64::from(*s).powi(2)).sum::<f64>() / body.len() as f64).sqrt();
        let input_rms = 0.5 / 2f64.sqrt();
        let db = 20.0 * (rms / input_rms).log10();
        assert!(db < -40.0, "only {db:.1} dB down");
    }
}
