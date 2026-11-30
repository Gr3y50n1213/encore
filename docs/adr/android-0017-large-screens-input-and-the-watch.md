# ADR android-0017: Large screens, input, and more on the watch

- **Status:** accepted
- **Date:** 30 November 2026
- **Boards:** 03, 26, 29, 36, 43; mock-up 50 (watches). Builds on ADR android-0008.

## Context

The boards ask the Android app for drag and drop, foldable postures, keyboard and mouse use, predictive back and a guard against touches as the screen wakes. ADR android-0008 left "Play on" and songs on the watch for later.

## Decision

**Drag and drop** (`ui/drag/`) uses Android's own drag and drop (`View.startDragAndDrop`), so a text field in another app gets "Title · Artist" and nothing else. The app's root is the only Compose drop target; rows, the mini player, the rail, the queue and the playlist page register their bounds with one `DragController`, which picks the topmost, smallest zone. A mouse drags after 5 px at any width. A finger lifts a row with a 300 ms long press only in windows 600 dp and wider; letting go without moving opens the menu, as before. In windows without the 240 dp rail, a drag held 600 ms at the left edge opens a panel of drop targets. A drop is one core call (`add_to`, `move_in_playlist`, `move_in_queue`) with Undo, and Ctrl+Z for 10 s.

**Foldables** (`ui/fold/`): Jetpack WindowManager 1.5.0 (Apache-2.0; already in the APK through Material 3) reports the fold. Tabletop: Now Playing's artwork and lyrics above the hinge, controls below. Book: Now Playing in two sides, and Library's list and detail either side of the hinge.

**Keyboard and mouse:** Space, Ctrl+F, Ctrl+Left and Right, Ctrl+A and Ctrl+Z, listed by the system's shortcut helper. While text is being typed every key is the field's; otherwise the shortcuts come first, so Space plays or pauses even with a button focused (Enter presses it). As everywhere on Android, a first key after touching may only show the focus. Ctrl and Shift click pick rows, right click opens the long-press menu, tiles show hover, and scrolling over a device's or TV's volume changes it. Escape is Android's own Back.

**Predictive back:** pages shrink under the gesture, and Now Playing starts to close.

**Waking:** a touch that lands within 150 ms of the screen coming on (or just before the report of it) is dropped whole (`WakeTouchGuard`, in the activity).

**Play on, from the watch.** The watch sends `outputs`; the phone answers with a DataItem `/encore/outputs` (this phone, the profile's other devices, TVs found on the Wi-Fi) and `on:<id>` moves the music as the phone's sheet does. Nothing opens on the phone. A locked watch shows no device names.

**Songs kept on the watch.** The phone sends audio it already has (downloads and the phone's own music) over Data Layer channels (`/encore/song/<key>`): a small header, then the file. Nothing else goes: no server address, no sign-in. Guest and a profile with a PIN send nothing. "Keep on watch" is in the song, album and playlist menus while a watch is in reach, and "Keep this song" and "Keep this album" are on the watch. The watch keeps a song only when every byte arrived, in private storage, and plays it with Media3 to headphones or a connected speaker, never its own speaker. A locked watch shows no titles. New watch permissions: foreground service (media playback) and wake lock. The watch still uses no network.

## What wasn't done

Most of this list was built later: see ADR android-0018.

- Drag and drop: Alt (add to end), Shift (move instead of copy) and a selection box in the gutter: Android's drag events carry no modifier keys, and rows can already be picked by their marks, Ctrl and Shift. Refusing targets don't dim or explain on hover; a refused drop says why. Album tiles take no drops. The Up Next zone is Now Playing's queue; a drag can't cross from a page into Now Playing, so from pages the queue is reached by the mini player, the rail and the panel.
- Foldables: sheets and dialogs aren't moved off the hinge; pages other than Now Playing and Library ignore the fold; the tabletop mini player stays a mini player.
- Predictive back shows the current page moving, not the page behind it.
- The wake guard covers the activity's window, not sheets or dialogs open as the screen sleeps.
- Watch: plays made on the watch aren't recorded or synced. Songs the phone only streams aren't sent. A transfer runs while the phone app's process lives; a long album needs the app open or music playing. Deleting a profile on the phone doesn't remove its songs from the watch: "Remove all" on the watch does. Seeking, a progress ring and the crown's volume for the watch's own playback are not built (the watch's side buttons set its volume).
