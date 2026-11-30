# ADR core-0033: What Remove from Library does

Date: 30 November 2026
Status: accepted (the boards ask for the action and its confirm sheet; they don't say what
it removes)

## Context
Boards 06 and 13 put Remove from Library in the album and song menus, behind a confirm
sheet. The library is a mirror of the listener's own media server, which Encore never
rewrites (the owner's rule for albums and tags), and one server may serve several people.

## Decision
It removes the song from the profile's library, never from the server: a mark by song key,
kept in the profile's database (migration 12), synced to the profile's devices as a
`libraryRemove` event (latest decision wins), exported, and reversible with a list of what
was removed. Marked songs leave lists, search, smart picks, Home, widgets, Liked Songs and
downloaded collections. Server playlists still show them, since the playlist belongs to the
server. An album is removed as its songs, so songs added to it later appear.

## Alternatives considered
Deleting the file through the media server: destroys the listener's music for everyone on
the server, needs administrator rights, and can't be undone. Kept on one device only: the
song would come back on the next phone.

## Consequences
The confirm sheet should say the music stays on the server. A removed song with a different
key on another server (another length) still shows. Clearing the table brings everything
back.
