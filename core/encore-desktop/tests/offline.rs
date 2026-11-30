//! The offline check in a network of the test's own (core.yml): a namespace with a
//! virtual adapter and no default route, then with one. `ENCORE_EXPECT_ONLINE` says
//! which; without it there is nothing to check.

#[test]
fn a_virtual_adapter_does_not_hide_being_offline() {
    let Ok(expected) = std::env::var("ENCORE_EXPECT_ONLINE") else {
        return;
    };
    let servers = std::env::var("ENCORE_SERVERS").unwrap_or_default();
    let servers: Vec<String> = servers.split_whitespace().map(str::to_owned).collect();
    assert_eq!(
        encore_desktop::network_reachable(&servers),
        expected == "1",
        "with the servers {servers:?}"
    );
}
