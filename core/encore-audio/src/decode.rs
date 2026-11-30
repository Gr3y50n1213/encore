//! One song being decoded: packets in, interleaved samples out at the song's own rate, in the
//! output's channel count, with its ReplayGain applied. Encoder delay and padding are trimmed
//! (Symphonia's gapless decoding), which a gapless join needs.

use std::sync::Arc;

use symphonia::core::codecs::audio::{AudioDecoder, AudioDecoderOptions};
use symphonia::core::errors::{Error as SymphoniaError, SeekErrorKind};
use symphonia::core::formats::probe::Hint;
use symphonia::core::formats::{FormatOptions, FormatReader, SeekMode, SeekTo, TrackType};
use symphonia::core::io::MediaSourceStream;
use symphonia::core::meta::MetadataOptions;
use symphonia::core::packet::Packet;
use symphonia::core::units::{Time, TimeBase, Timestamp};

use crate::error::Failure;
use crate::gain;
use crate::remix::remix;
use crate::source::{self, Item, ReaderCtl};

/// This many damaged packets in a row end the song.
const BAD_PACKETS: u32 = 200;

/// What one step gave.
pub(crate) enum Step {
    /// Samples (perhaps none this time) at this rate.
    Audio {
        rate: u32,
    },
    End,
}

pub(crate) struct SongDecoder {
    /// Stops this song's reads.
    pub(crate) ctl: Arc<ReaderCtl>,
    format: Box<dyn FormatReader>,
    decoder: Box<dyn AudioDecoder>,
    track_id: u32,
    time_base: Option<TimeBase>,
    /// The song's sample rate (0 until known).
    pub(crate) rate: u32,
    pub(crate) duration_ms: Option<i64>,
    /// Output channels.
    channels: usize,
    gain: f32,
    /// Samples before this time (in seconds) are decoded and dropped.
    skip_to: Option<f64>,
    scratch: Vec<f32>,
    bad_in_a_row: u32,
    heard_anything: bool,
    ended: bool,
}

impl SongDecoder {
    /// Opens the item at its `start_ms`.
    pub(crate) fn open(
        item: &Item,
        start_ms: i64,
        channels: usize,
        ctl: Arc<ReaderCtl>,
    ) -> Result<SongDecoder, Failure> {
        let (bytes, hint_from) = source::open(&item.source, &ctl)?;
        let stream = MediaSourceStream::new(bytes, Default::default());
        let mut hint = Hint::new();
        if let Some(extension) = &hint_from.extension {
            hint.with_extension(extension);
        }
        if let Some(mime) = &hint_from.mime {
            hint.mime_type(mime);
        }
        // The reader's own reason, when it has one: the probe only says "unknown format".
        let why = |ctl: &ReaderCtl| ctl.failure().unwrap_or_else(Failure::unsupported);
        let format = symphonia::default::get_probe()
            .probe(
                &hint,
                stream,
                FormatOptions::default(),
                MetadataOptions::default(),
            )
            .map_err(|_| why(&ctl))?;
        let track = format
            .default_track(TrackType::Audio)
            .ok_or_else(|| why(&ctl))?;
        let params = track
            .codec_params
            .as_ref()
            .and_then(|p| p.audio())
            .ok_or_else(|| why(&ctl))?;
        let decoder = symphonia::default::get_codecs()
            .make_audio_decoder(params, &AudioDecoderOptions::default())
            .map_err(|_| why(&ctl))?;
        let rate = params.sample_rate.unwrap_or(0);
        let track_id = track.id;
        let time_base = track.time_base;
        let by_frames = track
            .num_frames
            .filter(|_| rate > 0)
            .map(|frames| (frames as f64 * 1000.0 / f64::from(rate)).round() as i64);
        let by_time = time_base
            .zip(track.duration)
            .and_then(|(base, length)| base.calc_time(Timestamp::ZERO.checked_add(length)?))
            .map(|time| (time.as_secs_f64() * 1000.0).round() as i64);
        let mut song = SongDecoder {
            ctl,
            format,
            decoder,
            track_id,
            time_base,
            rate,
            duration_ms: by_frames.or(by_time),
            channels,
            gain: gain::factor(item.replay_gain_db),
            skip_to: None,
            scratch: Vec::new(),
            bad_in_a_row: 0,
            heard_anything: false,
            ended: false,
        };
        if start_ms > 0 && !song.seek(start_ms) {
            // Can't jump there: decode up to it instead.
            song.skip_to = Some(start_ms as f64 / 1000.0);
        }
        match song.ctl.failure() {
            Some(failure) => Err(failure),
            None => Ok(song),
        }
    }

