# web-0002: The year recap in the web, LG and Samsung players

Date: 1 December 2026
Status: accepted

## Context

The year recap's seven screens were approved and built for Android (ADR android-0020) and asked for on the web and the TVs too. The players on their own have no listening history and no recap engine (web-0001). The companion server keeps each profile's recaps (core-0028) and already gives these players a cut-down view of the profile's mixes (android-0014).

## Decision

**Server** (`server/src/tv_recap.rs`):

- `GET /tv/recap` gives the years kept, `GET /tv/recap/{year}` one of them. Any signed-in device may ask, as for `/tv/mixes`, and only about its own profile. The two routes are added to the ones `ENCORE_PLAYER_ORIGINS` opens; `/recap`, `/recap/{year}` and `/recap/context` stay closed to other web origins.
- Read only. A player never causes a recap to be built: it gets what the server's hourly job (or a phone's own ask) has kept. With no recap context from any app there is nothing kept, so the player gets no years and shows nothing.
- The answer holds only what the screens draw: the top artist, up to five top songs, the top album, the minutes with the peak hour, the playlist, the year's colours, "so far" and "since". Songs are the media server's item numbers, matched through the song list a device sends, as the mixes are. A song with no item on that server is left out, and so is an artist or album with no such song. The song an artist's or album's screen plays is one of the year's ranked songs, as in the apps; with none, that screen is quiet. The household card, the full top lists, the song keys and every other beat are not sent.
- The mixes' choices come first: nothing while no device has told the listening choices (`waiting`), or with sync off, Learn from my listening off or Private listening on; explicit songs are left out when hidden. Then the recap's own, as for `/recap/{year}`: nothing while Recap is off, and a deleted year is gone. A kept copy that isn't locked and was built before listening history was cleared is held back until the next build.

**Player** (`web/src/recap/`, `web/src/ui/recap/`):

- The same screens, words, order, story rules and `RecapTones` numbers as Android, in one column or two panes.
- Entry is a card on Home for the newest year kept, only while the companion is connected and the recap has a screen to show.
- Snippets are the real song on a sound of their own, so they are never a play. The app's music waits meanwhile and comes back; on a TV, which may play one thing at a time, the app lets go of its song and loads it again at the same place.
- Pictures are clipped to their shapes with SVG, and the share pictures are drawn on a canvas, which old TV engines have. Colours are read from covers where the media server allows it (CORS); otherwise the screens take the year's colours and the share pictures use drawn stand-in art. This is the one place the player reads a picture's pixels (web-0001 only draws them).
- A browser saves a picture as a PNG download, and shares it where it can share files. A TV does neither. TVs and reduced motion keep everything still.
- Where the story stopped is kept on the device.

## Alternatives considered

- **Letting players read `/recap/{year}`:** it builds on request, carries the household card and every beat, and names songs by keys a player can't resolve.
- **Building a missing year for a player:** a player doesn't send the recap context, and a build with a made-up one could be locked wrong for good.
- **The recap under Recap off and deletion only:** a TV is a shared screen and its owner's phone decides what it may show; the mixes' rule is the one people already have.
- **CSS shapes for the pictures:** the oldest engines can't clip a picture to a scalloped shape.

## Consequences

- Different from Android: no recap without a companion server; no monthly recaps; only the newest year; the place in the story isn't synced; no "more plays since you last looked"; Save to library is left out because the player can't make playlists; songs the media server no longer has are left out and the rest move up; one snippet fades in as the last stops (no overlap); no TalkBack-like screen reader mode.
- A server older than this answers 404 and the player shows no card; nothing else changes.
- To undo: remove the two routes and the player's recap folders; no stored data changed.
- Tested in CI: server tests, unit tests (colours' contrast among them), browser tests with pictures of every screen, Chromium 38, 47 and 53, and a real companion server with a real Jellyfin. Not tried on a real TV.
