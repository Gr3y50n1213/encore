//! The audio player's events on their way to Dart. Outside `api`, so
//! flutter_rust_bridge doesn't expose it.

use std::sync::{Mutex, MutexGuard};

use crate::api::audio::AudioEvent;
use crate::api::desktop::DesktopMediaCommand;
use crate::frb_generated::StreamSink;

/// Events kept for a listener that hasn't come yet.
const BACKLOG: usize = 64;

#[derive(Default)]
pub(crate) struct Listener {
    pub(crate) sink: Option<StreamSink<AudioEvent>>,
    pub(crate) waiting: Vec<AudioEvent>,
}

impl Listener {
    pub(crate) fn tell(&mut self, event: AudioEvent) {
        match &self.sink {
            // A closed stream (the app stopped listening) is not an error.
            Some(sink) => {
                let _ = sink.add(event);
            }
            None => {
                if self.waiting.len() >= BACKLOG {
                    self.waiting.remove(0);
                }
                self.waiting.push(event);
            }
        }
    }
}

pub(crate) fn held(listener: &Mutex<Listener>) -> MutexGuard<'_, Listener> {
    listener
        .lock()
        .unwrap_or_else(std::sync::PoisonError::into_inner)
}

/// The media keys on their way to Dart, kept like the player's events until a
/// listener comes.
#[derive(Default)]
pub(crate) struct CommandListener {
    pub(crate) sink: Option<StreamSink<DesktopMediaCommand>>,
    pub(crate) waiting: Vec<DesktopMediaCommand>,
}

impl CommandListener {
    pub(crate) fn tell(&mut self, command: DesktopMediaCommand) {
        match &self.sink {
            // A closed stream (the app stopped listening) is not an error.
            Some(sink) => {
                let _ = sink.add(command);
            }
            None => {
                if self.waiting.len() >= BACKLOG {
                    self.waiting.remove(0);
                }
                self.waiting.push(command);
            }
        }
    }
}

pub(crate) fn locked(listener: &Mutex<CommandListener>) -> MutexGuard<'_, CommandListener> {
    listener
        .lock()
        .unwrap_or_else(std::sync::PoisonError::into_inner)
}
