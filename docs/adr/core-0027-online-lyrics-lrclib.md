# ADR core-0027: Online lyrics from LRCLIB, through the companion server

Date: 29 November 2026
Status: accepted (the owner confirmed LRCLIB only, off by default)

## Context
Plan section 4: lyrics come from the media server, embedded tags and sidecars, then online providers only if the user turned them on; online lookups go through the companion server so providers see the server, not each device, and results are cached for every profile. Section 12: no third-party call unless the feature is on.

LRCLIB's documentation (lrclib.net/docs, read 29 November 2026), what this relies on:
- `GET https://lrclib.net/api/get?track_name=&artist_name=&album_name=&duration=`; track and artist required, album recommended, duration 1 to 3600 s and matched within ±2 s; 404 `TrackNotFound` when nothing matches ("missing tracks can be picked up by the background fetching service and may become available later").
- The record's `instrumental`, `plainLyrics` and `syncedLyrics` (LRC with line times); `null` lyrics for instrumental records.
- About 45 requests a minute per IP for a client that doesn't register; 429 with `Retry-After` (seconds) that "must" be honoured, with jitter; send requests one after another with a short delay.
- LRCLIB asks clients to name themselves with an app name, version and a homepage or email in `User-Agent`. The owner's rule is a generic `Encore/<version>` with no address, name or contact, so Encore is treated as a generic client (the lower allowance) and paces itself under it.

## Decision
- **Device.** `online_lyrics()` / `set_online_lyrics(enabled)` per profile (in its database), off by default, with the privacy sentence. `lyrics(song)` asks only when the media server and the file have none (not for unsynced lyrics: the plan's order puts the media server first), only with a companion connected, and never from `fetch_lyrics_ahead` (which would ask for every song). Found lyrics are kept like others with `origin` Provider and `provider` "LRCLIB"; "none found" is kept like a media server's none; "try later" keeps nothing. Turning it on forgets kept "none" answers so songs are asked again.
- **Server.** `POST /lyrics/lookup` (signed-in devices only) with title, artist, album and length. One request to LRCLIB at a time, at least 1.5 s apart (at most 40 a minute); a device may ask 30 times a minute; a 429 or 503 blocks every lookup until its `Retry-After` plus up to 30% jitter and devices hear "later". Answers are cached by a hash of the four values: found for 30 days, none for 7. `ENCORE_ONLINE_LYRICS=off` turns lookups off on the server. Nothing about the device, profile or listening is sent; the request carries no token.

## Unverified
- Not run against the real LRCLIB: CI uses a stand-in. The cache times and pacing are starting values.
