//! The buffer between the decoder and the audio callback: one writer (the decode thread), one
//! reader (the audio callback), no locks, nothing that can block.
//!
//! Samples are stored as the bits of an `f32` in atomic slots, so the buffer needs no `unsafe`.
//! Positions are counts of samples since the engine started and only ever grow, so the timeline
//! (where each song begins and ends) can name a sample exactly. A load or a seek throws away
//! everything not yet played by moving the reader forward to the writer (`discard_all`).

use std::sync::atomic::{AtomicU32, AtomicU64, Ordering};

pub(crate) struct Ring {
    slots: Box<[AtomicU32]>,
    mask: u64,
    channels: u64,
    /// Samples written (the writer's position).
    write: AtomicU64,
    /// Samples read (the reader's position).
    read: AtomicU64,
    /// The reader skips to here: everything before it was thrown away.
    discard: AtomicU64,
}

impl Ring {
    /// Room for at least `frames` frames of `channels` samples.
    pub(crate) fn new(frames: usize, channels: usize) -> Ring {
        let channels = channels.max(1);
        let samples = (frames.max(1) * channels).next_power_of_two();
        let slots: Vec<AtomicU32> = (0..samples).map(|_| AtomicU32::new(0)).collect();
        Ring {
            slots: slots.into_boxed_slice(),
            mask: samples as u64 - 1,
            channels: channels as u64,
            write: AtomicU64::new(0),
            read: AtomicU64::new(0),
            discard: AtomicU64::new(0),
        }
    }

    fn capacity(&self) -> u64 {
        self.mask + 1
    }

    /// Where the reader is: what it has read, or past what was thrown away.
    fn read_position(&self) -> u64 {
        // The discard mark first: it is never ahead of a write the reader can then see.
        let discard = self.discard.load(Ordering::Acquire);
        self.read.load(Ordering::Acquire).max(discard)
    }

    // ---------------------------------------------------------------- the writer

    /// Whole frames the writer can add now.
    pub(crate) fn free_frames(&self) -> usize {
        let write = self.write.load(Ordering::Relaxed);
        let used = write.saturating_sub(self.read_position());
        (self.capacity().saturating_sub(used) / self.channels) as usize
    }

    /// Adds as many whole frames of `samples` as fit; returns how many samples were taken.
    pub(crate) fn push(&self, samples: &[f32]) -> usize {
        let ch = self.channels as usize;
        let n = (self.free_frames() * ch).min(samples.len() / ch * ch);
        let write = self.write.load(Ordering::Relaxed);
        for (i, s) in samples[..n].iter().enumerate() {
            let slot = ((write + i as u64) & self.mask) as usize;
            self.slots[slot].store(s.to_bits(), Ordering::Relaxed);
        }
        self.write.store(write + n as u64, Ordering::Release);
        n
    }

    /// Throws away everything written and not yet read. Returns the frame where new samples
    /// will start.
    pub(crate) fn discard_all(&self) -> u64 {
        let write = self.write.load(Ordering::Relaxed);
        self.discard.store(write, Ordering::Release);
        write / self.channels
    }

    /// Takes back what was written from `frame` on, when the reader is still well before it
    /// (`margin` frames or more), so a reader in the middle of a [`Ring::pop`] can't have
    /// passed it. False: too close, and nothing changed.
    pub(crate) fn truncate(&self, frame: u64, margin: usize) -> bool {
        let to = frame.saturating_mul(self.channels);
        if to >= self.write.load(Ordering::Relaxed) {
            // Nothing is written there yet.
            return true;
        }
        let guard = (margin as u64).saturating_mul(self.channels);
        if self.read_position().saturating_add(guard) > to {
            return false;
        }
        self.write.store(to, Ordering::Release);
        true
    }

    // ---------------------------------------------------------------- the reader

