//! The computer's sound output through cpal: WASAPI on Windows, ALSA on Linux (PulseAudio and
//! PipeWire are reached through it). It follows the default device, and opens it again when it
//! goes away. The stream lives on this thread.

use std::sync::Arc;
use std::sync::mpsc::{Receiver, RecvTimeoutError, Sender};
use std::time::Duration;

use cpal::traits::{DeviceTrait, HostTrait, StreamTrait};
use cpal::{ErrorKind, FromSample, SampleFormat, SizedSample, Stream, StreamConfig};

use crate::output::{OutputFormat, Sink};

/// How long to wait before looking for a device again.
const AGAIN: Duration = Duration::from_secs(2);
/// A lost device is given this long to be replaced.
const SETTLE: Duration = Duration::from_millis(500);

pub(crate) enum Message {
    /// The stream stopped working.
    Lost,
    Stop,
}

/// What the output thread tells the engine.
pub(crate) trait Report {
    /// The device wants this format.
    fn format(&self, format: OutputFormat);
    fn available(&self, available: bool, message: Option<&str>);
}

pub(crate) fn run(
    sink: &Arc<Sink>,
    messages: &Receiver<Message>,
    sender: &Sender<Message>,
    report: &impl Report,
) {
    // Says "no output" once, not at every try.
    let mut said_missing = false;
    loop {
        match open(sink, sender, report) {
            Ok(stream) => {
                said_missing = false;
                report.available(true, None);
                // Messages until the stream is lost.
                match messages.recv() {
                    Ok(Message::Lost) => {
                        drop(stream);
                        report.available(false, Some("The sound output stopped"));
                        said_missing = true;
                        if wait(messages, SETTLE) {
                            return;
                        }
                    }
                    Ok(Message::Stop) | Err(_) => return,
                }
            }
            Err(message) => {
                if !said_missing {
                    report.available(false, Some(message));
                    said_missing = true;
                }
                if wait(messages, AGAIN) {
                    return;
                }
            }
        }
    }
}

/// Waits, and says whether to stop. A late "lost" from an old stream is ignored.
fn wait(messages: &Receiver<Message>, time: Duration) -> bool {
    let until = std::time::Instant::now() + time;
    loop {
        let left = until.saturating_duration_since(std::time::Instant::now());
        match messages.recv_timeout(left) {
            Ok(Message::Lost) => {}
            Ok(Message::Stop) | Err(RecvTimeoutError::Disconnected) => return true,
            Err(RecvTimeoutError::Timeout) => return false,
        }
    }
}

fn open(
    sink: &Arc<Sink>,
    sender: &Sender<Message>,
    report: &impl Report,
) -> Result<Stream, &'static str> {
    const NO_OUTPUT: &str = "No sound output was found";
    const NOT_OPENED: &str = "The sound output can't be opened";
    let device = cpal::default_host()
        .default_output_device()
        .ok_or(NO_OUTPUT)?;
    let supported = device.default_output_config().map_err(|_| NOT_OPENED)?;
    let config = supported.config();
    report.format(OutputFormat {
        rate: config.sample_rate,
        channels: config.channels,
    });
    let stream = match supported.sample_format() {
        SampleFormat::F32 => build::<f32>(&device, config, sink, sender),
        SampleFormat::I16 => build::<i16>(&device, config, sink, sender),
        SampleFormat::U16 => build::<u16>(&device, config, sink, sender),
        SampleFormat::I24 => build::<cpal::I24>(&device, config, sink, sender),
        SampleFormat::I32 => build::<i32>(&device, config, sink, sender),
        SampleFormat::F64 => build::<f64>(&device, config, sink, sender),
        SampleFormat::U8 => build::<u8>(&device, config, sink, sender),
        _ => return Err("The sound output wants a kind of sound Encore can't make"),
    }
    .map_err(|_| NOT_OPENED)?;
    stream.play().map_err(|_| NOT_OPENED)?;
    Ok(stream)
}

fn build<T>(
    device: &cpal::Device,
    config: StreamConfig,
    sink: &Arc<Sink>,
    sender: &Sender<Message>,
) -> Result<Stream, cpal::Error>
where
    T: SizedSample + FromSample<f32>,
{
    let format = OutputFormat {
        rate: config.sample_rate,
        channels: config.channels,
    };
    let sink = Arc::clone(sink);
    let sender = sender.clone();
    // Grows once to the device's buffer size.
    let mut scratch: Vec<f32> = Vec::with_capacity(16_384);
    device.build_output_stream::<T, _, _>(
        config,
        move |data: &mut [T], _: &cpal::OutputCallbackInfo| {
            scratch.resize(data.len(), 0.0);
            sink.render(&mut scratch, format);
            for (out, s) in data.iter_mut().zip(&scratch) {
                *out = T::from_sample(*s);
            }
        },
        move |error: cpal::Error| {
            // A glitch or a rerouted stream goes on playing.
            if matches!(
                error.kind(),
                ErrorKind::DeviceNotAvailable
                    | ErrorKind::StreamInvalidated
                    | ErrorKind::HostUnavailable
                    | ErrorKind::BackendError
            ) {
                // The engine has gone when this fails.
                let _ = sender.send(Message::Lost);
            }
        },
        None,
    )
}
