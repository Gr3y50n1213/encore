//! What gets recorded (plan section 21, "Controls the user gets"; board 38): Learn from
//! my listening, Private listening and Guest, kept apart so none undoes another.
//!
//! - **Learn from my listening** is the profile's own choice, kept in its database and in
//!   force from the moment it opens, on every opening and switch, whatever the app does.
//! - **Private listening** is a session on top of it, on this device: turning it off goes
//!   back to the profile's choice, never to "learning on" by itself, and turning learning
//!   on or off leaves Private as it is. It ends after `smartPicks.privateListening
//!   EndsAfterHoursSilent` without a song starting, also while the app is closed, and a
//!   restart inside that time keeps it (its last activity is in the device registry).
//! - **Guest** is its own session (profiles.rs): nothing switches recording on during it.
//!
//! Every change of what is recorded sends `ListeningChanged` with the new state.

use std::sync::Arc;
use std::sync::atomic::Ordering;
use std::time::Duration;

use super::{EncoreCore, Inner, Profile, lock, now_ms};
use crate::api::types::*;
use crate::playlog::ListeningMode as LogMode;
use crate::tokens::tokens;

/// The profile's own choice, in its database.
const LEARNING_OFF_KEY: &str = "listening.learningOff";

/// Private listening's last activity, per profile, in the device registry.
fn private_key(profile_id: &str) -> String {
    format!("private/{profile_id}")
}

fn not_allowed(reason: &str) -> EncoreError {
    EncoreError::NotAllowed {
        reason: reason.to_owned(),
    }
}

impl Inner {
    /// The profile chose not to learn from its listening.
    pub(super) fn learning_off(&self, p: &Profile) -> Result<bool, EncoreError> {
        Ok(lock(&p.store)?.setting(LEARNING_OFF_KEY)?.as_deref() == Some("1"))
    }

    /// A Guest session (`start_guest`) is going.
    fn guest_session(&self) -> Result<bool, EncoreError> {
        Ok(lock(&self.registry)?
            .state(super::profiles::GUEST_STARTED)?
            .is_some())
    }

    pub(super) fn in_guest(&self, p: &Profile) -> Result<bool, EncoreError> {
        Ok(lock(&p.playback)?.log.mode() == LogMode::Guest
            || lock(&self.registry)?
                .state(super::profiles::GUEST_STARTED)?
                .is_some())
    }

    /// The state the app shows (Settings, the Now Playing badge).
    pub(super) fn listening_state_of(&self, p: &Profile) -> Result<ListeningState, EncoreError> {
        let pb = lock(&p.playback)?;
        let mode = pb.log.mode();
        let private = pb.private_last_activity_utc_ms;
        drop(pb);
        Ok(ListeningState {
            mode: match mode {
                LogMode::Normal => ListeningMode::Normal,
                LogMode::Private => ListeningMode::Private,
                LogMode::Guest => ListeningMode::Guest,
                LogMode::LearningOff => ListeningMode::LearningOff,
            },
            learning: !self.learning_off(p)?,
            private_listening: mode == LogMode::Private,
            private_ends_if_idle_utc_ms: (mode == LogMode::Private)
                .then(|| private.map(|t| t + tokens().private_ends_after_ms))
                .flatten(),
            guest: mode == LogMode::Guest,
        })
    }

    /// Put a mode in force: the play log, Private's clock (here and in the registry),
    /// the widgets, and `ListeningChanged` when anything changed.
    fn set_mode_now(
        &self,
        p: &Profile,
        mode: LogMode,
        private_since: Option<i64>,
    ) -> Result<(), EncoreError> {
        let before = self.listening_state_of(p)?;
        {
            let mut pb = lock(&p.playback)?;
            let store = lock(&p.store)?;
            let listened = pb.last_listened_ms;
            pb.log.set_mode(&store, mode, listened, now_ms())?;
            pb.private_last_activity_utc_ms = private_since.filter(|_| mode == LogMode::Private);
        }
        {
            let r = lock(&self.registry)?;
            match private_since.filter(|_| mode == LogMode::Private) {
                Some(t) => r.set_state(&private_key(&p.id), Some(&t.to_string()))?,
                None => r.set_state(&private_key(&p.id), None)?,
            }
        }
        if mode == LogMode::Guest {
            self.widgets_now();
        } else {
            self.widgets_soon();
        }
        let after = self.listening_state_of(p)?;
        if after != before {
            let mut e = CoreEvent::of(EventKind::ListeningChanged);
            e.listening = Some(after);
            self.emit(e);
        }
        Ok(())
    }

