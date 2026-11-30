# ADR core-0026: Hide explicit songs, per profile

Date: 29 November 2026
Status: accepted

## Context
Plan section 6 and DECISIONS.md ("kid profiles with an explicit-content filter") ask for a per-profile filter, and section 21 lists "hidden explicit songs when set" among the hard filters of every smart surface. The owner (29 November 2026): a filter with holes is worse than none, so every path that lists, chooses or plays music must respect it; turning it off needs the profile's PIN when it has one.

What each source can say, from its own documentation and code (checked 29 November 2026):

| Source | Explicit mark for a song | Used |
| --- | --- | --- |
| OpenSubsonic (Navidrome and others) | `Child.explicitStatus`: "explicit", "clean" or "" (opensubsonic.netlify.app, Child response); servers fill it from the iTunes advisory tag | Yes: "explicit" marks it |
| Music files on the device | iTunes advisory: the M4A `rtng` atom, an `ITUNESADVISORY` Vorbis comment (FLAC, Ogg) or ID3v2 `TXXX` frame (MP3); 1 or 4 explicit, 2 clean, 0 none | Yes |
| Jellyfin | None. Its audio prober (`AudioFileProber.cs`, ATL) reads no advisory tag; `OfficialRating` is a film-style rating set by hand | No |
| Emby | None documented; its staff point to parental ratings set by hand | No |
| Plex Media Server | None in the published PMS API; people use free-text labels | No |

Labels, ratings typed by hand and title suffixes are conventions, not marks, so none of them is read.

## Decision
1. **The mark.** `encore_sources::Track.explicit` (false for unknown and clean); `marks_explicit(kind)` says which kinds can mark. Symphonia maps the M4A atom; the core reads the Vorbis and `TXXX` spellings itself (Symphonia 0.6.1 only maps a misspelt `TXXX` description).
2. **By song, across sources.** The store keeps each source's own marks in `explicit_marks` (source, song key), kept even when the song's row leaves the mirror: a device file listed as its server's copy (ADR core-0024) still marks the server's copy. After every sync `tracks.explicit` is worked out again: a song is explicit when any source marks the same song (the same key, or a `t1` key within the song key's 2 s tolerance). A full sync replaces a source's marks. Migration 10 adds the column and table and syncs Subsonic sources in full once; device files read by an older build are handed over again at their next look.
3. **The setting** lives in the device registry (`hideExplicit/<profile>`), beside the PIN, so restoring an older backup can't turn it off. It is per profile on each device (not synced). Off needs the PIN when one is set; a wrong PIN counts towards the same lock-out as unlocking.
4. **Layers.** The store leaves marked songs out of every list (albums and their counts, an album or artist left with nothing, songs, artist and genre songs, genres' counts, playlists' entries and counts, liked songs, search and its lyrics hits, the smart-picks catalog, most played). The queue holds the marked set: they leave every part of it at once (a current one gives way and its play closes as ended by the system), no call can add them, a handoff or a taken-over TV queue starting on one is refused. `stream_for`, `song`, `lyrics` and `download` refuse them, so a path nobody listed still can't play one. Smart picks, Home's shelves, mix pages (a server's mix may hold them), the widget snapshot, downloads of collections and the recap (a kid's) leave them out. The server leaves them out of the mixes of a profile that says it hides them.

## Consequences
- On a Jellyfin, Emby or Plex library the filter hides nothing unless the same song is on a source that marks it (device files with advisory tags). `explicit_filter()` says so per source, so the app can say it plainly.
- Counting by song key means a clean edit and an explicit edit of the same recording (same artist, title and length) are both hidden. That errs on the side of hiding.

## Unverified
- Real files with each advisory spelling, and a real Navidrome's `explicitStatus`, were not read in CI: the tags are tested with Symphonia's own tag types, the Subsonic mapping by code review.
