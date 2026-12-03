//! The engine's front: the calls, the events, and the thread that watches how far the output
//! has got.
//!
//! Every [`Engine::load`] and [`Engine::set_next`] returns a **ticket**, and every event about
//! a song carries it with the item's `id`. Events of a song replaced by `load` or `stop` are
//! never sent after that call returns (one already on its way may still arrive: compare
//! tickets).

use std::collections::VecDeque;
use std::sync::atomic::{AtomicBool, Ordering};
use std::sync::mpsc::{self, Sender};
use std::sync::{Arc, Mutex, MutexGuard, Weak};
use std::thread::{self, JoinHandle};
use std::time::{Duration, Instant};

use crate::eq::EqSettings;
use crate::error::Failure;
use crate::output::{self, ManualOutput, OutputFormat, Sink};
use crate::ring::Ring;
use crate::source::{Item, ReaderCtl};
use crate::worker::{self, Command};

/// How often the watching thread looks.
const WATCH: Duration = Duration::from_millis(10);
/// Silence this long while playing is "buffering".
const STALL: Duration = Duration::from_millis(250);

#[derive(Debug, Clone, Copy)]
pub struct EngineConfig {
    /// How often [`Event::Position`] is sent while playing.
    pub position_interval: Duration,
    /// How much decoded sound is kept ahead of the output.
    pub buffer: Duration,
}

impl Default for EngineConfig {
    fn default() -> Self {
        EngineConfig {
            position_interval: Duration::from_millis(500),
            buffer: Duration::from_secs(3),
        }
    }
}

/// Where the sound goes.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum OutputKind {
    /// The computer's default sound output, followed when it changes.
    System,
    /// No device: sound is taken at the clock's pace and thrown away (tests, CI).
    Silent(OutputFormat),
}

/// What happened. Times are in milliseconds. `listened_ms` counts sound actually played for
/// this ticket, not seeks: what `playback_progress` and `playback_ended` want.
#[derive(Debug, Clone, PartialEq, Eq)]
pub enum Event {
    /// The song opened (after `load` or `set_next`).
    Ready {
        ticket: u64,
        id: i64,
        duration_ms: Option<i64>,
    },
    /// Its sound started.
    Started { ticket: u64, id: i64 },
    Position {
        ticket: u64,
        id: i64,
        position_ms: i64,
        listened_ms: i64,
        duration_ms: Option<i64>,
    },
    /// Playing, but waiting for sound (or no longer).
    Buffering {
        ticket: u64,
        id: i64,
        buffering: bool,
    },
    /// The song played to its end. A next song set in time is already playing. With a
    /// crossfade, this comes as the next song starts to fade in: `crossfade_ms` is how long the
    /// two overlap (0: a gapless join), and it is counted in `position_ms` and `listened_ms`,
    /// so the song reads as played to its end.
    Ended {
        ticket: u64,
        id: i64,
        position_ms: i64,
        listened_ms: i64,
        crossfade_ms: i64,
    },
    /// The song can't be played, or stopped part way. Nothing follows it.
    Failed {
        ticket: u64,
        id: i64,
        failure: Failure,
        position_ms: i64,
        listened_ms: i64,
    },
    /// The next song can't be opened. The current one plays on.
    NextFailed {
        ticket: u64,
        id: i64,
        failure: Failure,
    },
    /// The sound output came or went.
    Output {
        available: bool,
        message: Option<String>,
    },
}

/// The song being heard (or opened), right now.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct Status {
    pub ticket: u64,
    pub id: i64,
    pub position_ms: i64,
    pub listened_ms: i64,
    pub duration_ms: Option<i64>,
    /// Not paused.
    pub playing: bool,
    pub buffering: bool,
}

/// One song's stretch of the ring.
pub(crate) struct Segment {
    pub(crate) ticket: u64,
    pub(crate) id: i64,
    /// The ring frame where it starts.
    pub(crate) start: u64,
    /// The song's position at that frame.
    pub(crate) base_ms: i64,
    /// The ring frame after its last, once known.
    pub(crate) end: Option<u64>,
    pub(crate) failure: Option<Failure>,
    pub(crate) duration_ms: Option<i64>,
    pub(crate) started: bool,
    pub(crate) buffering: bool,
    /// Heard before `start` (before a seek).
    pub(crate) listened_before_ms: i64,
    /// Its last milliseconds, heard under the start of the next song (a crossfade).
    pub(crate) extra_ms: i64,
    silent_since: Option<Instant>,
}

