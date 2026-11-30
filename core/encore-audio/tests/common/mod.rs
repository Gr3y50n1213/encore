//! Generated tones, the engine with its output driven by hand, and a small HTTP server.
//! No sound device is used.

// Each test file uses its own part.
#![allow(dead_code, unreachable_pub)]

use std::io::{Read, Write};
use std::net::{TcpListener, TcpStream};
use std::path::PathBuf;
use std::sync::atomic::{AtomicUsize, Ordering};
use std::sync::mpsc::{Receiver, channel};
use std::sync::{Arc, Mutex};
use std::thread;
use std::time::{Duration, Instant};

use encore_audio::{Engine, EngineConfig, Event, Item, ManualOutput, OutputFormat, Source};

pub const RATE: u32 = 48_000;
const PATIENCE: Duration = Duration::from_secs(20);

/// A stereo tone: 440 Hz left, 660 Hz right.
pub fn tone(frames: usize, rate: u32) -> Vec<f32> {
    (0..frames)
        .flat_map(|i| {
            let t = i as f64 / f64::from(rate);
            [
                (0.4 * (std::f64::consts::TAU * 440.0 * t).sin()) as f32,
                (0.3 * (std::f64::consts::TAU * 660.0 * t).sin()) as f32,
            ]
        })
        .collect()
}

/// Every frame says where it is.
pub fn ramp(frames: usize) -> Vec<f32> {
    (0..frames)
        .flat_map(|i| {
            let v = i as f32 / 1_000_000.0;
            [v, -v]
        })
        .collect()
}

/// The frame a ramp sample came from.
pub fn frame_of(sample: f32) -> i64 {
    (f64::from(sample) * 1_000_000.0).round() as i64
}

pub fn level(frames: usize, value: f32) -> Vec<f32> {
    vec![value; frames * 2]
}

/// A stereo 32-bit float WAV file.
pub fn wav(samples: &[f32], rate: u32) -> Vec<u8> {
    let data = samples.len() * 4;
    let mut out = Vec::with_capacity(44 + data);
    out.extend_from_slice(b"RIFF");
    out.extend_from_slice(&(36 + data as u32).to_le_bytes());
    out.extend_from_slice(b"WAVEfmt ");
    out.extend_from_slice(&16u32.to_le_bytes());
    out.extend_from_slice(&3u16.to_le_bytes()); // IEEE float
    out.extend_from_slice(&2u16.to_le_bytes());
    out.extend_from_slice(&rate.to_le_bytes());
    out.extend_from_slice(&(rate * 8).to_le_bytes());
    out.extend_from_slice(&8u16.to_le_bytes());
    out.extend_from_slice(&32u16.to_le_bytes());
    out.extend_from_slice(b"data");
    out.extend_from_slice(&(data as u32).to_le_bytes());
    for s in samples {
        out.extend_from_slice(&s.to_le_bytes());
    }
    out
}

/// A folder for one test's files, removed afterwards.
pub struct Folder(PathBuf);

impl Folder {
    pub fn new() -> Folder {
        static NUMBER: AtomicUsize = AtomicUsize::new(0);
        let dir = std::env::temp_dir().join(format!(
            "encore-audio-test-{}-{}",
            std::process::id(),
            NUMBER.fetch_add(1, Ordering::SeqCst)
        ));
        std::fs::create_dir_all(&dir).expect("a folder for the test");
        Folder(dir)
    }

    pub fn file(&self, name: &str, bytes: &[u8]) -> PathBuf {
        let path = self.0.join(name);
        std::fs::write(&path, bytes).expect("a test file");
        path
    }

    pub fn item(&self, id: i64, samples: &[f32], rate: u32) -> Item {
        let path = self.file(&format!("{id}.wav"), &wav(samples, rate));
        Item::new(id, Source::File(path))
    }
}

impl Drop for Folder {
    fn drop(&mut self) {
        // A file still open on Windows stays in the temporary folder.
        let _ = std::fs::remove_dir_all(&self.0);
    }
}

/// The events so far.
pub struct Log {
    events: Receiver<Event>,
    pub seen: Vec<Event>,
}

impl Log {
    pub fn channel() -> (impl Fn(Event) + Send + 'static, Log) {
        let (send, events) = channel();
        let listener = move |e: Event| {
            // The test has ended when this fails.
            let _ = send.send(e);
        };
        (
            listener,
            Log {
                events,
                seen: Vec::new(),
            },
        )
    }

    pub fn poll(&mut self) {
        self.seen.extend(self.events.try_iter());
    }

    pub fn find(&mut self, wanted: impl Fn(&Event) -> bool) -> Option<usize> {
        self.poll();
        self.seen.iter().position(wanted)
    }

    /// Waits for an event and returns it.
    pub fn wait(&mut self, wanted: impl Fn(&Event) -> bool) -> Event {
        let until = Instant::now() + PATIENCE;
        loop {
            if let Some(at) = self.find(&wanted) {
                return self.seen[at].clone();
            }
            assert!(Instant::now() < until, "not seen in {:?}", self.seen);
            thread::sleep(Duration::from_millis(2));
        }
    }

    pub fn ready(&mut self, ticket: u64) -> Event {
        self.wait(|e| matches!(e, Event::Ready { ticket: t, .. } if *t == ticket))
    }

    /// Where `Started` or `Ended` of a ticket is in the list.
    pub fn started_at(&mut self, ticket: u64) -> Option<usize> {
        self.find(|e| matches!(e, Event::Started { ticket: t, .. } if *t == ticket))
    }

