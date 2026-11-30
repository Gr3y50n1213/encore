# ADR android-0014: Recap leftovers, the Recap widget and the demo library

Date: 30 November 2026
Status: accepted (finish run; follows boards 21, 34, 39 and 41)

## Context
The Android recap still kept the card position on the device, played no song snippets, exported only the 9:16 picture, had no Recap off switch and no widget. Board 21's demo library had no button.

## Decision
1. **Card position** is the core's (`recap_progress`, `set_recap_progress`), so it syncs. Writes go through one ordered queue outside the story, so closing never loses the last card. Only the "plays seen last time" line stays in the app's preferences.
2. **Snippets** play on a small player of their own, apart from the app's player, so they are never counted as plays. It asks for transient audio focus: music that was playing pauses and comes back. The Sound button is remembered per device. A screen reader turns the sound off.
3. **Square picture:** the whole 9:16 card, as tall as the square, on the card's own background. A layout drawn for the square would be nicer and can come with the visual polish.
4. **Recap off** is a per-profile switch kept on this device: nothing on Home, in Mixes or on the widget, and no `recap` call. The core has no setting for it and no call that deletes recaps, so a companion server still builds and keeps its copies, and "delete past recaps" is not offered yet.
5. **The Recap widget** reads `recap` from the core's widget file (API 16), with the same PIN, Guest and removed-profile cards as the other history widgets, and is `not_keyguard`. It does not draw the year's design pack, only its lead color, once the app has opened the recap.
6. **The demo library** is made on the phone: twelve synthesized tracks with invented names, words and covers, added to a profile of their own through the device-music calls. Nothing is bundled, so the app does not grow, and there is nothing to license. A banner offers "Connect a server", which adds another profile; so does Add server while the demo is open.
7. **Choose what to include** (board 21) follows a sign-in when the server has more than one music library, before the first sync. Later changes are made under Library folders on the server's page (ADR android-0013).

## Not done
- Monthly recaps in the app (the core's `recap_month` arrived while this was built), and listing the years a server keeps.
- Turning Recap off on the server and deleting past recaps: no core calls.
