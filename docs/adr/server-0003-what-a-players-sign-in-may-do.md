# server-0003: What a player's sign-in may do

Date: 1 December 2026
Status: accepted (the owner agreed to the limit)

## Context

The players that play on their own (the Roku channel, and the web, LG and Samsung player) sign in to the companion server like any device. Until now every device token passed on every device route. A player calls only a few of them, and it is the device most likely to leak its token: a browser keeps it in local storage, often on a shared or borrowed screen, and TVs talk over plain http at home. Such a token could pull the whole listening history, push events, replace the song list, sign out any device or delete the profile.

## Decision

A device whose platform is `roku`, `web`, `webos` or `tizen` (`tv::PLAYER_PLATFORMS`) is a player. Its sign-in opens exactly what the players call:

| Route | Asks for the device's sign-in |
| --- | --- |
| `GET /health` | no |
| `POST /auth/exchange` | no (the media server's sign-in) |
| `POST /auth/refresh` | no (the refresh token) |
| `POST /tv/plays` | yes |
| `GET /tv/mixes` | yes |
| `GET /tv/recap` | yes |
| `GET /tv/recap/{year}` | yes |
| `DELETE /devices/{its own ID}?leave=true` | yes |

Every other request with a player's sign-in is answered `403 forbidden` with a sentence saying so: listing, renaming or signing out devices (itself too, in any other way), `DELETE /profile`, sync, the song list, mixes and training, sound analysis, lyrics lookups, `/recap`, the household routes and the live link (`/ws`, refused before the socket opens).

- **One place.** Every route that takes a device's sign-in takes it through one extractor (`auth::Device`), which asks `tv::player_may` about the method and the matched route. A new route is closed to players until it is added to that list.
- **The platform** is kept in the device's record and read at every request. So it holds for refreshed tokens and for devices signed in before this rule, with no migration. No request made with a device's sign-in changes it: only a new sign-in does, which needs the media server's sign-in.
- **Not covered, because they take no device sign-in:** the status page and `/admin/status` (home network only, the owner's admin key), and the web player's own files at `/web/`.
- **Apps** sign in with other platform names (`android`, `android-tv`, `windows`, `linux`; `ios` in the core's documents) and are unchanged. The watches don't sign in to the companion at all.

## What it does not do

- **The platform is the device's own word.** The server cannot tell a browser from a phone. The limit holds a token to what was declared when it was made; it is not a proof of what holds it.
- **A player also holds the media server's sign-in.** Someone who has the browser, the TV or what it stored can use that sign-in to sign in again and call themselves an app. The limit is for a companion token that leaks on its own, from a log or a copied request, say. Over plain http, anyone reading the network can see the media server's sign-in too (it travels in song addresses). To shut such a person out, sign the device out on the companion **and** on the media server.
- **A leaked player token can still** add plays to the history (as the listening choices allow), read the day's mixes and the cut-down year recap, and sign that player out.

## Alternatives considered

- **A check in each handler:** the next route would be open to players until someone remembered.
- **Two routers, or a second kind of token:** the same rule with more moving parts, and the players already name themselves.
- **Refusing a platform change for a known device ID:** whoever can sign in again can pick a new ID.
- **Proving the platform:** a program on someone's own screen can claim anything.

## Consequences

- A player's token that leaks can no longer read the history, change the profile or touch other devices.
- A player that needs a new route needs it listed in `player_may`; the server's tests walk every route with an app's and each player's sign-in and fail until the two lists agree.
- To undo: remove the check in `auth::Device`. No stored data changed.
