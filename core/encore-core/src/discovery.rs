//! Finding the companion server on the home network (plan section 5; ADR core-0032): the
//! method the app already uses to find TVs, an SSDP-shaped search over UDP. The app asks the
//! multicast address, the broadcast address and, when nothing answers (some home routers
//! don't pass either between Wi-Fi and cable), each address of its own network; the server
//! answers the asker. Shared here so the server and every app speak the same words.
//!
//! The answer is only a hint to show the listener. Its address is the one the answer came
//! from (plain http), or an https address the owner set for the server to announce. Nothing
//! is sent to it until the listener chooses it.

use std::net::{IpAddr, Ipv4Addr, SocketAddr, UdpSocket};
use std::time::{Duration, Instant};

/// The server's discovery port (UDP), fixed so that apps know where to ask.
pub const PORT: u16 = 8097;
/// SSDP's multicast group.
pub const GROUP: Ipv4Addr = Ipv4Addr::new(239, 255, 255, 250);
/// What is searched for.
pub const TARGET: &str = "urn:encore-music:service:companion:1";
/// The longest datagram read.
pub const MAX_BYTES: usize = 1024;

/// A server that answered.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct Found {
    /// What to give `connect_companion`.
    pub url: String,
    pub name: String,
    pub version: String,
}

/// The search datagram.
pub fn search_message() -> Vec<u8> {
    format!(
        "M-SEARCH * HTTP/1.1\r\nHOST: {GROUP}:{PORT}\r\nMAN: \"ssdp:discover\"\r\n\
         MX: 1\r\nST: {TARGET}\r\n\r\n"
    )
    .into_bytes()
}

/// A message's header values, names in lower case.
fn header<'a>(text: &'a str, name: &str) -> Option<&'a str> {
    text.lines().skip(1).find_map(|line| {
        let (key, value) = line.split_once(':')?;
        key.trim()
            .eq_ignore_ascii_case(name)
            .then_some(value.trim())
    })
}

/// Whether a datagram is a search for the companion.
pub fn is_search(datagram: &[u8]) -> bool {
    std::str::from_utf8(datagram)
        .is_ok_and(|t| t.starts_with("M-SEARCH ") && header(t, "st") == Some(TARGET))
}

/// A header value on one line.
fn line(value: &str) -> String {
    value
        .chars()
        .filter(|c| !c.is_control())
        .take(200)
        .collect()
}

/// The server's answer: its name, version and HTTP port, and the https address it was
/// told to announce, if any.
pub fn reply(version: &str, name: &str, port: u16, location: Option<&str>) -> Vec<u8> {
    let location = location
        .map(|l| format!("LOCATION: {}\r\n", line(l)))
        .unwrap_or_default();
    format!(
        "HTTP/1.1 200 OK\r\nST: {TARGET}\r\nENCORE-NAME: {}\r\nENCORE-VERSION: {}\r\n\
         ENCORE-PORT: {port}\r\n{location}\r\n",
        line(name),
        line(version),
    )
    .into_bytes()
}

/// Loopback and private IPv4 addresses (and the carrier-grade range Tailscale uses): the
/// only places an answer is taken from, and the only places the server answers.
pub fn is_home(ip: IpAddr) -> bool {
    match ip {
        IpAddr::V4(v4) => {
            let o = v4.octets();
            v4.is_private()
                || v4.is_loopback()
                || v4.is_link_local()
                || (o[0] == 100 && (o[1] & 0xC0) == 64)
        }
        IpAddr::V6(v6) => v6.to_ipv4_mapped().is_some_and(|v4| is_home(v4.into())),
    }
}

/// An answer from `from`, if it is one. An announced address is taken only when it is
/// https; otherwise the address is the sender's own with the port it names.
pub fn parse_reply(datagram: &[u8], from: IpAddr) -> Option<Found> {
    let text = std::str::from_utf8(datagram).ok()?;
    if !is_home(from) || !text.starts_with("HTTP/1.1 200") || header(text, "st") != Some(TARGET) {
        return None;
    }
    let port: u16 = header(text, "encore-port")?
        .parse()
        .ok()
        .filter(|&p| p > 0)?;
    let announced = header(text, "location").filter(|l| {
        l.strip_prefix("https://")
            .is_some_and(|rest| !rest.is_empty() && !rest.contains(['@', ' ']))
    });
    let url = match announced {
        Some(l) => l.to_owned(),
        None => format!("http://{}", SocketAddr::new(from, port)),
    };
    Some(Found {
        url,
        name: line(header(text, "encore-name").unwrap_or("Encore server")),
        version: line(header(text, "encore-version").unwrap_or("")),
    })
}

