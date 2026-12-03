//! ReplayGain, as the Android app applies it (docs/adr/android-0012): the core gives the gain
//! in dB, held to -24 to +12 dB, and a boosted song never clips.

/// The least and the most gain applied.
const MIN_DB: f64 = -24.0;
const MAX_DB: f64 = 12.0;
/// A boosted sample above this is eased toward full scale instead of cut off.
const KNEE: f32 = 0.95;

/// The factor for a gain in dB; 1 when there is none.
pub(crate) fn factor(db: Option<f64>) -> f32 {
    match db {
        Some(db) if db.is_finite() => 10f64.powf(db.clamp(MIN_DB, MAX_DB) / 20.0) as f32,
        _ => 1.0,
    }
}

/// Multiplies `samples` by `factor`. A factor of 1 leaves them bit for bit.
pub(crate) fn apply(samples: &mut [f32], factor: f32) {
    if factor == 1.0 {
        return;
    }
    for s in samples {
        let v = *s * factor;
        *s = if factor > 1.0 { limit(v) } else { v };
    }
}

/// Leaves `v` as it is up to 0.95 and eases what is above toward full scale.
pub(crate) fn limit(v: f32) -> f32 {
    let size = v.abs();
    if size <= KNEE {
        return v;
    }
    let room = 1.0 - KNEE;
    (KNEE + room * ((size - KNEE) / room).tanh()).copysign(v)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn decibels_become_factors_within_the_limits() {
        assert_eq!(factor(None), 1.0);
        assert_eq!(factor(Some(f64::NAN)), 1.0);
        assert_eq!(factor(Some(0.0)), 1.0);
        assert!((factor(Some(-6.0206)) - 0.5).abs() < 1e-4);
        assert_eq!(factor(Some(-90.0)), factor(Some(-24.0)));
        assert_eq!(factor(Some(40.0)), factor(Some(12.0)));
    }

    #[test]
    fn a_boost_never_clips_and_leaves_quiet_sound_exact() {
        let mut s = [0.1f32, -0.2, 0.9, -1.0, 0.0];
        let up = factor(Some(12.0));
        apply(&mut s, up);
        assert_eq!(s[0], 0.1 * up);
        assert_eq!(s[1], -0.2 * up);
        assert!(s[2] > KNEE && s[2] <= 1.0, "{s:?}");
        assert!(s[3] < -KNEE && s[3] >= -1.0, "{s:?}");
        assert_eq!(s[4], 0.0);
    }

    #[test]
    fn no_gain_changes_nothing() {
        let mut s = [0.999f32, -0.999];
        apply(&mut s, 1.0);
        assert_eq!(s, [0.999, -0.999]);
    }
}
