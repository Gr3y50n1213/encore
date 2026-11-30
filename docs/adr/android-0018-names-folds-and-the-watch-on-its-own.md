# ADR android-0018: Names that scroll, folds finished, and the watch on its own

- **Status:** accepted
- **Date:** 30 November 2026
- **Boards:** 18, 29, 36, 43; mock-up 50 (watches). Finishes what ADR android-0017 left open.

## Decisions

**Names in the players** (`ui/components/SongName.kt`, `wear/SongName.kt`). In the mini player, Now Playing, the fold player, Sleep mode and both watch players a song's or artist's name is one line of a fixed height. Only a name too wide for its place moves: it holds 2 s, glides round at 30 dp a second (24 on the watch), holds again, and repeats. With animations off (always on Encore TV) and out of sight it ends in "..." instead. The desktop app follows the same rule.

**A server that is away** (board 18, item 3). The new core call `songs_out_of_reach` lists the songs whose every server failed to answer or is signed out. Lists dim them unless they are downloaded; a tap says why and asks the server again. In Settings, Servers, a tap on an unreachable server retries it with a spinner on its row; its page is under a long press, and an ended sign-in still opens the page.

**Drag and drop** (board 43). A target that refuses dims and, after 600 ms, says why: album tiles and rows, and for Guest every playlist and Liked Songs. From 1200 dp the supporting pane (board 29, item 4: Up next, Lyrics, Info) is docked beside the pages, so a drag goes straight from a page into the queue.

**Folds** (boards 29 and 36). Half open on a horizontal hinge, the full transport and the navigation bar sit below the hinge in the mini player's place, and the rail stays above it. On a vertical hinge every main page keeps to the left side, with the detail or the player on the right and the mini player at the foot of the left side. Sheets and dialogs go through `EncoreSheet` and `EncoreDialog`, which keep them to one side of the hinge.

**The wake guard** now covers the sheets' and dialogs' own windows too (`GuardWindow`), sharing the moment the screen came on with the activity's guard.

**The watch's own plays.** Each play of a kept song (a second or more heard) becomes a Data Layer item of its own: the song's file name (a hash of the profile and the song's number), when, for how long and how it ended. No titles. Play services delivers it when the phone is in reach, with either app closed. The phone keeps it on disk and writes it with the new core call `record_offline_play` the next time that profile is open and recording; it then syncs as any play. The phone remembers when each profile recorded nothing (Private listening, Guest, learning off) and drops plays that overlap those times. The watch cannot know them, so it sends every play and the phone decides.

**Removed profiles.** The phone keeps one Data Layer item listing the hashes of the profiles removed from it; the watch deletes their songs when it arrives.

**Sending songs** is a queue on the phone's disk, worked through by a job (`WatchSendJobService`), so it carries on with the app closed. A song that fails is tried five times, and one nobody could take for a week is forgotten.

**The watch's player** for kept songs has the progress ring, ten seconds back and on, and the crown or bezel for the watch's volume.

## What isn't done, and why

- Drag and drop's Alt and Shift: Android's drag events carry no modifier keys. No not-allowed pointer: an app can't change the pointer during a system drag.
- Below 1200 dp there is no side sheet for the supporting pane; Now Playing has the queue and lyrics.
- The recap's share sheet, Sleep mode and the onboarding screens don't move off a hinge; menus open where Android puts them.
- Android decides when jobs run: under battery saving a long transfer can pause until the system allows it. It doesn't survive a restart of the phone until Encore is opened.
- Predictive back still shows the current page moving, not the one behind.
