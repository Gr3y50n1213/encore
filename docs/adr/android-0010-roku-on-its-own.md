# android-0010: The Roku channel plays on its own

Status: accepted (mock-up 51 approved 28 November 2026)

## Context

The owner wants the TV app to look like Encore, to play over the home network without a phone, and to still take music from one.

## Decision

- The channel signs in to Jellyfin itself with Quick Connect: it finds the server on the network (UDP 7359, then each address of its /24 if the broadcast isn't passed on), shows a code, and the owner approves it in Jellyfin. No password is typed or kept.
- It keeps the server's address, its own token, a random device id, the last queue's song ids and its settings in the Roku's registry. Only `main.brs` writes it (a Roku forbids the registry on the screen's thread); the screens read a copy in the global node.
- Browsing, covers, lyrics, favourites, streams (`/Audio/{id}/universal`, transcoding to MP3 only where needed) and playback reports go straight to the server.
- A phone can send music (ADR android-0007). Starting music on the TV calls the relay's `release`, which ends the phone's session, paused.
- **A phone's session** (29 November 2026). The phone owns the queue and says what to play. With each song it names the Jellyfin server and item; a TV signed in to that server plays its own copy (falling back to the relay if that fails), keeps the queue's items from the song's details, and takes the queue over when the phone can't be reached: at a song's end, on a press of its remote, or when the phone says it is leaving. Otherwise the music comes through the relay as before.
- **Taking control** of music started on the TV: the phone asks, the TV answers with its queue as server items, the core makes that the phone's queue (`take_over_queue`, undoable) and the session carries on without restarting the song. Play on does this when nothing is playing on the phone; when something is, a tap sends the phone's music, as before.
- **Staying in step** (29 November 2026, from a review). A phone that comes back after the TV went on hears `alone` and takes control again; its late "next" for the song already on doesn't restart it, and "bring it back" pauses the TV. Only the phone that has the TV can command it. A second phone's session replaces the first only once it has really taken over. A tap meant to control the TV never puts the phone's music on it instead.
- **One mode button** (29 November 2026): in order, shuffle, Smart shuffle (added 30 November 2026: the spark symbol; on the TV's own music a server instant-mix suggestion after every four songs), repeat the song, Autoplay. The TV's own Autoplay interleaves picks (instant mix, same artist, liked songs of the same genres first) with the remaining songs; a phone's session uses the phone's own switches, and the mode travels with the queue both ways.
- The TV changes songs by fading (once the new cover and words are ready, or after 1.4 s), keeps the play button on what is wanted while a song loads, and times the bar and lyrics with its own stopwatch, corrected by the player's reports.
- The TV never receives or sends a key: server and item numbers only, between two devices already signed in. A phone's address is accepted only on the home network, and server and item numbers only in their own shape. Roku's control port has no sign-in of its own, so anyone on the home network can drive the channel, as they can the Roku.
- Jellyfin only. Other sources and suggestions stay on the phone. With a companion server, plays made on the TV reach Encore's history and its mixes show on the TV (android-0014).

## Consequences

- On the home network the token travels in plain http, in a header and in song addresses (`ApiKey`; Roku's player sends no headers of ours). It is a separate sign-in that can be revoked on the server's Devices page. An https server address typed by hand is used as given.
- The phone app approves the TV's code (Settings, Servers, Sign in a TV; core `quick_connect_authorize`).
- While the TV plays its own copy, only the phone logs the play; the TV reports to the server once it is on its own.
- After the TV has taken over, plays reach Encore's history only through a companion server (android-0014).
- Tested in CI in the BrightScript simulator (a beta, silent player) with stand-ins for the phone and the server, plus `tools/ci/check_roku.py` for Roku's own rules. A real Roku is still the last check.
