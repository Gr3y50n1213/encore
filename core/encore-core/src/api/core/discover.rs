//! Finding the companion server on the home network (board 18; ADR core-0032). The search
//! itself is `crate::discovery`.

use std::time::Duration;

use super::EncoreCore;
use crate::api::types::*;

#[cfg_attr(feature = "uniffi", uniffi::export)]
impl EncoreCore {
    /// The companion servers that answer on this network, within `timeout_ms` (500 to
    /// 10,000; 3,000 is a good value). Empty when none does: the typed address still works,
    /// and away from home nothing changes. Show each one's name and address and let the
    /// listener choose; then `connect_companion(url)`. On Android hold a Wi-Fi multicast
    /// lock while it runs. Async.
    pub async fn discover_companions(
        &self,
        timeout_ms: u32,
    ) -> Result<Vec<FoundCompanion>, EncoreError> {
        let wait = Duration::from_millis(u64::from(timeout_ms.clamp(500, 10_000)));
        self.spawn(async move {
            let found = tokio::task::spawn_blocking(move || crate::discovery::search(wait))
                .await
                .map_err(EncoreError::internal)?
                .map_err(|e| EncoreError::Unreachable {
                    reason: format!("Couldn't search this network ({e})"),
                })?;
            Ok(found
                .into_iter()
                .map(|f| FoundCompanion {
                    url: f.url,
                    name: f.name,
                    version: f.version,
                })
                .collect())
        })
        .await
    }
}
