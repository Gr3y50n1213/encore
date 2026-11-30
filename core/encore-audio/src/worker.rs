//! The decoder thread: opens songs, decodes them into the ring one after another, and does the
//! seeks. Only this thread writes the ring.
//!
//! Songs are decoded ahead of what is heard, so at a join the decoder is already in the next
//! song while the output still plays the one before. Changing the next song, or seeking, then
//! means taking that back.

use std::collections::VecDeque;
use std::sync::Arc;
use std::sync::mpsc::{Receiver, RecvTimeoutError, Sender};
use std::thread;
use std::time::Duration;

use crate::decode::{SongDecoder, Step};
use crate::engine::{EngineConfig, Event, Segment, Shared, lock};
use crate::error::Failure;
use crate::output::OutputFormat;
use crate::pipe::Pipe;
use crate::ring::Ring;
use crate::source::{Item, ReaderCtl};

/// How long the thread rests when there is nothing to decode.
const REST: Duration = Duration::from_millis(5);

pub(crate) enum Command {
    Load {
        ticket: u64,
        item: Item,
        ctl: Arc<ReaderCtl>,
    },
    SetNext {
        ticket: u64,
        item: Item,
        ctl: Arc<ReaderCtl>,
    },
    ClearNext,
    Seek {
        position_ms: i64,
    },
    Stop {
        ticket: u64,
    },
    /// The next song has opened (or not).
    Opened {
        ticket: u64,
        song: Box<Result<SongDecoder, Failure>>,
    },
    /// The output wants another format.
    Reformat(OutputFormat),
    Shutdown,
}

pub(crate) fn ring_for(config: EngineConfig, format: OutputFormat) -> Ring {
    let frames = (config.buffer.as_secs_f64() * f64::from(format.rate)) as usize;
    // Never so small that the joins and take-backs have no room.
    Ring::new(
        frames.max(format.rate as usize),
        usize::from(format.channels),
    )
}

/// A song the decoder holds.
struct Lane {
    ticket: u64,
    item: Item,
    song: Option<SongDecoder>,
    /// Nothing more to decode.
    finished: bool,
    /// Its end in the ring is set.
    closed: bool,
    /// A read was stopped: open it again before decoding more.
    broken: bool,
}

impl Lane {
    fn new(ticket: u64, item: Item, song: SongDecoder) -> Lane {
        Lane {
            ticket,
            item,
            song: Some(song),
            finished: false,
            closed: false,
            broken: false,
        }
    }
}

/// The song to follow.
enum Next {
    None,
    Opening {
        ticket: u64,
        item: Item,
        ctl: Arc<ReaderCtl>,
    },
    Ready(Box<Lane>),
}

struct Worker {
    shared: Arc<Shared>,
    commands: Sender<Command>,
    format: OutputFormat,
    ring: Arc<Ring>,
    pipe: Pipe,
    /// The epoch this thread's songs belong to.
    epoch: u64,
    /// Songs fully decoded and still being heard, oldest first.
    behind: Vec<Lane>,
    /// The song being decoded.
    current: Option<Lane>,
    next: Next,
    /// Samples at the output's rate, waiting for room in the ring.
    pending: Vec<f32>,
    pushed: usize,
    raw: Vec<f32>,
}

pub(crate) fn run(
    shared: Arc<Shared>,
    receive: Receiver<Command>,
    commands: Sender<Command>,
    format: OutputFormat,
) {
    let ring = Arc::clone(&lock(&shared.timeline).ring);
    let mut worker = Worker {
        shared,
        commands,
        format,
        ring,
        pipe: Pipe::new(format.rate, usize::from(format.channels)),
        epoch: 0,
        behind: Vec::new(),
        current: None,
        next: Next::None,
        pending: Vec::new(),
        pushed: 0,
        raw: Vec::new(),
    };
    let mut queue = VecDeque::new();
    loop {
        queue.extend(receive.try_iter());
        if let Some(command) = queue.pop_front() {
            // Of several seeks waiting, only the last matters.
            let superseded = matches!(command, Command::Seek { .. })
                && queue.iter().any(|c| {
                    matches!(
                        c,
                        Command::Seek { .. } | Command::Load { .. } | Command::Stop { .. }
                    )
                });
            if matches!(command, Command::Shutdown) {
                return;
            }
            if !superseded {
                worker.handle(command);
            }
            continue;
        }
        worker.prune();
        if !worker.produce() {
            match receive.recv_timeout(REST) {
                Ok(command) => queue.push_back(command),
                Err(RecvTimeoutError::Timeout) => {}
                Err(RecvTimeoutError::Disconnected) => return,
            }
        }
    }
}

