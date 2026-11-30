# ADR core-0028: The year recap on the companion server, the card synced

Date: 29 November 2026
Status: accepted (Phase 11 leftovers after ADR core-0025)

## Context
Plan sections 5 and 25 and board 41: the companion builds the recap on 1 December, on 1 January and whenever late plays arrive until 8 January, then locks it and keeps every year; devices build the same recap when the server is off; the card position syncs so another device resumes; song cards play a snippet; the mood arc reads sound fingerprints. ADR core-0025 built the engine; this wires the rest.

## Decision
- **One input builder.** `encore_core::recap_input` (pure) turns the year's plays, the artists heard before, the library as the smart-picks catalog has it (`encore_recs::Song`), earlier documents and a `RecapContext` (the profile's device ID that seeds the look, packs, hemisphere, the offset that dates a clear, kid, album colours by recap album key) into `RecapInput`. Genre is the song's first genre by name, an album's track count is the catalog's songs with that album and album artist, fingerprints come from the sound analysis (energy and brightness as permille, integers). A device and the server run it on the same data: the plays arrive in both through sync, the catalog is the list the device sends, the context comes with each ask.
- **Server.** `PUT /recap/context`; `GET /recap/{year}` gives the document as its exact bytes (`document`), built at the request unless locked, and keeps it in `recap_archive`. An hourly job builds what is due: December once a day (so far), 1 to 7 January the year before whenever the newest play event is newer than the one the kept build saw, from 8 January one last build that the engine locks, never again.
- **Device.** `recap()` asks its companion first (after sending the context) and keeps a locked document from it; it builds its own when the server doesn't answer, and keeps its own lock only when the profile has no companion (whose final run counts every device's late plays). A locked copy from a device gives way to the server's.
- **The card.** `set_recap_progress(year, card, finished)` and `recap_progress(year)`; synced as the `recapProgress` event; the latest (clock, device) wins for the card and `finished` stays once set.
- **Snippets.** `recap_songs(song_keys)`: the library song for each key in the document (None when gone or hidden), the 30% fallback start, 12 s, the crossfade (tokens `recap.sound`) and whether it can play now; the document's `snippetStartMs` wins when present.
- **Kid.** A profile that hides explicit songs (ADR core-0026) gets the kid's recap.

## Unverified
- Byte identity between a phone and the server is tested on the same machine in CI (log hash, story and look equal); the documents differ in `countedThroughUtcMs` because they are built at different moments. Album colours are those of the device that asked last; two devices with different covers cached can give the server different colours.
- The hourly job's dates are UTC days; the lock follows the engine's 8 January 00:00 UTC.