    /// Moves to `ms`. False: this reader can't (open the song again).
    pub(crate) fn seek(&mut self, ms: i64) -> bool {
        let seconds = ms.max(0) as f64 / 1000.0;
        let Some(time) = Time::try_from_secs_f64(seconds) else {
            return false;
        };
        match self.format.seek(
            SeekMode::Accurate,
            SeekTo::Time {
                time,
                track_id: Some(self.track_id),
            },
        ) {
            Ok(_) => {
                self.decoder.reset();
                self.ended = false;
                self.skip_to = Some(seconds);
                self.heard_anything = true;
                true
            }
            Err(SymphoniaError::SeekError(SeekErrorKind::OutOfRange)) => {
                self.ended = true;
                self.heard_anything = true;
                true
            }
            Err(_) => false,
        }
    }

    /// Decodes the next packet into `out` (cleared first).
    pub(crate) fn step(&mut self, out: &mut Vec<f32>) -> Result<Step, Failure> {
        out.clear();
        if self.ended {
            return Ok(Step::End);
        }
        let packet = match self.format.next_packet() {
            Ok(Some(packet)) => packet,
            Ok(None) | Err(SymphoniaError::ResetRequired) => return self.finish(),
            // The end of a file reads as an unexpected end of input.
            Err(SymphoniaError::IoError(e)) if e.kind() == std::io::ErrorKind::UnexpectedEof => {
                return self.finish();
            }
            Err(SymphoniaError::DecodeError(_)) => return self.damaged(),
            Err(_) => {
                return Err(self.ctl.failure().unwrap_or_else(Failure::unsupported));
            }
        };
        if packet.track_id != self.track_id {
            return Ok(Step::Audio { rate: self.rate });
        }
        let start = self.start_of(&packet);
        let (source_channels, rate) = match self.decoder.decode(&packet) {
            Ok(buffer) => {
                let channels = buffer.spec().channels().count().max(1);
                let rate = buffer.spec().rate();
                self.scratch.resize(buffer.samples_interleaved(), 0.0);
                buffer.copy_to_slice_interleaved(&mut self.scratch[..]);
                (channels, rate)
            }
            Err(SymphoniaError::DecodeError(_)) => return self.damaged(),
            Err(_) => {
                return Err(self.ctl.failure().unwrap_or_else(Failure::unsupported));
            }
        };
        if rate == 0 {
            return self.damaged();
        }
        self.rate = rate;
        self.bad_in_a_row = 0;
        let frames = self.scratch.len() / source_channels;
        let mut from = 0;
        if let Some(target) = self.skip_to {
            match start {
                Some(start) => {
                    let early = ((target - start) * f64::from(rate)).round().max(0.0) as u64;
                    from = early.min(frames as u64) as usize;
                    if early < frames as u64 {
                        self.skip_to = None;
                    }
                }
                None => self.skip_to = None,
            }
        }
        if from < frames {
            remix(
                &self.scratch[from * source_channels..],
                source_channels,
                self.channels,
                out,
            );
            gain::apply(out, self.gain);
            self.heard_anything = true;
        }
        Ok(Step::Audio { rate })
    }

    /// When the packet's first kept frame plays, in seconds.
    fn start_of(&self, packet: &Packet) -> Option<f64> {
        let at = packet.pts.checked_add(packet.trim_start)?;
        Some(self.time_base?.calc_time(at)?.as_secs_f64())
    }

    fn damaged(&mut self) -> Result<Step, Failure> {
        self.bad_in_a_row += 1;
        if self.bad_in_a_row > BAD_PACKETS {
            return Err(Failure::unsupported());
        }
        Ok(Step::Audio { rate: self.rate })
    }

    fn finish(&mut self) -> Result<Step, Failure> {
        // A reader that gave up is not the end of the song.
        if let Some(failure) = self.ctl.failure() {
            return Err(failure);
        }
        if self.ctl.is_cancelled() {
            return Err(Failure::network("Stopped"));
        }
        if !self.heard_anything && self.skip_to.is_none() {
            return Err(Failure::unsupported());
        }
        self.ended = true;
        Ok(Step::End)
    }
}
