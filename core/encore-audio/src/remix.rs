//! Channel conversion to the output device's channel count.
//!
//! Mono goes to the first two channels; stereo goes to one channel as the average; surround
//! (3 to 6 channels in the usual order: front left, front right, centre, LFE, back left, back
//! right) folds down to stereo with the centre and back channels at -3 dB, leaving out the
//! LFE. Any other pair copies the channels both have and leaves the rest silent.

use std::f32::consts::FRAC_1_SQRT_2;

/// Appends `input` (interleaved, `from` channels) to `out` as `to` channels.
pub(crate) fn remix(input: &[f32], from: usize, to: usize, out: &mut Vec<f32>) {
    let (from, to) = (from.max(1), to.max(1));
    if from == to {
        out.extend_from_slice(&input[..input.len() / from * from]);
        return;
    }
    out.reserve(input.len() / from * to);
    for frame in input.chunks_exact(from) {
        if from == 1 {
            let s = frame[0];
            out.push(s);
            if to >= 2 {
                out.push(s);
            }
            out.resize(out.len() + to.saturating_sub(2), 0.0);
        } else if to == 1 {
            out.push(frame.iter().sum::<f32>() / from as f32);
        } else if to == 2 {
            let (l, r) = to_stereo(frame);
            out.push(l);
            out.push(r);
        } else {
            out.extend((0..to).map(|c| frame.get(c).copied().unwrap_or(0.0)));
        }
    }
}

/// More than two channels folded to two.
fn to_stereo(f: &[f32]) -> (f32, f32) {
    const H: f32 = FRAC_1_SQRT_2;
    match f {
        [l, r, c] => ((l + H * c) / (1.0 + H), (r + H * c) / (1.0 + H)),
        [l, r, bl, br] => ((l + H * bl) / (1.0 + H), (r + H * br) / (1.0 + H)),
        [l, r, c, bl, br] | [l, r, c, _, bl, br] => (
            (l + H * c + H * bl) / (1.0 + 2.0 * H),
            (r + H * c + H * br) / (1.0 + 2.0 * H),
        ),
        _ => {
            // Seven or more: even channels to the left, odd to the right.
            let (mut l, mut r, mut nl, mut nr) = (0.0, 0.0, 0.0f32, 0.0f32);
            for (i, s) in f.iter().enumerate() {
                if i % 2 == 0 {
                    l += s;
                    nl += 1.0;
                } else {
                    r += s;
                    nr += 1.0;
                }
            }
            (l / nl.max(1.0), r / nr.max(1.0))
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn run(input: &[f32], from: usize, to: usize) -> Vec<f32> {
        let mut out = Vec::new();
        remix(input, from, to, &mut out);
        out
    }

    #[test]
    fn mono_goes_to_both_sides() {
        assert_eq!(run(&[0.5, -0.25], 1, 2), vec![0.5, 0.5, -0.25, -0.25]);
        assert_eq!(run(&[0.5], 1, 4), vec![0.5, 0.5, 0.0, 0.0]);
    }

    #[test]
    fn stereo_to_mono_is_the_average() {
        assert_eq!(run(&[1.0, 0.0, 0.5, 0.5], 2, 1), vec![0.5, 0.5]);
    }

    #[test]
    fn surround_folds_to_stereo_without_the_lfe() {
        // Only the LFE sounds: nothing reaches stereo.
        assert_eq!(run(&[0.0, 0.0, 0.0, 1.0, 0.0, 0.0], 6, 2), vec![0.0, 0.0]);
        // The same level on every channel stays at that level.
        let out = run(&[0.3; 6], 6, 2);
        assert!(
            (out[0] - 0.3).abs() < 1e-6 && (out[1] - 0.3).abs() < 1e-6,
            "{out:?}"
        );
    }

    #[test]
    fn the_same_count_passes_through() {
        assert_eq!(run(&[0.1, 0.2, 0.3, 0.4], 2, 2), vec![0.1, 0.2, 0.3, 0.4]);
        assert_eq!(run(&[0.1, 0.2, 0.3], 3, 4), vec![0.1, 0.2, 0.3, 0.0]);
    }
}