impl Worker {
    fn channels(&self) -> usize {
        usize::from(self.format.channels)
    }

    /// Frames a take-back must stay ahead of the output.
    fn margin(&self) -> usize {
        self.format.rate as usize / 4
    }

    fn handle(&mut self, command: Command) {
        match command {
            Command::Load { ticket, item, ctl } => self.load(ticket, item, ctl),
            Command::SetNext { ticket, item, ctl } => self.set_next(ticket, item, ctl),
            Command::ClearNext => {
                self.take_back_chain();
                self.drop_next();
            }
            Command::Seek { position_ms } => self.seek(position_ms),
            Command::Stop { ticket } => {
                if lock(&self.shared.timeline).epoch == ticket {
                    self.clear(ticket);
                }
            }
            Command::Opened { ticket, song } => self.opened(ticket, *song),
            Command::Reformat(format) => self.reformat(format),
            Command::Shutdown => {}
        }
    }

    /// Forgets every song and everything not yet heard.
    fn clear(&mut self, epoch: u64) {
        self.epoch = epoch;
        self.behind.clear();
        self.current = None;
        self.drop_next();
        self.drop_pending();
        let _timeline = lock(&self.shared.timeline);
        self.ring.discard_all();
    }

    fn drop_pending(&mut self) {
        self.pipe.reset();
        self.pending.clear();
        self.pushed = 0;
    }

    fn drop_next(&mut self) {
        if let Next::Opening { ctl, .. } = std::mem::replace(&mut self.next, Next::None) {
            ctl.cancel();
        }
    }

    fn decoding(&self, ctl: &Arc<ReaderCtl>) {
        lock(&self.shared.control).decoding = Arc::downgrade(ctl);
    }

    fn load(&mut self, ticket: u64, item: Item, ctl: Arc<ReaderCtl>) {
        if lock(&self.shared.timeline).epoch != ticket {
            return; // A later load or stop is on its way.
        }
        self.clear(ticket);
        let start_ms = item.start_ms.max(0);
        let opened = SongDecoder::open(&item, start_ms, self.channels(), ctl);
        let mut timeline = lock(&self.shared.timeline);
        if timeline.epoch != ticket {
            return;
        }
        timeline.loading = None;
        match opened {
            Ok(song) => {
                timeline.outbox.push(Event::Ready {
                    ticket,
                    id: item.id,
                    duration_ms: song.duration_ms,
                });
                timeline.segments.push_back(Segment::new(
                    ticket,
                    item.id,
                    self.ring.written_frames(),
                    start_ms,
                    song.duration_ms,
                ));
                drop(timeline);
                self.decoding(&song.ctl);
                self.current = Some(Lane::new(ticket, item, song));
            }
            Err(failure) => timeline.outbox.push(Event::Failed {
                ticket,
                id: item.id,
                failure,
                position_ms: start_ms,
                listened_ms: 0,
            }),
        }
    }

    fn set_next(&mut self, ticket: u64, item: Item, ctl: Arc<ReaderCtl>) {
        if self.current.is_none() {
            return;
        }
        self.take_back_chain();
        self.drop_next();
        self.open_next(ticket, item, ctl);
    }

