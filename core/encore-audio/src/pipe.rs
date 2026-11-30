//! From the song's rate to the output's. The resampler is kept from one song to the next when
//! both have the same rate, so the join is as smooth as inside a song.

use crate::resample::Resampler;

pub(crate) struct Pipe {
    out_rate: u32,
    channels: usize,
    resampler: Option<Resampler>,
}

impl Pipe {
    pub(crate) fn new(out_rate: u32, channels: usize) -> Pipe {
        Pipe {
            out_rate,
            channels,
            resampler: None,
        }
    }

    /// Appends to `out` what `input` (at `rate`) becomes at the output's rate.
    pub(crate) fn feed(&mut self, rate: u32, input: &[f32], out: &mut Vec<f32>) {
        if input.is_empty() {
            return;
        }
        if !self.carries(rate) {
            self.flush(out);
        }
        if rate == self.out_rate {
            out.extend_from_slice(input);
            return;
        }
        self.resampler
            .get_or_insert_with(|| Resampler::new(rate, self.out_rate, self.channels))
            .process(input, out);
    }

    /// Whether sound at `rate` continues what came before without a break.
    pub(crate) fn carries(&self, rate: u32) -> bool {
        match &self.resampler {
            Some(r) => r.in_rate() == rate,
            None => true,
        }
    }

    /// Output frames still inside the resampler for the input so far.
    pub(crate) fn frames_owed(&self) -> u64 {
        self.resampler.as_ref().map_or(0, Resampler::frames_owed)
    }

    /// The end of a run of songs: what is still inside.
    pub(crate) fn flush(&mut self, out: &mut Vec<f32>) {
        if let Some(mut r) = self.resampler.take() {
            r.finish(out);
        }
    }

    /// Forgets what is inside (a new song, a seek).
    pub(crate) fn reset(&mut self) {
        self.resampler = None;
    }
}