impl Segment {
    pub(crate) fn new(
        ticket: u64,
        id: i64,
        start: u64,
        base_ms: i64,
        duration_ms: Option<i64>,
    ) -> Segment {
        Segment {
            ticket,
            id,
            start,
            base_ms,
            end: None,
            failure: None,
            duration_ms,
            started: false,
            buffering: false,
            listened_before_ms: 0,
            extra_ms: 0,
            silent_since: None,
        }
    }

    /// Milliseconds of this stretch played when the output is at ring frame `played`.
    pub(crate) fn heard_ms(&self, played: u64, rate: u32) -> i64 {
        let to = self.end.map_or(played, |end| played.min(end));
        (to.saturating_sub(self.start) * 1000 / u64::from(rate.max(1))) as i64
    }

    fn position_ms(&self, played: u64, rate: u32) -> i64 {
        self.base_ms + self.heard_ms(played, rate)
    }

    fn listened_ms(&self, played: u64, rate: u32) -> i64 {
        self.listened_before_ms + self.heard_ms(played, rate)
    }
}

/// A `load` whose song is still opening.
#[derive(Clone, Copy)]
pub(crate) struct Loading {
    pub(crate) ticket: u64,
    pub(crate) id: i64,
    pub(crate) start_ms: i64,
}

/// What is playing and what is to be told. The decoder thread writes it, the watching thread
/// reads it.
pub(crate) struct Timeline {
    /// The ticket of the last `load` or `stop`: older work no longer counts.
    pub(crate) epoch: u64,
    pub(crate) ring: Arc<Ring>,
    pub(crate) rate: u32,
    /// The first is the one being heard; others follow without a gap.
    pub(crate) segments: VecDeque<Segment>,
    pub(crate) loading: Option<Loading>,
    /// Events about songs, in order.
    pub(crate) outbox: Vec<Event>,
    /// Events about the output.
    system: Vec<Event>,
    /// Send a position now, whatever the clock says.
    pub(crate) position_due: bool,
    last_position: Instant,
}

impl Timeline {
    /// The events that are due.
    fn watch(&mut self, paused: bool, interval: Duration, now: Instant) -> Vec<Event> {
        let mut events = std::mem::take(&mut self.system);
        events.append(&mut self.outbox);
        let rate = self.rate;
        loop {
            let played = self.ring.played_frames();
            let waiting = self.ring.available_frames() == 0;
            let Some(s) = self.segments.front_mut() else {
                break;
            };
            let (ticket, id) = (s.ticket, s.id);
            if !s.started && played > s.start {
                s.started = true;
                self.position_due = true;
                events.push(Event::Started { ticket, id });
            }
            let over = s.end.is_some_and(|end| played >= end)
                && (!paused || played > s.start || s.failure.is_some());
            if over {
                let position_ms = s.position_ms(played, rate);
                let listened_ms = s.listened_ms(played, rate);
                if s.buffering {
                    events.push(Event::Buffering {
                        ticket,
                        id,
                        buffering: false,
                    });
                }
                events.push(match s.failure.take() {
                    Some(failure) => Event::Failed {
                        ticket,
                        id,
                        failure,
                        position_ms,
                        listened_ms,
                    },
                    None => Event::Ended {
                        ticket,
                        id,
                        position_ms: position_ms + s.extra_ms,
                        listened_ms: listened_ms + s.extra_ms,
                        crossfade_ms: s.extra_ms,
                    },
                });
                self.segments.pop_front();
                continue;
            }
            let silent = !paused && waiting && s.end.is_none();
            let since = if silent {
                Some(*s.silent_since.get_or_insert(now))
            } else {
                s.silent_since = None;
                None
            };
            let buffering = since.is_some_and(|t| now.duration_since(t) >= STALL);
            if buffering != s.buffering && (buffering || !silent) {
                s.buffering = buffering;
                events.push(Event::Buffering {
                    ticket,
                    id,
                    buffering,
                });
            }
            let on_time = !paused && now.duration_since(self.last_position) >= interval;
            if self.position_due || (s.started && on_time) {
                self.position_due = false;
                self.last_position = now;
                events.push(Event::Position {
                    ticket,
                    id,
                    position_ms: s.position_ms(played, rate),
                    listened_ms: s.listened_ms(played, rate),
                    duration_ms: s.duration_ms,
                });
            }
            break;
        }
        events
    }
}

