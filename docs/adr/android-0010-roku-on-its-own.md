# android-0010: The Roku channel plays on its own

Status: accepted (mock-up 51 approved 28 November 2026)

## Context

The owner wants the TV app to look like Encore, to play over the home network without a phone, and to still take music from one.

## Decision

- The channel signs in to Jellyfin itself with Quick Connect: it finds the server on the network (UDP 7359, then each address of its /24 if the broadcast isn't passed on), shows a code, and the owner approves it in Jellyfin. No password is typed or kept.
- It keeps the server's address, its own token, a random device id, the last queue's song ids and its settings in the Roku's registry. Only `main.brs` writes it (a Roku forbids the registry on the screen's thread); the screens read a copy in the global node.
- Browsing, covers, lyrics, favourites, streams (`/Audio/{id}/universal`, transcoding to MP3 only where needed) and playback reports go straight to the server.
- A phone can still send music through its relay (ADR android-0007). Starting music on the TV calls the relay's `release`, which ends the phone's session, paused.
- Jellyfin only. Other sources, Encore's own mixes and suggestions stay on the phone; plays made on the TV count on the server but don't yet reach Encore's history.

## Consequences

- On the home network the token travels in plain http, in a header and in song addresses (`ApiKey`; Roku's player sends no headers of ours). It is a separate sign-in that can be revoked on the server's Devices page. An https server address typed by hand is used as given.
- The phone app approves the TV's code (Settings, Servers, Sign in a TV; core `quick_connect_authorize`).
- Not built yet: sending a queue from the phone for the TV to play from its own sign-in.
- Tested in CI in the BrightScript simulator (a beta, silent player) with stand-ins for the phone and the server, plus `tools/ci/check_roku.py` for Roku's own rules. A real Roku is still the last check.
