//! The device's side of the ring: the equalizer, volume and pause are applied here, so they are
//! heard at once. Nothing here waits or allocates: it runs inside the sound device's callback.

use std::sync::atomic::{AtomicBool, AtomicU32, Ordering};
use std::sync::{Arc, Mutex};
use std::time::{Duration, Instant};

use crate::engine::lock;
use crate::eq::{Design, EqDsp, EqSettings, EqSlot};
use crate::ring::Ring;

/// Pause and volume changes are spread over this long, so they don't click.
const RAMP_SECONDS: f32 = 0.005;

/// A sample rate and channel count the engine renders for.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct OutputFormat {
    pub rate: u32,
    pub channels: u16,
}

impl Default for OutputFormat {
    fn default() -> Self {
        OutputFormat {
            rate: 48_000,
            channels: 2,
        }
    }
}

struct Mixer {
    ring: Arc<Ring>,
    format: OutputFormat,
    /// 0 paused, 1 playing, between while changing.
    fade: f32,
    /// The gain applied now.
    gain: f32,
    eq: EqDsp,
}

/// What the device callback takes sound from.
pub(crate) struct Sink {
    paused: AtomicBool,
    /// The target gain, as `f32` bits.
    gain: AtomicU32,
    mixer: Mutex<Mixer>,
    /// The equalizer's filters on their way to the callback.
    eq_slot: EqSlot,
    /// The listener's equalizer settings and the output's rate. Only the engine's calls take
    /// this lock, never the callback.
    eq_settings: Mutex<(EqSettings, u32)>,
}

impl Sink {
    pub(crate) fn new(ring: Arc<Ring>, format: OutputFormat) -> Sink {
        Sink {
            paused: AtomicBool::new(false),
            gain: AtomicU32::new(1f32.to_bits()),
            mixer: Mutex::new(Mixer {
                ring,
                format,
                fade: 1.0,
                gain: 1.0,
                eq: EqDsp::new(format.rate, usize::from(format.channels)),
            }),
            eq_slot: EqSlot::new(),
            eq_settings: Mutex::new((EqSettings::default(), format.rate)),
        }
    }

    /// The equalizer from now on: heard from the device's next buffer.
    pub(crate) fn set_equalizer(&self, settings: EqSettings) {
        let mut kept = lock(&self.eq_settings);
        kept.0 = settings.clean();
        let (settings, rate) = *kept;
        self.eq_slot
            .publish(rate, Design::new(&settings, rate).as_ref());
    }

    pub(crate) fn is_paused(&self) -> bool {
        self.paused.load(Ordering::Acquire)
    }

    pub(crate) fn set_paused(&self, paused: bool) {
        self.paused.store(paused, Ordering::Release);
    }

    /// A new song: playing or paused at once, with no fade.
    pub(crate) fn start(&self, play: bool) {
        self.set_paused(!play);
        if let Ok(mut m) = self.mixer.lock() {
            m.fade = if play { 1.0 } else { 0.0 };
        }
    }

    /// `level` is the volume control's position, 0 to 1; the gain follows its cube, which
    /// sounds even along the control.
    pub(crate) fn set_volume(&self, level: f32) {
        let level = if level.is_finite() {
            level.clamp(0.0, 1.0)
        } else {
            1.0
        };
        self.gain
            .store((level * level * level).to_bits(), Ordering::Release);
    }

    /// A new ring and format (the output device changed).
    pub(crate) fn replace(&self, ring: Arc<Ring>, format: OutputFormat) {
        // Made here, so the callback never allocates.
        let eq = EqDsp::new(format.rate, usize::from(format.channels));
        if let Ok(mut m) = self.mixer.lock() {
            m.ring = ring;
            m.format = format;
            m.eq = eq;
        }
        // The equalizer's filters again, for the new rate.
        let mut kept = lock(&self.eq_settings);
        kept.1 = format.rate;
        let (settings, rate) = *kept;
        self.eq_slot
            .publish(rate, Design::new(&settings, rate).as_ref());
    }

    pub(crate) fn format(&self) -> OutputFormat {
        self.mixer.lock().map(|m| m.format).unwrap_or_default()
    }

