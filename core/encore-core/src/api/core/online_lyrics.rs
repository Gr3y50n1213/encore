//! Lyrics from LRCLIB for songs whose media server and files have none (plan section 4,
//! "Lyrics pipeline"; DECISIONS.md: "LRCLIB only, off by default, through the companion
//! server"; ADR core-0027).
//!
//! The device never talks to LRCLIB: it asks its companion server (`POST /lyrics/lookup`)
//! with the song's title, artist, album and length only, and the server asks LRCLIB,
//! caches the answer for every profile and keeps to LRCLIB's rate. Off until the profile
//! turns it on; a profile with no companion server says it needs one. Lyrics found this
//! way are kept like any other (`origin` Provider, `provider` "LRCLIB").

use encore_lyrics::{Lyrics, Origin, Rules};
use encore_store::TrackRow;

use super::{EncoreCore, Inner, Profile, lock, sync_loop};
use crate::api::types::*;

/// The one online provider (the owner's choice).
pub(crate) const PROVIDER: &str = "LRCLIB";

const KEY: &str = "lyrics.online";

/// What the switch says.
pub(super) const PRIVACY: &str = "When a song has no lyrics on your music server or in its \
    file, your companion server looks for them on LRCLIB (lrclib.net), a free and open \
    lyrics library. Only the song's title, artist, album and length are sent, by your \
    companion server, never by this device: nothing about you, your account or the rest of \
    your listening. LRCLIB sees your companion server's internet address and the songs it \
    asks about. Answers are kept on the server, so each song is asked about once for \
    everyone who uses it. Off unless you turn it on.";

/// What the companion said.
pub(super) enum Found {
    Lyrics(Lyrics),
    /// LRCLIB has none (kept, like a media server's "none").
    None,
    /// Not now (offline, the server or LRCLIB busy): ask again later, keep nothing.
    Later,
}

impl Inner {
    pub(super) fn online_lyrics_on(&self, p: &Profile) -> Result<bool, EncoreError> {
        Ok(lock(&p.store)?.setting(KEY)?.as_deref() == Some("1"))
    }

    /// On, and a companion server to ask.
    pub(super) fn online_lyrics_ready(&self, p: &Profile) -> Result<bool, EncoreError> {
        Ok(self.online_lyrics_on(p)? && lock(&p.companion)?.is_some())
    }

    pub(super) fn online_lyrics_state(&self, p: &Profile) -> Result<OnlineLyrics, EncoreError> {
        let enabled = self.online_lyrics_on(p)?;
        let has_companion = lock(&p.companion)?.is_some()
            || lock(&p.store)?
                .setting(sync_loop::URL_KEY)?
                .is_some_and(|u| !u.is_empty());
        Ok(OnlineLyrics {
            enabled,
            provider: PROVIDER.to_owned(),
            state: match (enabled, has_companion) {
                (false, _) => OnlineLyricsState::Off,
                (true, false) => OnlineLyricsState::NeedsCompanion,
                (true, true) => OnlineLyricsState::Ready,
            },
            privacy: PRIVACY.to_owned(),
        })
    }

    /// Ask the companion server for this song's lyrics.
    pub(super) async fn online_lyrics_for(
        &self,
        p: &Profile,
        track: &TrackRow,
        rules: &Rules,
        again: bool,
    ) -> Found {
        let Some(s) = lock(&p.companion).ok().and_then(|c| c.clone()) else {
            return Found::Later;
        };
        let album = track.album_title.clone();
        let reply = sync_loop::signed(self, &s, |a| {
            let (s, album) = (&s, &album);
            async move {
                s.client
                    .lyrics_lookup(
                        &a,
                        &track.title,
                        &track.artist,
                        album.as_deref(),
                        track.duration_ms,
                        again,
                    )
                    .await
            }
        })
        .await;
        let Ok(v) = reply else {
            return Found::Later;
        };
        match v["status"].as_str() {
            Some("found") => {
                let text = v["synced"]
                    .as_str()
                    .filter(|t| !t.trim().is_empty())
                    .or_else(|| v["plain"].as_str().filter(|t| !t.trim().is_empty()));
                match text.and_then(|t| encore_lyrics::parse(t, Origin::Provider, rules).ok()) {
                    Some(Some(l)) => Found::Lyrics(l),
                    _ if v["instrumental"].as_bool() == Some(true) => Found::Lyrics(instrumental()),
                    _ => Found::None,
                }
            }
            Some("none") => Found::None,
            _ => Found::Later,
        }
    }
}

/// LRCLIB says the song has no words: the dots and the title only.
fn instrumental() -> Lyrics {
    Lyrics {
        sync: encore_lyrics::SyncLevel::Unsynced,
        origin: Origin::Provider,
        format: encore_lyrics::Format::Plain,
        lines: Vec::new(),
        agents: Vec::new(),
        gaps: Vec::new(),
        instrumental: true,
        language: None,
    }
}

#[cfg_attr(feature = "uniffi", uniffi::export)]
impl EncoreCore {
    /// The open profile's "Find lyrics online" setting (Settings > Lyrics and Settings >
    /// Privacy): LRCLIB, off by default; `state` says whether it works now (it needs a
    /// companion server) and `privacy` what it sends. Synchronous.
    pub fn online_lyrics(&self) -> Result<OnlineLyrics, EncoreError> {
        let p = self.inner.profile()?;
        self.inner.online_lyrics_state(&p)
    }

    /// Turn "Find lyrics online" on or off for the open profile. On without a companion
    /// server is kept, with `NeedsCompanion`, and works once one is connected. Songs that
    /// had no lyrics are looked up the next time they open. `NotAllowed` in Guest.
    pub fn set_online_lyrics(&self, enabled: bool) -> Result<OnlineLyrics, EncoreError> {
        let p = self.inner.profile()?;
        if lock(&p.playback)?.log.mode() == crate::playlog::ListeningMode::Guest {
            return Err(EncoreError::NotAllowed {
                reason: "Settings can't be changed in Guest mode".into(),
            });
        }
        {
            let store = lock(&p.store)?;
            store.set_setting(KEY, if enabled { "1" } else { "0" })?;
            // Songs kept as "no lyrics" are asked again now.
            if enabled {
                store.forget_missing_lyrics()?;
            }
        }
        self.inner.online_lyrics_state(&p)
    }
}
