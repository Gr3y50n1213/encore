# ADR windows-0008: The desktop polish: the line, the names, the weak computer and the board's missing pieces

Date: 30 November 2026
Status: accepted

## Context
The owner used the Windows app: "the squiggle bar needs touched up ... especially at the beginning", and asked that the player bar stay still whatever a song is called, that the app run well on a slow computer, and that what the plan and the boards describe be there (boards 10, 30 and 43, section 20).

## Decision

### The progress line
One widget (`wavy_progress.dart`) everywhere. The handle is a 4 px pill with 4 px of clear space each side; the played line and the rest have round ends that stop at that space, and nothing is drawn until a whole round end fits. The wave's height grows from flat over the first 56 px and falls back over the last 56 px, leaves the start from the middle of the line, and eases to flat in 300 ms when paused, loading or dragged. A drag shows the time. Arrow keys move 5 s.

### Names
The title has a space of its own and, when too long, holds 2 s, glides at 30 px a second, holds, glides back and repeats, while the song plays or the pointer is on it; Hebrew and Arabic names start from the right. The artist line is cut off with "…" and a tooltip, so only one thing moves. With animations off, both are cut off with a tooltip. The player bar's parts take their widths from the window alone.

### A slow computer
- Pages build again for the song, play and pause, and the like, never for a position report. The line and the times listen for themselves.
- What animates runs on a 30-a-second clock of its own that stops when paused, when its page is covered and when the window is minimized (`seen.dart`), and repaints only its own area. A ticker was dropped because it draws a frame at every screen refresh.
- Song lists and Up next build rows as they come into view; covers are decoded no larger than asked.
- `test/perf_test.dart` prints and limits the widgets built and frames drawn; `tool/window_check_windows.ps1` prints the release app's start time and processor use.

### The table, selection and lyrics
Columns sort (up, down, own order) and the borders between title, artist and album drag; widths are kept on the computer. The Songs shelf sorts by the core's orders (title, album, recently added). There is no Plays column: the core gives no play count per song. A drag from the gutter selects with a box. Rows a drop made flash for 300 ms. The keyboard's place has a 3 px ring. The five past lines nearest the sung one are blurred. Holding a line picks up to five for a picture, saved in `Pictures/Encore`.

### The window (Windows)
- The app draws the 48 px title bar. The system keeps the side and bottom frame, shadow and corners; the maximise button reports itself to Windows for Snap Layouts, which CI checks by hit test. The search field in the bar opens Search with its field ready.
- One copy runs at a time; a second start brings it forward, or hands it a Jump List command.
- Taskbar: Previous, Play or Pause and Next under the picture; progress for the library sync, downloads and the sleep timer; a Jump List of pinned mixes, Play or pause, Next and Start a mix. The system's Recent list is never asked for.
- An icon in the notification area, off unless switched on under Appearance.
- "Animation effects" off in Windows keeps the app still (the line flat, names cut off); Appearance, Motion, can turn the app's motion on or off whatever Windows says. Many slow computers have the Windows setting off, so the note under the choice says what it does.
- Windows Hello can stand in for a profile's PIN, only after the person turns it on for that profile and passes Hello then. It says that anyone who passes Hello on that Windows account (the Windows PIN included) can open the profile, which on a shared account is weaker than the profile's own PIN. Windows tells apps nothing about new enrolments, so `biometrics_changed` is never called.

### Both systems
The mini player is the same window made small (360 by 136) and kept on top: Flutter has no supported second window here. It keeps its place. The file chooser is the system's own. The smallest window is 360 by 480.

### The recap
Superseded by ADR windows-0009.

The four packs draw their grounds, colour rules, type, covers as shapes and chart forms as the Android app does. All cards share one arrangement; Android's per-card compositions are not copied. Editorial's serif is the computer's own (Georgia, DejaVu Serif).

### New libraries
None. The runner uses parts of the Windows SDK it did not use before (the Windows Runtime's C++ headers and `windowsapp.lib` for Hello, `shlwapi.lib`), and GTK's own dialogs on Linux.

## Not built
- The Windows Widgets board: it takes widgets from a packaged (MSIX, Store) app only, and there is none yet.
- A progress notification (the taskbar's progress is there).
- Mica: the Flutter view draws an opaque surface.
- Linux's header bar with the search and sidebar buttons, and its tray icon: the system's title bar stays. Both need native parts that can't be tried without a Linux desktop, and the tray needs a library that is not approved.
- A Plays column; the lyrics' line-by-line spring; the drag picture sliding back after a refused drop; the monthly recap's own look; cropping a picture by hand.
- A volume normalization change still applies from the next song.
