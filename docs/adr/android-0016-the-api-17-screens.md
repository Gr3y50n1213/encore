# ADR android-0016: The leftover screens (CORE-API 17)

Date: 30 November 2026
Status: accepted (finish run; follows boards 10, 17, 18, 38 and 41)

## Decision
1. **Recap off** is now the core's synced switch. The app keeps a copy for the widget, which never opens the core, refreshed whenever the widget file changes and when the recap is read. A switch turned off before this is moved into the core.
2. **Delete past recaps** is a row under Year recap and a tick in the Clear listening history dialog, unticked each time.
3. **Past years** are the core's `recap_kept_years`, so years the companion server keeps are listed. This year is listed in its season only.
4. **Monthly recaps** are listed under Your recap on the Mixes tab: the month running and the one before, when they have enough plays. They use the same story; the synced card position stays the year's.
5. **Household card** (`householdDeepCut`): the number who played the song, the song, and the core's sentence.
6. **Made for you** is a switch with a refresh time (whole hours) on Mixes and suggestions. Off hides the shelf on Home, apart from pinned mixes.
7. **Search again** shows on "No lyrics for this song" only while Find lyrics online is ready (board 10).
8. **Another server's copy:** a song that fails twice on this device moves to each of its other copies (`stream_fallbacks`) once before it is skipped. It stays on that copy until the queue entry changes. Not on a TV.
9. **Swipe left** on a server row asks to remove it (board 18).

## Unverified
- Not tried on a real device, with two real servers, a companion server or a household.