/// Send the search to `targets` and collect answers for `wait`, adding to `found`.
fn ask(
    socket: &UdpSocket,
    targets: &[SocketAddr],
    wait: Duration,
    found: &mut Vec<Found>,
) -> std::io::Result<()> {
    let message = search_message();
    for t in targets {
        // A network that refuses one of these (no multicast, no broadcast) is passed over.
        let _ = socket.send_to(&message, t);
    }
    let until = Instant::now() + wait;
    let mut buffer = [0u8; MAX_BYTES];
    loop {
        let left = until.saturating_duration_since(Instant::now());
        if left.is_zero() {
            return Ok(());
        }
        socket.set_read_timeout(Some(left))?;
        match socket.recv_from(&mut buffer) {
            Ok((n, from)) => {
                if let Some(f) = parse_reply(&buffer[..n], from.ip())
                    && !found.iter().any(|x| x.url == f.url)
                {
                    found.push(f);
                }
            }
            Err(e)
                if matches!(
                    e.kind(),
                    std::io::ErrorKind::WouldBlock | std::io::ErrorKind::TimedOut
                ) =>
            {
                return Ok(());
            }
            // An address with nothing listening answers "unreachable" on some systems.
            Err(e)
                if matches!(
                    e.kind(),
                    std::io::ErrorKind::ConnectionReset | std::io::ErrorKind::ConnectionRefused
                ) => {}
            Err(e) => return Err(e),
        }
    }
}

/// Ask these addresses only. Blocking, for `wait` at most.
pub fn search_at(targets: &[SocketAddr], wait: Duration) -> std::io::Result<Vec<Found>> {
    let socket = UdpSocket::bind((Ipv4Addr::UNSPECIFIED, 0))?;
    let mut found = Vec::new();
    ask(&socket, targets, wait, &mut found)?;
    Ok(found)
}

/// This machine's address on the network it would reach the group through (no packet is
/// sent).
fn own_address() -> Option<Ipv4Addr> {
    let socket = UdpSocket::bind((Ipv4Addr::UNSPECIFIED, 0)).ok()?;
    socket.connect((GROUP, PORT)).ok()?;
    match socket.local_addr().ok()?.ip() {
        IpAddr::V4(v4) if v4.is_private() => Some(v4),
        _ => None,
    }
}

/// Search the home network. Blocking, for about `wait`: first the multicast and broadcast
/// addresses; when nothing answers, every address of this machine's own /24 network.
pub fn search(wait: Duration) -> std::io::Result<Vec<Found>> {
    let socket = UdpSocket::bind((Ipv4Addr::UNSPECIFIED, 0))?;
    // Refused on some systems: the other ways still run.
    let _ = socket.set_broadcast(true);
    let mut found = Vec::new();
    let all = [
        SocketAddr::from((GROUP, PORT)),
        SocketAddr::from((Ipv4Addr::BROADCAST, PORT)),
    ];
    ask(&socket, &all, wait / 2, &mut found)?;
    if found.is_empty()
        && let Some(own) = own_address()
    {
        let o = own.octets();
        let each: Vec<SocketAddr> = (1..255u8)
            .map(|last| SocketAddr::from(([o[0], o[1], o[2], last], PORT)))
            .collect();
        ask(&socket, &each, wait / 2, &mut found)?;
    }
    Ok(found)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn searches_and_answers_are_read_strictly() {
        assert!(is_search(&search_message()));
        assert!(!is_search(b"M-SEARCH * HTTP/1.1\r\nST: ssdp:all\r\n\r\n"));
        let home: IpAddr = "192.168.1.9".parse().unwrap();
        let plain = reply("1.0.0", "Encore server", 8097, None);
        let f = parse_reply(&plain, home).unwrap();
        assert_eq!(f.url, "http://192.168.1.9:8097");
        assert_eq!(
            (f.name.as_str(), f.version.as_str()),
            ("Encore server", "1.0.0")
        );
        // Not from outside the home network.
        assert_eq!(parse_reply(&plain, "203.0.113.9".parse().unwrap()), None);
        // An announced https address is taken; any other never redirects the app.
        let secure = reply("1", "n", 8097, Some("https://music.example:8443"));
        assert_eq!(
            parse_reply(&secure, home).unwrap().url,
            "https://music.example:8443"
        );
        for bad in [
            "http://203.0.113.9",
            "https://a\u{40}evil.example",
            "ftp://x",
        ] {
            let r = reply("1", "n", 9000, Some(bad));
            assert_eq!(
                parse_reply(&r, home).unwrap().url,
                "http://192.168.1.9:9000",
                "{bad}"
            );
        }
        // A name can't add headers.
        let r = reply("1", "n\r\nLOCATION: https://evil.example", 1, None);
        assert_eq!(parse_reply(&r, home).unwrap().url, "http://192.168.1.9:1");
    }
}
