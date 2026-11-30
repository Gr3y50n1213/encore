# ADR core-0031: Several media servers in one profile

Date: 29 November 2026
Status: accepted

## Context
Plan section 4 and board 18 say a profile can hold several servers at once and the library
merges them: "Duplicates across servers. Matched by tags and duration; the best source is
used and the others become fallbacks." The store keys every row by source, the core keeps
one signed-in client per source and syncs each, and a profile can already hold a server and
the device's own files (ADR core-0024). What was missing: a way to add a second server to
the open profile, and a rule for everything that assumed one server.

## Decision
1. **Identity.** A profile stays (first server, user ID). `sign_in` and its kin still make or
   open a profile of their own, so a second person's account can never slip into someone's
   profile by a forgotten mode. Joining is always asked for by name: `add_server`,
   `add_server_quick_connect_wait` and `add_server_plex` sign in into the open profile
   (`NotAllowed` in Guest). Adding a server the profile already holds renews its sign-in.
2. **Duplicates are hidden, never deleted.** After every sync and removal, a later server's
   song that an earlier one lists (the same song key, or the same artist and title within the
   key's duration tolerance) is marked as standing behind it (`tracks.twin_of`, migration
   11). Its albums merge into an earlier album of the same title and album artist, and its
   artists into an earlier artist of the same name. Lists, search, smart picks, Home,
   downloads and the car show the listed copy and each merged album or artist once, with the
   songs only the later server has. "Earlier" is the order the servers were added: stable,
   and chosen by the listener. Rows stay, so playlists keep their own server's entries, and
   removing a server brings the next copy forward at once. The device's own files keep
   their rule (ADR core-0024).
3. **Which copy plays.** The device's copy first, as before. Else the best signed-in copy:
   lossless over lossy, then the higher bitrate, then the listed one; a server whose last
   sync could not reach it comes last. `stream_for` therefore keeps working when the listed
   copy's server is signed out. `stream_fallbacks` gives the other copies for a player whose
   stream fails. The queue and the play log keep the song that was asked for.
4. **Writes.** A like is written to the song's server and to one copy on each other server;
   an unlike to every copy. For a song on two or more servers, a favourite likes or unlikes
   only when it *changes* on a server between two syncs: a server that simply doesn't have
   the favourite can't take the like away. With one copy the old rule stands. Songs added to
   a playlist are taken from the playlist's own server (the copy of each); a song that server
   doesn't have is left out and counted as before. A new playlist is made on the first
   song's server.
5. **Sync.** One server that fails no longer stops the others. The call fails only when none
   succeeded; otherwise `server_problems()` says which failed and why. An ended sign-in drops
   that server's client (its row reads "Sign in again"); the profile asks to sign in again
   only when no server is left signed in.
6. **Sign out and remove** are per server, as before. Downloads belong to the listed song;
   when it goes (its server removed), its download goes with it and Smart downloads or the
   collection fetch the next copy.
7. **Companion.** Connecting tries each server's sign-in until the companion accepts one
   (it trusts the media server it was set up with). The song list it gets is the merged one.

## Alternatives considered
- Deleting the later server's duplicates, as for the device's files: playlists on that server
  would show songs as gone, and signing out of the first server would leave nothing to play.
- A merged table of "songs" above the per-source rows: every query, the queue, downloads and
  the play log would move to new IDs; much risk for the same screen.
- Choosing the listed copy by quality: an album's songs would come from alternating servers
  and likes would move when a better file appeared.

## Consequences
Listing order depends on the order of adding; removing and adding the first server again
moves it last. A later copy whose length differs by more than the tolerance shows twice.
History recorded under a hidden copy's key (a different length) doesn't count toward the
listed song. Marking costs one pass over the later servers' songs per sync; with one server
nothing is marked and every query reads as before. To undo: clear the `twin_of` columns.