    /// Opens the next song on its own thread, so the current one keeps decoding.
    fn open_next(&mut self, ticket: u64, item: Item, ctl: Arc<ReaderCtl>) {
        let commands = self.commands.clone();
        let channels = self.channels();
        let for_thread = (item.clone(), Arc::clone(&ctl));
        let spawned = thread::Builder::new()
            .name("encore-audio-open".to_owned())
            .spawn(move || {
                let (item, ctl) = for_thread;
                let song = SongDecoder::open(&item, item.start_ms.max(0), channels, ctl);
                // The engine has gone when this fails.
                let _ = commands.send(Command::Opened {
                    ticket,
                    song: Box::new(song),
                });
            });
        match spawned {
            Ok(_) => self.next = Next::Opening { ticket, item, ctl },
            Err(_) => lock(&self.shared.timeline).outbox.push(Event::NextFailed {
                ticket,
                id: item.id,
                failure: Failure::unsupported(),
            }),
        }
    }

    fn opened(&mut self, ticket: u64, song: Result<SongDecoder, Failure>) {
        if !matches!(&self.next, Next::Opening { ticket: t, .. } if *t == ticket) {
            return; // Replaced meanwhile.
        }
        let Next::Opening { item, ctl, .. } = std::mem::replace(&mut self.next, Next::None) else {
            return;
        };
        let mut timeline = lock(&self.shared.timeline);
        if timeline.epoch != self.epoch || ctl.is_cancelled() {
            return;
        }
        match song {
            Ok(song) => {
                timeline.outbox.push(Event::Ready {
                    ticket,
                    id: item.id,
                    duration_ms: song.duration_ms,
                });
                self.next = Next::Ready(Box::new(Lane::new(ticket, item, song)));
            }
            Err(failure) => timeline.outbox.push(Event::NextFailed {
                ticket,
                id: item.id,
                failure,
            }),
        }
    }

    /// When the next song is already in the ring but not yet heard, removes it, so another
    /// can take its place.
    fn take_back_chain(&mut self) {
        let margin = self.margin();
        let mut timeline = lock(&self.shared.timeline);
        if timeline.epoch != self.epoch || timeline.segments.len() < 2 {
            return;
        }
        let Some(start) = timeline.segments.back().map(|s| s.start) else {
            return;
        };
        if !self.ring.truncate(start, margin) {
            return; // About to be heard: too late.
        }
        timeline.segments.pop_back();
        let written = self.ring.written_frames();
        if let Some(last) = timeline.segments.back_mut() {
            last.end = Some(last.end.map_or(written, |end| end.min(written)));
        }
        drop(timeline);
        self.current = self.behind.pop();
        self.drop_pending();
    }

    fn seek(&mut self, position_ms: i64) {
        let mut timeline = lock(&self.shared.timeline);
        if timeline.epoch != self.epoch {
            return;
        }
        let rate = timeline.rate;
        let played = self.ring.played_frames();
        let Some(front) = timeline.segments.front() else {
            return;
        };
        let ticket = front.ticket;
        let target = front
            .duration_ms
            .map_or(position_ms, |length| position_ms.min(length));
        let listened = front.listened_before_ms + front.heard_ms(played, rate);
        let start = self.ring.discard_all();
        timeline.segments.truncate(1);
        if let Some(s) = timeline.segments.front_mut() {
            s.start = start;
            s.base_ms = target;
            s.end = None;
            s.failure = None;
            s.listened_before_ms = listened;
        }
        timeline.position_due = true;
        drop(timeline);
        self.drop_pending();
        self.return_to(ticket);
        self.move_current(target, false);
    }

    /// Makes the heard song the one being decoded again. A song after it, already begun,
    /// goes back to waiting as the next one.
    fn return_to(&mut self, ticket: u64) {
        if self.current.as_ref().is_some_and(|l| l.ticket == ticket) {
            return;
        }
        let Some(at) = self.behind.iter().position(|l| l.ticket == ticket) else {
            return;
        };
        let mut later = self.behind.split_off(at);
        let heard = later.remove(0);
        later.extend(self.current.take());
        self.current = Some(heard);
        if later.is_empty() {
            return;
        }
        let follower = later.remove(0);
        self.drop_next();
        self.requeue(follower);
    }

