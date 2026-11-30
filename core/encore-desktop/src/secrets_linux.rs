//! The Linux Secret Service (GNOME Keyring, KWallet and others), over D-Bus with an
//! encrypted session. Entries are found by the attributes `service` and `account`.

use std::collections::HashMap;
use std::future::Future;
use std::time::Duration;

use secret_service::{EncryptionType, SecretService};

use crate::DesktopError;

/// Long enough to answer the keyring's unlock dialog.
const PATIENCE: Duration = Duration::from_secs(120);

fn unavailable(_: secret_service::Error) -> DesktopError {
    DesktopError::Unavailable(
        "No keyring answered. Install or unlock GNOME Keyring or KWallet".into(),
    )
}

fn failed(what: &str, error: &secret_service::Error) -> DesktopError {
    // The library's errors name D-Bus causes, never a secret.
    DesktopError::Failed(format!("The keyring couldn't {what} the sign-in ({error})"))
}

fn run<T>(work: impl Future<Output = Result<T, DesktopError>>) -> Result<T, DesktopError> {
    let runtime = tokio::runtime::Builder::new_current_thread()
        .enable_all()
        .build()
        .map_err(|e| DesktopError::Failed(format!("Couldn't reach the keyring ({e})")))?;
    runtime.block_on(async {
        tokio::time::timeout(PATIENCE, work)
            .await
            .unwrap_or_else(|_| {
                Err(DesktopError::Unavailable(
                    "The keyring didn't answer in time".into(),
                ))
            })
    })
}

fn attributes<'a>(service: &'a str, key: &'a str) -> HashMap<&'a str, &'a str> {
    HashMap::from([("service", service), ("account", key)])
}

pub(super) fn write(service: &str, key: &str, secret: &str) -> Result<(), DesktopError> {
    run(async {
        let keyring = SecretService::connect(EncryptionType::Dh)
            .await
            .map_err(unavailable)?;
        let collection = match keyring.get_default_collection().await {
            Ok(c) => c,
            Err(_) => keyring.get_any_collection().await.map_err(unavailable)?,
        };
        if collection
            .is_locked()
            .await
            .map_err(|e| failed("keep", &e))?
        {
            collection.unlock().await.map_err(|e| failed("keep", &e))?;
        }
        collection
            .create_item(
                &format!("Encore sign-in ({service})"),
                attributes(service, key),
                secret.as_bytes(),
                true,
                "text/plain; charset=utf8",
            )
            .await
            .map_err(|e| failed("keep", &e))?;
        Ok(())
    })
}

pub(super) fn read(service: &str, key: &str) -> Result<Option<String>, DesktopError> {
    run(async {
        let keyring = SecretService::connect(EncryptionType::Dh)
            .await
            .map_err(unavailable)?;
        let found = keyring
            .search_items(attributes(service, key))
            .await
            .map_err(|e| failed("read", &e))?;
        let item = match (found.unlocked.first(), found.locked.first()) {
            (Some(item), _) => item,
            (None, Some(item)) => {
                item.unlock().await.map_err(|e| failed("read", &e))?;
                item
            }
            (None, None) => return Ok(None),
        };
        let secret = item.get_secret().await.map_err(|e| failed("read", &e))?;
        String::from_utf8(secret)
            .map(Some)
            .map_err(|_| DesktopError::Failed("The kept sign-in can't be read".into()))
    })
}

pub(super) fn delete(service: &str, key: &str) -> Result<(), DesktopError> {
    run(async {
        let keyring = SecretService::connect(EncryptionType::Dh)
            .await
            .map_err(unavailable)?;
        let found = keyring
            .search_items(attributes(service, key))
            .await
            .map_err(|e| failed("remove", &e))?;
        for item in found.unlocked.iter().chain(found.locked.iter()) {
            if item.is_locked().await.map_err(|e| failed("remove", &e))? {
                item.unlock().await.map_err(|e| failed("remove", &e))?;
            }
            item.delete().await.map_err(|e| failed("remove", &e))?;
        }
        Ok(())
    })
}
