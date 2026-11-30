# web-0001: One web player for browsers, LG webOS and Samsung Tizen

Date: 30 November 2026
Status: accepted

## Context

Encore had no player for a browser or for LG and Samsung TVs. The Rust core runs the apps, but old TV browser engines can't run a modern WebAssembly build of it, and the Roku channel (android-0010) already shows what a player without the core can do.

## Decision

- One TypeScript code base in `web/`, with no framework and no runtime dependency, lowered to ES5 for webOS 3 (Chromium 38) and Tizen 3 (Chromium 47). `docs/plan-web.md` has the engines, features and limits.
- It plays on its own: it signs in to Jellyfin (Quick Connect, or the password once) or Emby (the password once). It keeps the server's address, its own token, a random device ID, the last queue's song IDs and its settings in the app's local storage, never a password.
- No Navidrome or Subsonic (the stored token would stand for the password) and no Plex (its sign-in needs plex.tv).
- History and mixes go through the companion server as the Roku's do (android-0014), with the platforms `web`, `webos` and `tizen`. Like the Roku they make no privacy choices, count for none, and are not handed music.
- The companion can serve the player (`ENCORE_WEB_DIR`) and open the player's own routes to other web origins (`ENCORE_PLAYER_ORIGINS`). Both are off unless set.
- Now Playing's colours come from drawing the cover a few pixels wide on a canvas; it is never read back, so covers need no cross-origin permission. Playlists can be renamed on both servers and reordered on Jellyfin only. Gapless play is left out (`docs/plan-web.md`).
- The Content-Security-Policy allows the player's own scripts, styles and fonts only. Requests, covers and sound may go to any `http` or `https` address, since the servers are the user's; the code calls only the media server and the companion.

## Alternatives considered

- **The core as WebAssembly** (the roadmap's idea for webOS): one more build with its own storage and network layer, and nothing for the 2016 to 2019 TVs.
- **Jellyfin's own web app in a frame:** not Encore, and no history or mixes of Encore's.
- **A UI framework:** larger, newer than the oldest engines, and a dependency to keep up.

## Consequences

- The player is a second implementation of the queue, Autoplay, play records and lyrics beside the core and the Roku channel; a change to those rules has to reach all three.
- On a home network over plain http the sign-in travels unencrypted, in a header and in song addresses, as with Jellyfin's own apps. A browser page on https can reach only https servers.
- The token in a browser's local storage is readable by anything that can run script on the player's origin. The strict policy and text-only rendering guard that. A player served by the companion shares its origin with the companion's status page, which keeps its key in that tab's session storage: script running in the player, in the same tab afterwards, could read it. Serve the player from elsewhere if that matters.
- Phones with an older app list these players as handoff devices, which never answer. An older companion treats them as it would any app that says no choices.
- Tested in CI: unit tests, browser tests against stand-in servers, a real Jellyfin, Emby and companion server, and the TV build in Chromium 38, 47 and 53. Real LG and Samsung TVs are the last check.
