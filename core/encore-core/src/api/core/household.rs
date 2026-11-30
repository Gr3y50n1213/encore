//! Household learning (plan sections 7 and 25; ADR core-0030): profiles of the same media
//! server that opt in share anonymous counts through the companion server. It helps a small
//! library's suggestions and gives the year recap its household deep cut. Off until the
//! profile turns it on. The choice lives on the companion, so it is the profile's on every
//! device; this device keeps a copy, and the co-listen counts for its own ranking.

use std::sync::Arc;

use serde::{Deserialize, Serialize};

use super::{EncoreCore, Inner, Profile, lock, now_ms, sync_loop};
use crate::api::types::*;
use crate::playlog::ListeningMode;

const KEY: &str = "household";
/// The counts are asked for again after this long.
const PAIRS_FRESH_MS: i64 = 24 * 3_600_000;

/// What the switch says.
const PRIVACY: &str = "Off unless you turn it on. When it is on, your companion server \
    counts which songs get played together, across everyone on your music server who also \
    turned it on, and how many of them played a song. It never says who. If only one other \
    person turned it on, the counts you receive come from them, and yours go to them. Turn \
    it off at any time.";

#[derive(Debug, Clone, Default, Serialize, Deserialize)]
#[serde(rename_all = "camelCase", default)]
struct Kept {
    enabled: bool,
    others: u32,
    pairs: Vec<(String, String, u32)>,
    pairs_utc_ms: i64,
}

fn kept(p: &Profile) -> Result<Kept, EncoreError> {
    Ok(lock(&p.store)?
        .recs_state(KEY)?
        .and_then(|j| serde_json::from_str(&j).ok())
        .unwrap_or_default())
}

fn keep(p: &Profile, k: &Kept) -> Result<(), EncoreError> {
    let json = serde_json::to_string(k).map_err(EncoreError::internal)?;
    Ok(lock(&p.store)?.set_recs_state(KEY, Some(&json))?)
}

/// The counts smart picks add to this profile's own: none while it is off.
pub(super) fn household_pairs(
    store: &encore_store::Store,
) -> Result<Vec<(String, String, u32)>, EncoreError> {
    Ok(store
        .recs_state(KEY)?
        .and_then(|j| serde_json::from_str::<Kept>(&j).ok())
        .filter(|k| k.enabled)
        .map(|k| k.pairs)
        .unwrap_or_default())
}

impl Inner {
    /// Ask the companion for the choice (and, while on, fresh counts when they are a day
    /// old or `force`), or set it first with `set`. Keeps what it says.
    pub(super) async fn refresh_household(
        &self,
        p: &Profile,
        s: &Arc<sync_loop::Session>,
        set: Option<bool>,
    ) -> Result<(), EncoreError> {
        let reply = sync_loop::signed(self, s, |a| {
            let s = &s;
            async move { s.client.household(&a, set).await }
        })
        .await
        .map_err(|e| EncoreError::Unreachable {
            reason: e.reason().to_owned(),
        })?;
        let before = kept(p)?;
        let mut now_kept = Kept {
            enabled: reply["optedIn"].as_bool().unwrap_or(false),
            others: reply["others"].as_u64().unwrap_or(0) as u32,
            ..Kept::default()
        };
        if now_kept.enabled {
            now_kept.pairs = before.pairs.clone();
            now_kept.pairs_utc_ms = before.pairs_utc_ms;
            if set.is_some() || now_ms() - before.pairs_utc_ms >= PAIRS_FRESH_MS {
                let counts = sync_loop::signed(self, s, |a| {
                    let s = &s;
                    async move { s.client.household_co_listens(&a).await }
                })
                .await;
                if let Ok(counts) = counts {
                    now_kept.pairs =
                        serde_json::from_value(counts["pairs"].clone()).unwrap_or_default();
                    now_kept.pairs_utc_ms = now_ms();
                }
            }
        }
        let changed = before.enabled != now_kept.enabled || before.pairs != now_kept.pairs;
        keep(p, &now_kept)?;
        if changed {
            // Smart picks read the counts on their next build.
            *lock(&p.recs)? = None;
        }
        Ok(())
    }

    fn household_state(&self, p: &Profile) -> Result<HouseholdLearning, EncoreError> {
        let k = kept(p)?;
        Ok(HouseholdLearning {
            available: lock(&p.companion)?.is_some(),
            enabled: k.enabled,
            others: k.others,
            privacy: PRIVACY.to_owned(),
        })
    }
}

#[cfg_attr(feature = "uniffi", uniffi::export)]
impl EncoreCore {
    /// The profile's household learning switch, asked of the companion server when it
    /// answers (else as last known). Async.
    pub async fn household_learning(&self) -> Result<HouseholdLearning, EncoreError> {
        let inner = self.inner.clone();
        self.spawn(async move {
            let p = inner.profile()?;
            let session = lock(&p.companion)?.clone();
            if let Some(s) = session {
                let _ = inner.refresh_household(&p, &s, None).await;
            }
            inner.household_state(&p)
        })
        .await
    }

    /// Turn household learning on or off for the profile, on every device. `NotAllowed`
    /// without a companion server and in Guest; `Unreachable` when it doesn't answer
    /// (nothing changes). Async.
    pub async fn set_household_learning(&self, on: bool) -> Result<HouseholdLearning, EncoreError> {
        let inner = self.inner.clone();
        self.spawn(async move {
            let p = inner.profile()?;
            if lock(&p.playback)?.log.mode() == ListeningMode::Guest {
                return Err(EncoreError::NotAllowed {
                    reason: "Nothing is saved in Guest mode".into(),
                });
            }
            let session = lock(&p.companion)?.clone();
            let Some(s) = session else {
                return Err(EncoreError::NotAllowed {
                    reason: "Household learning needs your companion server".into(),
                });
            };
            inner.refresh_household(&p, &s, Some(on)).await?;
            inner.household_state(&p)
        })
        .await
    }
}
