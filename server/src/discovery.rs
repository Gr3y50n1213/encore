//! Announcing this server on the home network (plan section 5; ADR core-0032): it answers an
//! app's search (`encore_core::discovery`) with its name, version and port. Only a server
//! that listens beyond this machine, or that was told an address to announce, answers, and
//! only to the home network. Nothing about anyone is in the answer.

use std::net::{Ipv4Addr, UdpSocket};
use std::time::Instant;

use encore_core::discovery;

use crate::config::Config;
use crate::limit::RateLimiter;

/// Whether this configuration announces itself.
pub(crate) fn announces(config: &Config) -> bool {
    config.discovery && (!config.bind.ip().is_loopback() || config.announce_url.is_some())
}

/// Answer searches arriving on `socket` until it fails.
pub(crate) fn answer(socket: UdpSocket, name: String, port: u16, announce_url: Option<String>) {
    let reply = discovery::reply(
        env!("CARGO_PKG_VERSION"),
        &name,
        port,
        announce_url.as_deref(),
    );
    // A few answers a second to one address: a search repeated is answered, a flood isn't.
    let limit = RateLimiter::new(20, std::time::Duration::from_secs(10));
    let mut buffer = [0u8; discovery::MAX_BYTES];
    loop {
        let (n, from) = match socket.recv_from(&mut buffer) {
            Ok(x) => x,
            Err(e)
                if matches!(
                    e.kind(),
                    std::io::ErrorKind::ConnectionReset | std::io::ErrorKind::Interrupted
                ) =>
            {
                continue;
            }
            Err(e) => {
                eprintln!("encore-server: discovery stopped: {e}");
                return;
            }
        };
        if discovery::is_home(from.ip())
            && discovery::is_search(&buffer[..n])
            && limit.take(from.ip(), Instant::now()).is_ok()
        {
            let _ = socket.send_to(&reply, from);
        }
    }
}

/// Start announcing, when this configuration does. Says in one line why not, if not.
pub fn start_discovery(config: &Config) {
    if !announces(config) {
        return;
    }
    let socket = match UdpSocket::bind((Ipv4Addr::UNSPECIFIED, discovery::PORT)) {
        Ok(s) => s,
        Err(e) => {
            eprintln!(
                "encore-server: apps can't find this server by themselves (UDP port {}: {e}); \
                 they can still be given its address",
                discovery::PORT
            );
            return;
        }
    };
    // Searches sent to the broadcast address or to this machine still arrive without it.
    if let Err(e) = socket.join_multicast_v4(&discovery::GROUP, &Ipv4Addr::UNSPECIFIED) {
        eprintln!("encore-server: no multicast for discovery: {e}");
    }
    let (name, port, url) = (
        config.server_name.clone(),
        config.bind.port(),
        config.announce_url.clone(),
    );
    std::thread::spawn(move || answer(socket, name, port, url));
    eprintln!(
        "encore-server: answering searches on UDP port {}",
        discovery::PORT
    );
}