    /// Tell the app what is recorded now (Guest starting or ending).
    pub(super) fn emit_listening(&self, p: &Profile) {
        if let Ok(state) = self.listening_state_of(p) {
            let mut e = CoreEvent::of(EventKind::ListeningChanged);
            e.listening = Some(state);
            self.emit(e);
        }
    }

    /// The profile's own choice, without Private or Guest.
    fn chosen_mode(&self, p: &Profile) -> Result<LogMode, EncoreError> {
        Ok(if self.learning_off(p)? {
            LogMode::LearningOff
        } else {
            LogMode::Normal
        })
    }

    /// When a profile opens (or Guest ends): its own choice, and Private when this
    /// device had it on for this profile and it hasn't run out.
    pub(super) fn apply_listening(&self, p: &Profile) -> Result<(), EncoreError> {
        if lock(&p.playback)?.log.mode() == LogMode::Guest {
            return Ok(());
        }
        let since: Option<i64> = lock(&self.registry)?
            .state(&private_key(&p.id))?
            .and_then(|v| v.parse().ok());
        let alive = since.filter(|t| now_ms() - t <= tokens().private_ends_after_ms);
        let mode = match alive {
            Some(_) => LogMode::Private,
            None => self.chosen_mode(p)?,
        };
        self.set_mode_now(p, mode, alive)
    }

    /// Private listening ends after its hours of silence: back to the profile's choice.
    /// True when it ended now.
    pub(super) fn expire_private(&self, p: &Profile) -> Result<bool, EncoreError> {
        let last = {
            let pb = lock(&p.playback)?;
            if pb.log.mode() != LogMode::Private {
                return Ok(false);
            }
            pb.private_last_activity_utc_ms
        };
        let due = last.is_none_or(|t| now_ms() - t > tokens().private_ends_after_ms);
        if due {
            let mode = self.chosen_mode(p)?;
            self.set_mode_now(p, mode, None)?;
        }
        Ok(due)
    }

    /// A handed-off session was private on the other device: Private listening goes on here
    /// too. True when this call turned it on. Runs inside the runtime (a live message).
    pub(super) fn private_for_handoff(self: &Arc<Self>, p: &Profile) -> Result<bool, EncoreError> {
        if lock(&p.playback)?.log.mode() == LogMode::Private {
            return Ok(false);
        }
        self.set_mode_now(p, LogMode::Private, Some(now_ms()))?;
        if !self.private_watch.swap(true, Ordering::SeqCst) {
            tokio::spawn(self.clone().private_watch_loop());
        }
        Ok(true)
    }

    /// While Private listening is on, ends it when its hours of silence are up, with
    /// `ListeningChanged`, even when nothing else happens.
    async fn private_watch_loop(self: Arc<Self>) {
        loop {
            let deadline = self.profile().ok().and_then(|p| {
                let pb = lock(&p.playback).ok()?;
                (pb.log.mode() == LogMode::Private).then(|| {
                    pb.private_last_activity_utc_ms.unwrap_or(0) + tokens().private_ends_after_ms
                })
            });
            let Some(deadline) = deadline else { break };
            let wait = (deadline - now_ms()).max(0) as u64 + 1_000;
            tokio::time::sleep(Duration::from_millis(wait.min(60_000))).await;
            if let Ok(p) = self.profile() {
                let _ = self.expire_private(&p);
            }
        }
        self.private_watch.store(false, Ordering::SeqCst);
    }

    /// A song started under Private listening: its clock starts again (kept across a
    /// restart).
    pub(super) fn private_activity(&self, p: &Profile, now: i64) -> Result<(), EncoreError> {
        let private = {
            let mut pb = lock(&p.playback)?;
            if pb.log.mode() != LogMode::Private {
                return Ok(());
            }
            pb.private_last_activity_utc_ms = Some(now);
            true
        };
        if private {
            lock(&self.registry)?.set_state(&private_key(&p.id), Some(&now.to_string()))?;
        }
        Ok(())
    }
}

impl EncoreCore {
    /// While Private listening is on, a timer ends it when its hours of silence are up,
    /// with `ListeningChanged`, even when nothing else happens. One at a time.
    pub(super) fn watch_private(&self) {
        let Some(rt) = self.rt.as_ref() else { return };
        if self.inner.private_watch.swap(true, Ordering::SeqCst) {
            return;
        }
        rt.spawn(self.inner.clone().private_watch_loop());
    }