    /// Puts a begun song back as the next one, from its start.
    fn requeue(&mut self, mut lane: Lane) {
        let start_ms = lane.item.start_ms.max(0);
        // A reader a seek stopped can't be read again, even when its song seeks.
        let rewound = !lane.broken
            && lane
                .song
                .as_mut()
                .is_some_and(|s| !s.ctl.is_cancelled() && s.seek(start_ms));
        if rewound {
            lane.finished = false;
            lane.closed = false;
            self.next = Next::Ready(Box::new(lane));
        } else {
            let ctl = self.shared.reader(self.epoch);
            self.open_next(lane.ticket, lane.item, ctl);
        }
    }

    /// Takes the current song to `target`: by seeking, or by opening it again.
    fn move_current(&mut self, target: i64, reopen: bool) {
        let channels = self.channels();
        let epoch = self.epoch;
        let Some(lane) = self.current.as_mut() else {
            return;
        };
        lane.finished = false;
        lane.closed = false;
        let moved = !reopen
            && !lane.broken
            && lane
                .song
                .as_mut()
                .is_some_and(|s| !s.ctl.is_cancelled() && s.seek(target) && !s.ctl.is_cancelled());
        lane.broken = false;
        if moved {
            if let Some(song) = &lane.song {
                let ctl = Arc::clone(&song.ctl);
                self.decoding(&ctl);
            }
            return;
        }
        lane.song = None;
        let item = lane.item.clone();
        let ctl = self.shared.reader(epoch);
        self.decoding(&ctl);
        let opened = SongDecoder::open(&item, target, channels, Arc::clone(&ctl));
        match opened {
            Ok(song) => {
                if let Some(lane) = self.current.as_mut() {
                    lane.song = Some(song);
                }
            }
            // Stopped for a newer command, which will set things right.
            Err(_) if ctl.is_cancelled() => {
                if let Some(lane) = self.current.as_mut() {
                    lane.broken = true;
                }
            }
            Err(failure) => self.fail(failure),
        }
    }

    fn reformat(&mut self, format: OutputFormat) {
        if format == self.format || format.rate == 0 || format.channels == 0 {
            return;
        }
        let ring = Arc::new(ring_for(self.shared.config, format));
        let mut timeline = lock(&self.shared.timeline);
        let old_rate = timeline.rate;
        let played = self.ring.played_frames();
        // Where the heard song is, to carry on from there.
        let resume = timeline.segments.front().map(|s| {
            let heard = s.heard_ms(played, old_rate);
            (s.ticket, s.base_ms + heard, s.listened_before_ms + heard)
        });
        timeline.ring = Arc::clone(&ring);
        timeline.rate = format.rate;
        timeline.segments.truncate(1);
        if let (Some(s), Some((_, position, listened))) = (timeline.segments.front_mut(), resume) {
            s.start = 0;
            s.base_ms = position;
            s.end = None;
            s.listened_before_ms = listened;
        }
        self.shared.sink.replace(Arc::clone(&ring), format);
        drop(timeline);
        let old_channels = self.format.channels;
        self.format = format;
        self.ring = ring;
        self.pipe = Pipe::new(format.rate, usize::from(format.channels));
        self.drop_pending();
        if let Some((ticket, position, _)) = resume {
            self.return_to(ticket);
            self.move_current(position, true);
        }
        // A waiting song was opened for the old channel count.
        if old_channels != format.channels {
            match std::mem::replace(&mut self.next, Next::None) {
                Next::Ready(lane) => {
                    let ctl = self.shared.reader(self.epoch);
                    self.open_next(lane.ticket, lane.item, ctl);
                }
                Next::Opening { ticket, item, ctl } => {
                    ctl.cancel();
                    let ctl = self.shared.reader(self.epoch);
                    self.open_next(ticket, item, ctl);
                }
                Next::None => {}
            }
        }
    }

    /// Drops songs that have been heard.
    fn prune(&mut self) {
        let timeline = lock(&self.shared.timeline);
        if timeline.epoch != self.epoch {
            return;
        }
        let heard = |ticket: u64| !timeline.segments.iter().any(|s| s.ticket == ticket);
        self.behind.retain(|l| !heard(l.ticket));
        if matches!(self.next, Next::None)
            && self
                .current
                .as_ref()
                .is_some_and(|l| l.closed && heard(l.ticket))
        {
            self.current = None;
        }
    }

