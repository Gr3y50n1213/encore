# ADR windows-0003: Lyrics, playlists and the rest of the Android screens

Date: 30 November 2026
Status: accepted

## Context
Stage D4 of `docs/plan-desktop.md`: synced lyrics, Sleep mode, the sleep timer, likes, playlists, the song menus, drag and drop (board 43) and the four size classes (board 30). Everything is on core calls Android already uses.

## Decision

### The core
- Two calls were missing from the Dart bridge and are added: `delete_playlist` and `refresh_lyrics`. Nothing in the core itself changed.

### One place for what menus and drops do
- `flutter/lib/library/actions.dart` calls the core and shows the toast. A menu line and a drop do the same thing through it, so they can't differ. Ctrl+Z takes back the last drop or edit while the core allows it (10 s).
- Likes and playlists have their own revision counters, so an edit doesn't reload covers and long lists.

### Drag and drop
- Flutter's own `Draggable` and `DragTarget`, with a recogniser of ours so a mouse drag starts after 5 px, and a hold of 300 ms for touch. No drag library.
- Escape cancels the pointer that drags. Shift moves (an add, then a removal), Alt adds to the end of Up Next.
- A press on a wide song table selects and a double click or Enter plays (board 30, item 3). Rows elsewhere still play on a click; Ctrl and Shift select there too.

### The sleep timer
- The core owns the timer. `flutter/lib/player/sleep_fade.dart` is the Android app's fade rule; the player applies it to the engine's volume and stops preparing the next song past the stop point.

### Full screen and keeping the screen on
- A small method channel, `encore/window`, in both runners: full screen (Win32 window styles; `gtk_window_fullscreen`) and keeping the screen on (`SetThreadExecutionState`; a GTK idle inhibitor). No window package.

### New libraries
None.

## Alternatives considered
- `window_manager` and `wakelock_plus` for the two window calls: more than the few lines each runner needs, and `wakelock_plus` pulls in further packages.
- A drag and drop package with drags to other apps: board 43 only asks that other apps get text, and nothing may leave the app by accident.

## Consequences
- Sleep mode can't dim the screen's backlight: Windows and Linux give no such call that fits every screen. It draws near black instead.
- Songs can't be dragged out of the app, so board 43's "Title · Artist" as text in other apps is not done.
- Not drawn from the boards: sortable and resizable table columns, the box drawn by dragging an empty gutter, hover scroll over the volume, the 3 px focus ring, the blur on past lyric lines, sharing lyric lines as a picture, the always-on-top mini player and the custom title bar.
- A new playlist needs at least one song (the core makes playlists from songs).
- Removed songs can only be put back from Settings, which is stage D5.
- How full screen, the screen staying on, and dragging with a real mouse feel needs a real computer.
