//! Whether this computer has a way out, without sending anything.
//!
//! A list of network adapters can't say: virtual ones (VirtualBox and VMware's
//! host-only adapters, Hyper-V and WSL switches, Docker's bridges) are up with an
//! address when no cable or Wi-Fi is. The system's routing table can: "connecting"
//! a UDP socket only picks the route and the address to send from, and fails when
//! there is none. No packet leaves.

use std::net::{IpAddr, Ipv4Addr, Ipv6Addr, SocketAddr, ToSocketAddrs, UdpSocket};

/// Addresses reserved for documentation (RFC 5737, RFC 3849): nothing is there, and
/// only a default route leads towards them.
const ANYWHERE: [IpAddr; 2] = [
    IpAddr::V4(Ipv4Addr::new(192, 0, 2, 1)),
    IpAddr::V6(Ipv6Addr::new(0x2001, 0xdb8, 0, 0, 0, 0, 0, 1)),
];

/// True when the system has a default route, or a route to one of `servers` (the
/// media servers' addresses, such as `http://music.lan:8096`): a home network with
/// no way to the internet still reaches its own server. A server's name is looked up
/// by the system's resolver, and only when there is no default route.
pub fn network_reachable(servers: &[String]) -> bool {
    ANYWHERE.iter().any(|ip| routed(SocketAddr::new(*ip, 9)))
        || servers.iter().filter_map(|s| host_of(s)).any(|host| {
            (host.as_str(), 9)
                .to_socket_addrs()
                .is_ok_and(|mut found| found.any(routed))
        })
}

fn routed(to: SocketAddr) -> bool {
    let from: IpAddr = if to.is_ipv4() {
        Ipv4Addr::UNSPECIFIED.into()
    } else {
        Ipv6Addr::UNSPECIFIED.into()
    };
    UdpSocket::bind((from, 0)).is_ok_and(|socket| socket.connect(to).is_ok())
}

/// The host of a server's address, without the scheme, user, port or path. `None`
/// for an address that names no host (music on this computer).
fn host_of(address: &str) -> Option<String> {
    let (_, rest) = address.split_once("://")?;
    let authority = rest.split(['/', '?', '#']).next()?;
    let authority = authority.rsplit('@').next()?;
    let host = match authority.strip_prefix('[') {
        Some(v6) => v6.split(']').next()?,
        None => authority.split(':').next()?,
    };
    (!host.is_empty()).then(|| host.to_owned())
}

#[cfg(test)]
mod tests {
    use super::host_of;

    #[test]
    fn reads_the_host_of_an_address() {
        let host = |a| host_of(a);
        assert_eq!(
            host("http://music.lan:8096/jellyfin").as_deref(),
            Some("music.lan")
        );
        assert_eq!(
            host("https://example.test").as_deref(),
            Some("example.test")
        );
        assert_eq!(host("http://[::1]:8096").as_deref(), Some("::1"));
        assert_eq!(
            host("http://someone@127.0.0.1:4533/").as_deref(),
            Some("127.0.0.1")
        );
        assert_eq!(host("local"), None);
        assert_eq!(host("file:///music"), None);
    }

    #[test]
    fn this_computer_is_always_reachable() {
        assert!(super::network_reachable(&[
            "http://127.0.0.1:8096".to_owned()
        ]));
    }
}
