# ADR android-0020: The year recap as seven music-first screens

Date: 30 November 2026
Status: accepted (owner approved the mock-up; supersedes boards 39 and 40 for the app's screens, and decisions 2, 3 and 5 of ADR android-0015 where they speak of cards and packs)

## Context
The recap was a story of up to eleven text-and-chart cards in one of four design packs. The owner asked for a year review that is about music, albums and artists, with fewer words and big art, in the app's Material 3 Expressive look, and approved seven screens. Android is built first; Windows, Linux and the web copy it.

## Decision
The core's recap document is unchanged and still read whole. The app draws these screens, in this order, each only when the document has its data (`RecapPages`):

| Screen | From | Shows | Sound |
|---|---|---|---|
| Welcome | any | four covers in shapes, "’26", "Your year in music", Play my year | none |
| Top artist | `topArtist` | the server's photo (else a cover of theirs) in a 9-sided cookie, name, hours and plays chips, the snippet card | a song of theirs |
| Your songs | `topSong` | number 1 large with a squircle play button, rows 2 to 5; tap to hear | number 1, then the chosen song |
| Top album | `topAlbum` | the cover, a 12-sided cookie badge ("14×", else the play count), Play album and Next | a song from it |
| Time listened | `minutes` (peak hour from `listeningClock`) | one number, one line, covers in shapes | none |
| Share | the four above | a carousel of 9:16 pictures made from them, Share and Save, the playlist button | none |
| Playlist | `closer` | cookie art, Play, Shuffle, Save to library, the songs, Watch again | none |

- **Short and monthly recaps** use the screens their data supports. A month's mark is its short name ("Nov").
- **Dropped screens:** year line, your sound, personality, discovery, comeback, obsession week, streak, seasons, replayed day, mood arc, most-sung line, household deep cut, Show the math, the full top 50, the four design packs, "Hide song and artist names" and the square picture. Their data is still parsed, so old and server-kept documents read safely. The document's `pack` is ignored.
- **Colours** are tonal roles made on the device from each screen's own picture (`RecapSeed`, `RecapTones`): the leading hue, by area and, up to a limit, by colourfulness, set at fixed CIELAB lightness steps (the playlist takes the number one song's), so every pair of text and ground passes 4.5:1 whatever the art (tested). Screens with no picture take the year's palette from the document. Grey art gives grey screens. Always dark, as the mock-up is.
- **Story rules** are board 39's: timed screens move on after the beat's seconds (artist, songs, album, time); tap the left 35 % for back and the rest for forward; hold to pause and hide the top row; swipe down to close; resume within 30 days with Start over; progress syncs as before (the saved number is now the screen's index; finished from Share on). Choosing a song to hear on "Your songs" stops the screen moving on. The welcome, Share and the playlist wait for the listener.
- **Playing real music** (Play album, the playlist) goes through the app's player, and screens stop playing snippets over it for the rest of the visit.
- **Layouts:** one column up to 600 dp; two panes from 700 dp when wider than tall (tablets on their side, TVs). A tablet (600 dp or more both ways) draws everything up to 1.35 times larger. The picture gives way to the words, and content scrolls only when it still does not fit (200 % text). A short name keeps to one line; a long one shrinks and then wraps, and is never cut off. An artist's name keeps its own direction inside the app's English lines. On a TV the remote moves between buttons (the media keys step and pause), every timed screen has Next, and Share offers no sharing.
- **Motion:** the expressive spatial springs bring pieces in, the welcome's shapes turn and bob, and the current progress segment and the playing snippet are Material's wavy indicator. Reduce Motion, TalkBack and TVs keep everything still.
- **Save** uses the system's "save to" screen, so no storage permission.

## Alternatives considered
- Keeping the packs and restyling them: four looks to maintain, and they set type and colour by the pack rather than by the music.
- Material's carousel component for Share: a pager with the hero carousel's mask (the neighbours as plain pills of their own colour) gives the same look with the card's own size, which the saved picture needs.
- A library for tonal palettes: a small CIELAB implementation is enough, is the same code to copy to desktop and web, and adds no dependency.

## Consequences
- Desktop and web copy `RecapPages` (which screens and which words), the story rules and `RecapTones` (the numbers: ground 10/20, containers 18/26 and 25/28, track 30/28, accent 82/44, on accent 15/30, soft 91/18, text 91/14, badge 90/48 of a second hue or the first plus 150°; tone/chroma, chroma scaled by the seed's own chroma over 30; a seed's pixels count by their chroma up to 30, greys under 8 not at all).
- The Recap widget is unchanged: it never drew the packs.
- The snapshot test (`RecapSnapshotTest`) draws every screen as a phone, tablet and TV on the extreme histories with invented art.
- To undo: revert the commits; no stored data changed.

## Not done
- A square (1:1) share picture.
- Artist pictures offline when they were never loaded: a downloaded cover stands in.