/// The calls' side of stopping reads.
#[derive(Default)]
pub(crate) struct Control {
    last_ticket: u64,
    epoch: u64,
    /// Every reader still alive.
    readers: Vec<Weak<ReaderCtl>>,
    /// The reader of the song being decoded.
    pub(crate) decoding: Weak<ReaderCtl>,
}

impl Control {
    fn ticket(&mut self) -> u64 {
        self.last_ticket += 1;
        self.last_ticket
    }

    fn reader(&mut self) -> Arc<ReaderCtl> {
        let ctl = Arc::new(ReaderCtl::default());
        self.readers.retain(|r| r.strong_count() > 0);
        self.readers.push(Arc::downgrade(&ctl));
        ctl
    }

    fn cancel_all(&mut self) {
        for reader in self.readers.drain(..) {
            if let Some(reader) = reader.upgrade() {
                reader.cancel();
            }
        }
    }
}

pub(crate) struct Shared {
    pub(crate) config: EngineConfig,
    pub(crate) sink: Arc<Sink>,
    pub(crate) timeline: Mutex<Timeline>,
    pub(crate) control: Mutex<Control>,
    closing: AtomicBool,
}

/// A lock that goes on after a panic elsewhere: the data is plain.
pub(crate) fn lock<T>(m: &Mutex<T>) -> MutexGuard<'_, T> {
    m.lock().unwrap_or_else(std::sync::PoisonError::into_inner)
}

impl Shared {
    /// A reader for work belonging to `epoch`: already stopped when that is over.
    pub(crate) fn reader(&self, epoch: u64) -> Arc<ReaderCtl> {
        let mut control = lock(&self.control);
        let ctl = control.reader();
        if control.epoch != epoch {
            ctl.cancel();
        }
        ctl
    }

    pub(crate) fn output_event(&self, available: bool, message: Option<&str>) {
        lock(&self.timeline).system.push(Event::Output {
            available,
            message: message.map(str::to_owned),
        });
    }
}

enum OutputThread {
    Silent(Sender<()>),
    #[cfg(any(target_os = "windows", target_os = "linux"))]
    System(Sender<crate::system::Message>),
    Manual,
}

/// The player. Dropping it stops everything. Don't drop it from inside the listener.
pub struct Engine {
    shared: Arc<Shared>,
    commands: Sender<Command>,
    output: OutputThread,
    threads: Vec<JoinHandle<()>>,
}

impl std::fmt::Debug for Engine {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        f.debug_struct("Engine").finish_non_exhaustive()
    }
}

fn spawn(name: &str, work: impl FnOnce() + Send + 'static) -> std::io::Result<JoinHandle<()>> {
    thread::Builder::new().name(name.to_owned()).spawn(work)
}

impl Engine {
    /// Starts the engine. `listener` is called on the engine's own thread, in order; it should
    /// return quickly. A missing sound output is not an error here: it is an
    /// [`Event::Output`], and the engine keeps looking for one. Fails only when the system
    /// can't start a thread.
    pub fn new(
        config: EngineConfig,
        output: OutputKind,
        listener: impl Fn(Event) + Send + 'static,
    ) -> std::io::Result<Engine> {
        let format = match output {
            OutputKind::System => OutputFormat::default(),
            OutputKind::Silent(format) => format,
        };
        let mut engine = Engine::without_output(config, format, listener)?;
        let sink = Arc::clone(&engine.shared.sink);
        match output {
            OutputKind::Silent(_) => {
                let (stop, stopped) = mpsc::channel();
                engine.threads.push(spawn("encore-audio-silent", move || {
                    output::run_silent(&sink, &stopped);
                })?);
                engine.output = OutputThread::Silent(stop);
            }
            #[cfg(any(target_os = "windows", target_os = "linux"))]
            OutputKind::System => {
                let (send, receive) = mpsc::channel();
                let report = Reporter {
                    shared: Arc::clone(&engine.shared),
                    commands: engine.commands.clone(),
                };
                let again = send.clone();
                engine.threads.push(spawn("encore-audio-out", move || {
                    crate::system::run(&sink, &receive, &again, &report);
                })?);
                engine.output = OutputThread::System(send);
            }
            #[cfg(not(any(target_os = "windows", target_os = "linux")))]
            OutputKind::System => {
                engine
                    .shared
                    .output_event(false, Some("This system has no sound output here"));
            }
        }
        Ok(engine)
    }