    /// One piece of work toward a full ring. False: nothing to do now.
    fn produce(&mut self) -> bool {
        if self.pushed < self.pending.len() {
            let n = self.ring.push(&self.pending[self.pushed..]);
            self.pushed += n;
            if self.pushed < self.pending.len() {
                return n > 0;
            }
        }
        self.pending.clear();
        self.pushed = 0;
        let Some(lane) = self.current.as_mut() else {
            return false;
        };
        if !lane.finished {
            if lane.broken || self.ring.free_frames() == 0 {
                return false;
            }
            let Some(song) = lane.song.as_mut() else {
                return false;
            };
            match song.step(&mut self.raw) {
                Ok(Step::Audio { rate }) => self.pipe.feed(rate, &self.raw, &mut self.pending),
                Ok(Step::End) => lane.finished = true,
                Err(_) if song.ctl.is_cancelled() => lane.broken = true,
                Err(failure) => self.fail(failure),
            }
            return true;
        }
        let closed = lane.closed;
        let ready_rate = match &self.next {
            Next::Ready(next) => next.song.as_ref().map(|s| s.rate),
            _ => None,
        };
        if !closed {
            match ready_rate {
                // The same rate: the next song continues through the resampler.
                Some(rate) if self.pipe.carries(rate) => {
                    let join = self.ring.written_frames() + self.pipe.frames_owed();
                    self.close(join);
                    self.chain(join);
                    return true;
                }
                Some(_) => {}
                // A late next song can still join smoothly until the sound runs low.
                None => {
                    if self.ring.available_frames() > self.format.rate as usize / 5 {
                        return false;
                    }
                }
            }
            self.pipe.flush(&mut self.pending);
            if self.pending.is_empty() {
                let end = self.ring.written_frames();
                self.close(end);
            }
            return true;
        }
        if ready_rate.is_some() {
            let start = self.ring.written_frames();
            self.chain(start);
            return true;
        }
        false
    }

    /// Sets where the current song ends in the ring.
    fn close(&mut self, end: u64) {
        let Some(lane) = self.current.as_mut() else {
            return;
        };
        lane.closed = true;
        let mut timeline = lock(&self.shared.timeline);
        if timeline.epoch != self.epoch {
            return;
        }
        if let Some(s) = timeline
            .segments
            .iter_mut()
            .find(|s| s.ticket == lane.ticket)
        {
            s.end = Some(end);
        }
    }

    /// The next song becomes the one being decoded, starting at ring frame `start`.
    fn chain(&mut self, start: u64) {
        let lane = match std::mem::replace(&mut self.next, Next::None) {
            Next::Ready(lane) => *lane,
            other => {
                self.next = other;
                return;
            }
        };
        let Some(song) = &lane.song else {
            return;
        };
        let ctl = Arc::clone(&song.ctl);
        {
            let mut timeline = lock(&self.shared.timeline);
            if timeline.epoch != self.epoch {
                return;
            }
            timeline.segments.push_back(Segment::new(
                lane.ticket,
                lane.item.id,
                start,
                lane.item.start_ms.max(0),
                song.duration_ms,
            ));
        }
        self.decoding(&ctl);
        self.behind.extend(self.current.replace(lane));
    }

    /// The current song stops here. Nothing follows it: the app decides what to try.
    fn fail(&mut self, failure: Failure) {
        self.drop_next();
        self.drop_pending();
        let Some(lane) = self.current.as_mut() else {
            return;
        };
        lane.finished = true;
        lane.closed = true;
        let end = self.ring.written_frames();
        let mut timeline = lock(&self.shared.timeline);
        if timeline.epoch != self.epoch {
            return;
        }
        if let Some(s) = timeline
            .segments
            .iter_mut()
            .find(|s| s.ticket == lane.ticket)
        {
            s.end = Some(end.max(s.start));
            s.failure = Some(failure);
        }
    }
}