    /// Change what is recorded the old way, one mode for all (kept for apps built on it):
    /// `Normal` turns learning on and Private off; `Private` turns Private on (learning
    /// stays as chosen); `LearningOff` turns learning off (Private stays as it is);
    /// `Guest` records nothing until the next mode change or profile opening. During a
    /// Guest session (`start_guest`) only `Guest` is accepted: `NotAllowed` otherwise,
    /// so nothing can start recording a guest. Prefer `set_learning` and
    /// `set_private_listening`.
    pub(super) fn change_listening_mode(&self, mode: ListeningMode) -> Result<(), EncoreError> {
        let p = self.inner.profile()?;
        // `set_listening_mode(Guest)` alone can be left the same way; a Guest session
        // can't (only `end_guest` ends it).
        if mode != ListeningMode::Guest && self.inner.guest_session()? {
            return Err(not_allowed(
                "Guest is on: nothing is recorded until Guest ends",
            ));
        }
        match mode {
            ListeningMode::Normal => {
                lock(&p.store)?.set_setting(LEARNING_OFF_KEY, "0")?;
                self.inner.set_mode_now(&p, LogMode::Normal, None)
            }
            ListeningMode::Private => self.private(&p, true),
            ListeningMode::LearningOff => self.learning(&p, false),
            ListeningMode::Guest => self.inner.set_mode_now(&p, LogMode::Guest, None),
        }
    }

    pub(super) fn private(&self, p: &Profile, on: bool) -> Result<(), EncoreError> {
        if on {
            let since = {
                let pb = lock(&p.playback)?;
                (pb.log.mode() == LogMode::Private)
                    .then_some(pb.private_last_activity_utc_ms)
                    .flatten()
            }
            .unwrap_or_else(now_ms);
            self.inner.set_mode_now(p, LogMode::Private, Some(since))?;
            self.watch_private();
            Ok(())
        } else {
            let mode = self.inner.chosen_mode(p)?;
            self.inner.set_mode_now(p, mode, None)
        }
    }

    fn learning(&self, p: &Profile, on: bool) -> Result<(), EncoreError> {
        lock(&p.store)?.set_setting(LEARNING_OFF_KEY, if on { "0" } else { "1" })?;
        let (mode, since) = {
            let pb = lock(&p.playback)?;
            (pb.log.mode(), pb.private_last_activity_utc_ms)
        };
        // Private stays on; otherwise the new choice is in force now.
        if mode == LogMode::Private {
            self.inner.set_mode_now(p, LogMode::Private, since)
        } else {
            let mode = self.inner.chosen_mode(p)?;
            self.inner.set_mode_now(p, mode, None)
        }
    }
}

#[cfg_attr(feature = "uniffi", uniffi::export)]
impl EncoreCore {
    /// What is recorded now, for Settings ("Learn from my listening") and the Private
    /// listening badge. `ListeningChanged` brings each change, Private's end included.
    pub fn listening_state(&self) -> Result<ListeningState, EncoreError> {
        let p = self.inner.profile()?;
        self.inner.expire_private(&p)?;
        self.inner.listening_state_of(&p)
    }

    /// Learn from my listening, on or off, for the open profile (kept in it, on every
    /// device that opens it here, from the moment it opens). Private listening stays as
    /// it is. `NotAllowed` during Guest.
    pub fn set_learning(&self, on: bool) -> Result<ListeningState, EncoreError> {
        let p = self.inner.profile()?;
        if self.inner.in_guest(&p)? {
            return Err(not_allowed("Settings can't be changed in Guest mode"));
        }
        self.learning(&p, on)?;
        self.sync_soon();
        self.inner.listening_state_of(&p)
    }

    /// Private listening on or off. Off goes back to the profile's choice (learning on or
    /// off). It also ends by itself after `smartPicks.privateListeningEndsAfterHoursSilent`
    /// without a song starting, and stays on across a restart until then. `NotAllowed`
    /// during Guest.
    pub fn set_private_listening(&self, on: bool) -> Result<ListeningState, EncoreError> {
        let p = self.inner.profile()?;
        if self.inner.in_guest(&p)? {
            return Err(not_allowed("Guest is on: nothing is recorded anyway"));
        }
        self.private(&p, on)?;
        self.sync_soon();
        self.inner.listening_state_of(&p)
    }
}