    /// An engine whose output is driven by hand (tests and tools).
    pub fn manual(
        config: EngineConfig,
        format: OutputFormat,
        listener: impl Fn(Event) + Send + 'static,
    ) -> std::io::Result<(Engine, ManualOutput)> {
        let engine = Engine::without_output(config, format, listener)?;
        let output = ManualOutput::new(Arc::clone(&engine.shared.sink));
        Ok((engine, output))
    }

    fn without_output(
        config: EngineConfig,
        format: OutputFormat,
        listener: impl Fn(Event) + Send + 'static,
    ) -> std::io::Result<Engine> {
        let format = OutputFormat {
            rate: format.rate.max(1),
            channels: format.channels.max(1),
        };
        let ring = Arc::new(worker::ring_for(config, format));
        let shared = Arc::new(Shared {
            config,
            sink: Arc::new(Sink::new(Arc::clone(&ring), format)),
            timeline: Mutex::new(Timeline {
                epoch: 0,
                ring,
                rate: format.rate,
                segments: VecDeque::new(),
                loading: None,
                outbox: Vec::new(),
                system: Vec::new(),
                position_due: false,
                last_position: Instant::now(),
            }),
            control: Mutex::new(Control::default()),
            closing: AtomicBool::new(false),
        });
        let (commands, receive) = mpsc::channel();
        let mut engine = Engine {
            shared: Arc::clone(&shared),
            commands: commands.clone(),
            output: OutputThread::Manual,
            threads: Vec::new(),
        };
        let for_worker = Arc::clone(&shared);
        engine.threads.push(spawn("encore-audio-decode", move || {
            worker::run(for_worker, receive, commands, format);
        })?);
        engine.threads.push(spawn("encore-audio-events", move || {
            while !shared.closing.load(Ordering::Acquire) {
                let events = {
                    let paused = shared.sink.is_paused();
                    lock(&shared.timeline).watch(
                        paused,
                        shared.config.position_interval,
                        Instant::now(),
                    )
                };
                for event in events {
                    listener(event);
                }
                thread::sleep(WATCH);
            }
        })?);
        Ok(engine)
    }

    fn send(&self, command: Command) {
        // The decoder thread lives as long as the engine.
        let _ = self.commands.send(command);
    }

    /// Ends what was playing and returns the new ticket with its reader.
    fn begin(&self, loading: Option<(i64, i64)>) -> (u64, Arc<ReaderCtl>) {
        let mut control = lock(&self.shared.control);
        let ticket = control.ticket();
        control.epoch = ticket;
        control.cancel_all();
        let ctl = control.reader();
        let mut timeline = lock(&self.shared.timeline);
        timeline.epoch = ticket;
        timeline.segments.clear();
        timeline.outbox.clear();
        timeline.position_due = false;
        timeline.loading = loading.map(|(id, start_ms)| Loading {
            ticket,
            id,
            start_ms,
        });
        (ticket, ctl)
    }

    /// Plays `item` (or gets it ready, paused), in place of anything else. Returns its ticket.
    pub fn load(&self, item: Item, play: bool) -> u64 {
        let (ticket, ctl) = self.begin(Some((item.id, item.start_ms.max(0))));
        self.shared.sink.start(play);
        self.send(Command::Load { ticket, item, ctl });
        ticket
    }

