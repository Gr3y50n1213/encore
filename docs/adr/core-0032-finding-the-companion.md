# ADR core-0032: Finding the companion server on the home network

Date: 29 November 2026
Status: accepted

## Context
Plan section 5: "Apps find the server on the home network through mDNS, or by a URL the user
types. Remote access is left to the user's own reverse proxy, Tailscale or WireGuard." The
app already finds TVs with an SSDP search, with a sweep of the network when a router drops
multicast (seen on the owner's, 27 November 2026).

## Decision
The same method, in the shared core (`encore_core::discovery`), on a port of its own: UDP
8097. `discover_companions` sends `M-SEARCH` with `ST: urn:encore-music:service:companion:1`
to 239.255.255.250:8097 and the broadcast address, then, if nothing answered, to each
address of the device's own /24. The server answers the sender with its name, version and
HTTP port. It answers only when it listens beyond its own machine (the default, loopback,
stays silent) or has `ENCORE_ANNOUNCE_URL` set; `ENCORE_DISCOVERY=off` turns it off; only
private addresses are answered, a few times a second at most.

The app builds `http://<the sender>:<port>` from the answer; the only other address it takes
is an https one the server announces. Nothing connects by itself: the listener chooses, and
`connect_companion` keeps its rules (http only on the home network). Away from home nothing
changes.

## Alternatives considered
mDNS (DNS-SD): port 5353 is shared with the system's own responder, which needs socket
options the standard library doesn't set, or a new library, and the app would need a
different search per platform. SSDP's port 1900: also shared (Windows' SSDP service, media
servers' DLNA).

## Consequences
A device on the home network could answer a search pretending to be the companion; choosing
it would send it the media-server sign-in, the same risk as typing a wrong address. The app
must show the address before connecting. In Docker the answer needs the UDP port published
(`8097:8097/udp`); a different published HTTP port needs `ENCORE_ANNOUNCE_URL`. Firewalls
that block incoming UDP 8097 make the server unfindable; the typed address works as before.
