//! The profile's synced choices (CORE-API 17, ADR core-0034): Recap off, Delete past
//! recaps, Made for you. Each is an event, so every device of the profile and the
//! companion server follow it.

use encore_store::{EventRecord, MIXES_CHOICE, RECAP_CHOICE, Store};
use serde_json::{Value, json};

use super::{EncoreCore, Profile, lock, now_ms, sync_loop};
use crate::api::types::*;
use crate::playlog::ListeningMode;
use crate::recap_input;

impl EncoreCore {
    /// Apply a choice here, keep its event and send it.
    fn choose(
        &self,
        p: &Profile,
        kind: &str,
        payload: Value,
        apply: impl FnOnce(&Store, &str) -> encore_store::Result<bool>,
    ) -> Result<(), EncoreError> {
        if lock(&p.playback)?.log.mode() == ListeningMode::Guest {
            return Err(EncoreError::NotAllowed {
                reason: "Settings can't be changed in Guest mode".into(),
            });
        }
        let now = now_ms();
        let hlc = lock(&p.edits_clock)?.tick(now).to_string();
        {
            let store = lock(&p.store)?;
            apply(&store, &hlc)?;
            store.insert_event(&EventRecord {
                id: crate::edits::new_id(),
                device_id: self.inner.config.device_id.clone(),
                hlc,
                kind: kind.to_owned(),
                payload: payload.to_string(),
                created_utc_ms: now,
            })?;
        }
        self.inner.widgets_soon();
        self.send_soon();
        Ok(())
    }

    fn set_choice(&self, p: &Profile, name: &str, value: Value) -> Result<(), EncoreError> {
        let device = self.inner.config.device_id.clone();
        let payload = json!({ "name": name, "value": value.clone() });
        self.choose(p, "profileChoice", payload, |store, hlc| {
            store.apply_choice(name, &value, hlc, &device)
        })
    }
}

#[cfg_attr(feature = "uniffi", uniffi::export)]
impl EncoreCore {
    /// Whether the open profile has a yearly recap (Settings; on unless turned off).
    pub fn recap_enabled(&self) -> Result<bool, EncoreError> {
        let p = self.inner.profile()?;
        Ok(lock(&p.store)?.recap_enabled()?)
    }

    /// Recap on or off, on every device and the companion server. While off, `recap`
    /// and `recap_month` give a document of kind `none` (`noneReason` `off`) without
    /// counting or asking anything, `recap_years` and `recap_kept_years` are empty, the
    /// widget file has no `recap`, and the server builds none. Recaps kept before stay
    /// (see `delete_past_recaps`). `NotAllowed` in Guest.
    pub fn set_recap_enabled(&self, enabled: bool) -> Result<(), EncoreError> {
        let p = self.inner.profile()?;
        self.set_choice(&p, RECAP_CHOICE, json!({ "enabled": enabled }))
    }

    /// Delete past recaps: every year before this one goes, on this device, the
    /// companion server and every device of the profile, and is never built again
    /// (`recap` of it fails with `NotFound`). The "Delete past recaps" tick of Clear
    /// listening history calls this after `clear_listening_history`. `NotAllowed` in
    /// Guest.
    pub fn delete_past_recaps(&self) -> Result<(), EncoreError> {
        let p = self.inner.profile()?;
        let local = now_ms() + i64::from(self.inner.utc_offset(&p)) * 60_000;
        let this_year: i32 = recap_input::day_of(local, 0)[..4]
            .parse()
            .map_err(EncoreError::internal)?;
        let through = this_year - 1;
        self.choose(
            &p,
            "recapDelete",
            json!({ "throughYear": through }),
            |store, _| store.delete_recaps_through(through),
        )
    }

    /// The years there is a recap to open, newest first: the ones locked on this device
    /// (`recap_years`) and, when the companion server answers, the ones it keeps.
    /// Async.
    pub async fn recap_kept_years(&self) -> Result<Vec<i32>, EncoreError> {
        let mut years = self.recap_years()?;
        let inner = self.inner.clone();
        self.spawn(async move {
            let p = inner.profile()?;
            let (enabled, deleted) = {
                let store = lock(&p.store)?;
                (store.recap_enabled()?, store.recaps_deleted_through()?)
            };
            let guest = lock(&p.playback)?.log.mode() == ListeningMode::Guest;
            let session = lock(&p.companion)?.clone();
            if enabled
                && !guest
                && inner.syncs_listening(&p)?
                && let Some(s) = session
                && let Ok(more) = sync_loop::signed(&inner, &s, |a| {
                    let s = &s;
                    async move { s.client.recap_years(&a).await }
                })
                .await
            {
                years.extend(more.into_iter().filter(|y| *y > deleted));
            }
            years.sort_unstable_by(|a, b| b.cmp(a));
            years.dedup();
            Ok(years)
        })
        .await
    }

    /// Made for you for the open profile: on or off, and when it refreshes.
    pub fn mix_settings(&self) -> Result<MixSettings, EncoreError> {
        let p = self.inner.profile()?;
        let (enabled, refresh_hour) = lock(&p.store)?.mix_choice()?;
        Ok(MixSettings {
            enabled,
            refresh_hour,
        })
    }

    /// Set Made for you, on every device and the companion server. While off, `home`'s
    /// shelf holds only the pinned mixes (the app asks `mix_settings` to hide it),
    /// nothing is built, and a TV gets no mixes. `refresh_hour` (0 to 23, local): a new day's set is made at the
    /// first request from that hour; 25 or more new plays and Regenerate still make one.
    /// `NotAllowed` for another hour and in Guest.
    pub fn set_mix_settings(
        &self,
        enabled: bool,
        refresh_hour: u32,
    ) -> Result<MixSettings, EncoreError> {
        if refresh_hour > 23 {
            return Err(EncoreError::NotAllowed {
                reason: "An hour is 0 to 23".into(),
            });
        }
        let p = self.inner.profile()?;
        self.set_choice(
            &p,
            MIXES_CHOICE,
            json!({ "enabled": enabled, "refreshHour": refresh_hour }),
        )?;
        self.mix_settings()
    }
}