    /// The song to follow the current one without a gap (`None`: no song). It replaces an
    /// earlier next song; the very last quarter second before the join is too late for that.
    /// Ignored when no song is loaded, or it has already played to its end with no next
    /// song: use [`Engine::load`] then.
    ///
    /// With [`Item::crossfade_ms`] above 0 the two songs overlap by that much (at most 12 s),
    /// the end of this one fading out as the next fades in. The end is held back for it as
    /// soon as the next song is set, so set it at least that long, plus the buffer, before
    /// the end. Less than a second of overlap left, or the next song not ready by the end:
    /// the join is gapless, exactly as without crossfade.
    pub fn set_next(&self, item: Option<Item>) -> Option<u64> {
        let Some(item) = item else {
            self.send(Command::ClearNext);
            return None;
        };
        let (ticket, ctl) = {
            let mut control = lock(&self.shared.control);
            let ticket = control.ticket();
            (ticket, control.reader())
        };
        self.send(Command::SetNext { ticket, item, ctl });
        Some(ticket)
    }

    pub fn play(&self) {
        self.shared.sink.set_paused(false);
    }

    pub fn pause(&self) {
        self.shared.sink.set_paused(true);
        lock(&self.shared.timeline).position_due = true;
    }

    /// Moves the song being heard to `position_ms`.
    pub fn seek(&self, position_ms: i64) {
        {
            let control = lock(&self.shared.control);
            // A read waiting on the network would hold the seek up.
            if let Some(reader) = control.decoding.upgrade()
                && reader.is_waiting()
            {
                reader.cancel();
            }
        }
        self.send(Command::Seek {
            position_ms: position_ms.max(0),
        });
    }

    /// The volume control's position, 0 to 1.
    pub fn set_volume(&self, level: f32) {
        self.shared.sink.set_volume(level);
    }

    /// The equalizer, heard from the sound device's next buffer (docs/adr/windows-0010). Off
    /// (the default), or on and flat, the sound is untouched.
    pub fn set_equalizer(&self, settings: EqSettings) {
        self.shared.sink.set_equalizer(settings);
    }

    /// Stops and forgets both songs.
    pub fn stop(&self) {
        let (ticket, _) = self.begin(None);
        self.send(Command::Stop { ticket });
    }

    /// `None` when nothing is loaded.
    pub fn status(&self) -> Option<Status> {
        let playing = !self.shared.sink.is_paused();
        let t = lock(&self.shared.timeline);
        if let Some(s) = t.segments.front() {
            let played = t.ring.played_frames();
            return Some(Status {
                ticket: s.ticket,
                id: s.id,
                position_ms: s.position_ms(played, t.rate),
                listened_ms: s.listened_ms(played, t.rate),
                duration_ms: s.duration_ms,
                playing,
                buffering: s.buffering,
            });
        }
        t.loading.map(|l| Status {
            ticket: l.ticket,
            id: l.id,
            position_ms: l.start_ms,
            listened_ms: 0,
            duration_ms: None,
            playing,
            buffering: true,
        })
    }
}

impl Drop for Engine {
    fn drop(&mut self) {
        self.shared.closing.store(true, Ordering::Release);
        {
            let mut control = lock(&self.shared.control);
            control.epoch = u64::MAX;
            control.cancel_all();
        }
        self.send(Command::Shutdown);
        match &self.output {
            // Each thread has gone already when its send fails.
            OutputThread::Silent(stop) => {
                let _ = stop.send(());
            }
            #[cfg(any(target_os = "windows", target_os = "linux"))]
            OutputThread::System(send) => {
                let _ = send.send(crate::system::Message::Stop);
            }
            OutputThread::Manual => {}
        }
        for thread in self.threads.drain(..) {
            // A thread that panicked has nothing left to stop.
            let _ = thread.join();
        }
    }
}

#[cfg(any(target_os = "windows", target_os = "linux"))]
struct Reporter {
    shared: Arc<Shared>,
    commands: Sender<Command>,
}

#[cfg(any(target_os = "windows", target_os = "linux"))]
impl crate::system::Report for Reporter {
    fn format(&self, format: OutputFormat) {
        // The engine has gone when this fails.
        let _ = self.commands.send(Command::Reformat(format));
    }

    fn available(&self, available: bool, message: Option<&str>) {
        self.shared.output_event(available, message);
    }
}