    /// Fills `out` (interleaved, in `format`), with silence where there is nothing to play.
    /// Returns the frames taken from the ring.
    pub(crate) fn render(&self, out: &mut [f32], format: OutputFormat) -> usize {
        out.fill(0.0);
        // Taken only for a moment by the engine; never waited for here.
        let Ok(mut m) = self.mixer.try_lock() else {
            return 0;
        };
        if m.format != format {
            return 0;
        }
        m.eq.poll(&self.eq_slot);
        let channels = usize::from(format.channels.max(1));
        let paused = self.is_paused();
        let target = f32::from_bits(self.gain.load(Ordering::Acquire));
        let step = 1.0 / (format.rate as f32 * RAMP_SECONDS).max(1.0);
        let mut wanted = out.len() / channels;
        if paused {
            // Only what the fade out still needs.
            wanted = wanted.min((m.fade / step).ceil() as usize);
        }
        if wanted == 0 {
            m.gain = target;
            return 0;
        }
        let taken = m.ring.pop(&mut out[..wanted * channels]) / channels;
        m.eq.process(&mut out[..taken * channels]);
        let (mut fade, mut gain) = (m.fade, m.gain);
        for frame in out[..taken * channels].chunks_exact_mut(channels) {
            fade = if !paused {
                (fade + step).min(1.0)
            } else if fade > step * 1.5 {
                fade - step
            } else {
                // The last step ends at silence, whatever the rounding left.
                0.0
            };
            gain += (target - gain).clamp(-step, step);
            let g = fade * gain;
            for s in frame {
                *s = (*s * g).clamp(-1.0, 1.0);
            }
        }
        // Nothing left to fade: silent now.
        if paused && taken < wanted {
            fade = 0.0;
        }
        m.fade = fade;
        m.gain = gain;
        taken
    }
}

/// An output driven by hand, for tests and tools: nothing plays until it is asked for.
pub struct ManualOutput {
    sink: Arc<Sink>,
}

impl std::fmt::Debug for ManualOutput {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        f.write_str("ManualOutput")
    }
}

impl ManualOutput {
    pub(crate) fn new(sink: Arc<Sink>) -> ManualOutput {
        ManualOutput { sink }
    }

    /// What a device would get for its next `frames` frames: silence where there is nothing.
    pub fn render(&self, frames: usize) -> Vec<f32> {
        let format = self.sink.format();
        let mut out = vec![0.0; frames * usize::from(format.channels)];
        self.sink.render(&mut out, format);
        out
    }

    /// Up to `frames` frames of sound with no silence filled in, waiting up to `patience` for
    /// the decoder.
    pub fn pull(&self, frames: usize, patience: Duration) -> Vec<f32> {
        let format = self.sink.format();
        let channels = usize::from(format.channels);
        let mut out = Vec::with_capacity(frames * channels);
        let until = Instant::now() + patience;
        while out.len() < frames * channels {
            let mut part = vec![0.0; frames * channels - out.len()];
            let taken = self.sink.render(&mut part, format);
            out.extend_from_slice(&part[..taken * channels]);
            if taken == 0 {
                if Instant::now() >= until {
                    break;
                }
                std::thread::sleep(Duration::from_millis(1));
            }
        }
        out
    }
}

/// An output that takes sound at the clock's pace and throws it away (no sound device).
pub(crate) fn run_silent(sink: &Sink, stop: &std::sync::mpsc::Receiver<()>) {
    const TICK: Duration = Duration::from_millis(10);
    let mut last = Instant::now();
    let mut owed = 0.0f64;
    let mut out = Vec::new();
    while let Err(std::sync::mpsc::RecvTimeoutError::Timeout) = stop.recv_timeout(TICK) {
        let format = sink.format();
        let now = Instant::now();
        owed += now.duration_since(last).as_secs_f64() * f64::from(format.rate);
        last = now;
        let frames = owed as usize;
        owed -= frames as f64;
        out.resize(frames * usize::from(format.channels), 0.0);
        sink.render(&mut out, format);
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn sink_with(samples: usize) -> (Sink, OutputFormat) {
        let format = OutputFormat {
            rate: 1_000,
            channels: 1,
        };
        let ring = Arc::new(Ring::new(samples, 1));
        ring.push(&vec![0.5; samples]);
        (Sink::new(ring, format), format)
    }

    #[test]
    fn full_volume_is_bit_exact_and_the_rest_is_silence() {
        let (sink, format) = sink_with(4);
        let mut out = [9.0f32; 6];
        assert_eq!(sink.render(&mut out, format), 4);
        assert_eq!(out, [0.5, 0.5, 0.5, 0.5, 0.0, 0.0]);
    }

    #[test]
    fn pause_fades_out_and_takes_no_more() {
        let (sink, format) = sink_with(64);
        sink.set_paused(true);
        let mut out = [0.0f32; 20];
        // 5 ms at 1 kHz.
        assert_eq!(sink.render(&mut out, format), 5);
        assert!(out[0] < 0.5 && out[0] > out[3], "{out:?}");
        assert_eq!(sink.render(&mut out, format), 0);
        assert_eq!(out, [0.0; 20]);
        sink.set_paused(false);
        assert_eq!(sink.render(&mut out, format), 20);
        assert!(out[0] < out[3] && out[19] == 0.5, "{out:?}");
    }

    #[test]
    fn volume_follows_the_cube_of_the_control() {
        let (sink, format) = sink_with(64);
        sink.set_volume(0.5);
        let mut out = [0.0f32; 20];
        sink.render(&mut out, format);
        assert!((out[19] - 0.5 * 0.125).abs() < 1e-6, "{out:?}");
    }

    #[test]
    fn another_format_gets_silence() {
        let (sink, _) = sink_with(4);
        let mut out = [9.0f32; 4];
        assert_eq!(sink.render(&mut out, OutputFormat::default()), 0);
        assert_eq!(out, [0.0; 4]);
    }
}
