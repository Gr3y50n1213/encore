//! The real secret store of the system the test runs on. Windows CI runs it as it is;
//! Linux needs a keyring on a session bus (core.yml starts one and runs `--ignored`).

use encore_desktop::SecretStore;

/// A store of its own per run, with made-up values only.
fn store() -> SecretStore {
    SecretStore::new(format!("encore-test-{}", std::process::id()))
}

#[cfg_attr(
    not(target_os = "windows"),
    ignore = "needs a keyring on a session bus"
)]
#[test]
fn a_secret_is_kept_replaced_and_removed() {
    if !cfg!(any(target_os = "windows", target_os = "linux")) {
        return;
    }
    let store = store();
    let key = "profile-example/1";
    store.delete(key).unwrap();
    assert_eq!(store.read(key).unwrap(), None);
    store.write(key, "made-up-token").unwrap();
    assert_eq!(store.read(key).unwrap().as_deref(), Some("made-up-token"));
    // Longer than one Windows credential holds, with letters beyond ASCII.
    let long = "t\u{e9}".repeat(3000);
    store.write(key, &long).unwrap();
    assert_eq!(store.read(key).unwrap().as_deref(), Some(long.as_str()));
    // A short one after it leaves nothing of the long one.
    store.write(key, "short").unwrap();
    assert_eq!(store.read(key).unwrap().as_deref(), Some("short"));
    // An empty secret deletes, and deleting twice is fine.
    store.write(key, "").unwrap();
    assert_eq!(store.read(key).unwrap(), None);
    store.delete(key).unwrap();
}

#[test]
fn a_key_that_could_name_a_part_is_refused() {
    assert!(store().write("a#1", "x").is_err());
    assert!(store().read("").is_err());
}