    /// Fills `out` with whole frames, as many as are there; returns how many samples it filled.
    /// It reads in small pieces and looks at the writer again for each, which keeps
    /// [`Ring::truncate`] safe.
    pub(crate) fn pop(&self, out: &mut [f32]) -> usize {
        let ch = self.channels as usize;
        let wanted = out.len() / ch * ch;
        let mut done = 0;
        while done < wanted {
            let read = self.read_position();
            let write = self.write.load(Ordering::Acquire);
            let n = (write.saturating_sub(read) as usize)
                .min(wanted - done)
                .min(256 * ch);
            if n == 0 {
                break;
            }
            for (i, o) in out[done..done + n].iter_mut().enumerate() {
                let slot = ((read + i as u64) & self.mask) as usize;
                *o = f32::from_bits(self.slots[slot].load(Ordering::Relaxed));
            }
            self.read.store(read + n as u64, Ordering::Release);
            done += n;
        }
        done
    }

    // ---------------------------------------------------------------- anyone

    /// Frames played so far (read, or thrown away), since the engine started.
    pub(crate) fn played_frames(&self) -> u64 {
        self.read_position() / self.channels
    }

    /// Frames written so far (less what [`Ring::truncate`] took back): where the next
    /// pushed sample goes.
    pub(crate) fn written_frames(&self) -> u64 {
        self.write.load(Ordering::Acquire) / self.channels
    }

    /// Frames written and not yet played.
    pub(crate) fn available_frames(&self) -> usize {
        let read = self.read_position();
        let write = self.write.load(Ordering::Acquire);
        (write.saturating_sub(read) / self.channels) as usize
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn samples_come_out_in_order_and_whole_frames_only() {
        let ring = Ring::new(4, 2);
        assert_eq!(ring.free_frames(), 4);
        assert_eq!(
            ring.push(&[1.0, 2.0, 3.0, 4.0, 5.0]),
            4,
            "half a frame waits"
        );
        let mut out = [0.0; 3];
        assert_eq!(ring.pop(&mut out), 2);
        assert_eq!(&out[..2], &[1.0, 2.0]);
        assert_eq!(ring.available_frames(), 1);
        assert_eq!(ring.played_frames(), 1);
    }

    #[test]
    fn it_never_overwrites_what_is_unread() {
        let ring = Ring::new(4, 1);
        assert_eq!(ring.push(&[1.0; 10]), 4);
        assert_eq!(ring.push(&[2.0]), 0);
        let mut out = [0.0; 2];
        ring.pop(&mut out);
        assert_eq!(ring.push(&[3.0, 4.0, 5.0]), 2);
        let mut rest = [0.0; 8];
        assert_eq!(ring.pop(&mut rest), 4);
        assert_eq!(&rest[..4], &[1.0, 1.0, 3.0, 4.0]);
    }

    #[test]
    fn what_was_written_can_be_taken_back_when_the_reader_is_far_enough() {
        let ring = Ring::new(16, 2);
        ring.push(&[1.0; 16]); // 8 frames
        assert!(!ring.truncate(2, 4), "too close to the reader");
        assert!(ring.truncate(6, 4));
        assert_eq!(ring.written_frames(), 6);
        assert!(ring.truncate(9, 4), "nothing there to take back");
        assert_eq!(ring.written_frames(), 6);
        let mut out = [0.0; 32];
        assert_eq!(ring.pop(&mut out), 12);
    }

    #[test]
    fn a_discard_skips_what_was_not_played() {
        let ring = Ring::new(8, 1);
        ring.push(&[1.0, 2.0, 3.0]);
        let mut one = [0.0; 1];
        ring.pop(&mut one);
        assert_eq!(ring.discard_all(), 3);
        assert_eq!(ring.played_frames(), 3);
        assert_eq!(ring.free_frames(), 8);
        ring.push(&[9.0]);
        let mut out = [0.0; 4];
        assert_eq!(ring.pop(&mut out), 1);
        assert_eq!(out[0], 9.0);
        assert_eq!(ring.played_frames(), 4);
    }
}