    pub fn ended_at(&mut self, ticket: u64) -> Option<usize> {
        self.find(|e| matches!(e, Event::Ended { ticket: t, .. } if *t == ticket))
    }
}

pub fn manual(rate: u32) -> (Engine, ManualOutput, Log) {
    let (listener, log) = Log::channel();
    let config = EngineConfig {
        position_interval: Duration::from_millis(20),
        buffer: Duration::from_secs(3),
    };
    let format = OutputFormat { rate, channels: 2 };
    let (engine, output) = Engine::manual(config, format, listener).expect("an engine");
    (engine, output, log)
}

/// Takes all the sound until the ticket's song is over.
pub fn drain(output: &ManualOutput, log: &mut Log, ticket: u64) -> Vec<f32> {
    let mut all = Vec::new();
    let until = Instant::now() + PATIENCE;
    loop {
        let part = output.pull(480, Duration::from_millis(20));
        let empty = part.is_empty();
        all.extend(part);
        let over = log
            .find(|e| {
                matches!(e, Event::Ended { ticket: t, .. } | Event::Failed { ticket: t, .. } if *t == ticket)
            })
            .is_some();
        if empty && over {
            return all;
        }
        assert!(Instant::now() < until, "no end: {:?}", log.seen);
    }
}

#[track_caller]
pub fn assert_same(got: &[f32], want: &[f32], within: f32) {
    assert_eq!(got.len(), want.len(), "length (samples)");
    if let Some((i, (g, w))) = got
        .iter()
        .zip(want)
        .enumerate()
        .find(|(_, (g, w))| (**g - **w).abs() > within)
    {
        panic!("sample {i}: {g} instead of {w}");
    }
}

// ---------------------------------------------------------------- HTTP

#[derive(Clone, Copy, PartialEq, Eq)]
pub enum Serve {
    /// Honours `Range`.
    Ranges,
    /// Always the whole file, from its start.
    Whole,
    /// The first reply stops half way.
    CutOnce,
    Status(u16),
}

#[derive(Debug, Clone)]
pub struct Asked {
    /// The first byte asked for.
    pub from: usize,
    /// The `x-token` header.
    pub token: Option<String>,
}

pub struct Server {
    pub port: u16,
    pub asked: Arc<Mutex<Vec<Asked>>>,
}

impl Server {
    pub fn url(&self) -> String {
        format!("http://127.0.0.1:{}/song.wav", self.port)
    }

    pub fn asked(&self) -> Vec<Asked> {
        self.asked.lock().expect("the requests").clone()
    }
}

pub fn serve(body: Vec<u8>, how: Serve) -> Server {
    start(Arc::new(body), how, None)
}

/// A server that sends every request on to `to`.
pub fn redirect(to: String) -> Server {
    start(Arc::new(Vec::new()), Serve::Status(302), Some(to))
}

fn start(body: Arc<Vec<u8>>, how: Serve, location: Option<String>) -> Server {
    let listener = TcpListener::bind("127.0.0.1:0").expect("a local port");
    let port = listener.local_addr().expect("the port").port();
    let asked = Arc::new(Mutex::new(Vec::new()));
    let log = Arc::clone(&asked);
    // The threads end with the test process.
    thread::spawn(move || {
        for stream in listener.incoming().flatten() {
            let (body, log, location) = (Arc::clone(&body), Arc::clone(&log), location.clone());
            thread::spawn(move || answer(stream, &body, how, location.as_deref(), &log));
        }
    });
    Server { port, asked }
}

fn answer(
    mut stream: TcpStream,
    body: &[u8],
    how: Serve,
    location: Option<&str>,
    log: &Mutex<Vec<Asked>>,
) {
    let mut request = Vec::new();
    let mut byte = [0u8; 1];
    while !request.ends_with(b"\r\n\r\n") {
        if stream.read(&mut byte).unwrap_or(0) == 0 {
            return;
        }
        request.push(byte[0]);
    }
    let text = String::from_utf8_lossy(&request).to_ascii_lowercase();
    let header = |name: &str| {
        text.lines()
            .find_map(|l| l.strip_prefix(name))
            .map(|v| v.trim().to_owned())
    };
    let from = header("range:")
        .and_then(|v| {
            v.strip_prefix("bytes=")?
                .split('-')
                .next()?
                .parse::<usize>()
                .ok()
        })
        .unwrap_or(0);
    let number = {
        let mut asked = log.lock().expect("the requests");
        asked.push(Asked {
            from,
            token: header("x-token:"),
        });
        asked.len()
    };
    let len = body.len();
    let (head, part) = match how {
        Serve::Status(status) => (
            format!(
                "HTTP/1.1 {status} No\r\n{}content-length: 0\r\n",
                location.map_or_else(String::new, |l| format!("location: {l}\r\n"))
            ),
            &body[..0],
        ),
        Serve::Whole => (
            format!("HTTP/1.1 200 OK\r\ncontent-length: {len}\r\n"),
            body,
        ),
        Serve::Ranges | Serve::CutOnce => {
            let from = from.min(len);
            let head = format!(
                "HTTP/1.1 206 Partial Content\r\ncontent-length: {}\r\ncontent-range: bytes {from}-{}/{len}\r\n",
                len - from,
                len.saturating_sub(1)
            );
            let end = if how == Serve::CutOnce && number == 1 {
                from + (len - from) / 2
            } else {
                len
            };
            (head, &body[from..end])
        }
    };
    let head = format!("{head}content-type: audio/wav\r\nconnection: close\r\n\r\n");
    // The player closes connections it is done with.
    if stream.write_all(head.as_bytes()).is_ok() {
        let _ = stream.write_all(part);
    }
}
