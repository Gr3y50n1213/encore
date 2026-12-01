# ADR android-0019: Desktop windows, keyboard and mouse

- **Status:** accepted
- **Date:** 30 November 2026
- **Boards:** 26, 29, 43. Builds on ADR android-0017 and android-0018.

## Context

The app also runs in resizable windows: Samsung DeX, Android's desktop mode on Pixel phones and tablets, connected displays, and Google's Googlebook laptops. Google's guidance for these is on developer.android.com: the adaptive app quality guidelines (Tier 3, Tier 2 and Tier 1's desktop experience), "Support desktop windowing", "Support connected displays", "Input compatibility on large screens", the desktop design guide's keyboard page and the Googlebook page. ADR android-0017 had shortcuts, right click, hover, drag and drop, a docked pane and the fold; an audit found what is below.

## Decision

**Windows.** The activity is resizable, handles every configuration change a window or another display brings (adding touchscreen, colour mode, font weight, grammatical gender and mobile network codes to the list), so nothing restarts, and asks for a window of at least 340 by 380 dp, opening at 1100 by 760 dp. Library's list and pages are movable content: crossing the two-pane width keeps each one's scroll and state. Now Playing has two columns from 600 dp wide; a short narrow window shows one scrolling column; controls stop at 640 dp and the queue and lyrics at 760 dp. The search field, a page's Play buttons and the rows of Settings have widest sizes too (Settings: 720 dp, 1 December 2026).

**Title bar.** Pages are padded by the caption bar as well as the status bar (`windowTopPadding`), and the system draws the bar. On the Android 16 tablet emulator its window buttons can't be seen on a light page (white on white), and can on a dark one. That was the same with Google's clear caption bar and `APPEARANCE_LIGHT_CAPTION_BARS` set (the system reported the flag) as with no styling of ours, so the app styles nothing. A real device has to show whether Googlebook, DeX and Pixel do better.

**Keyboard.** A two-stroke focus ring on every control, not only on TV. A tap leaves none (`android/ci/touch_check.py` opens sheets with real input and checks; a sheet opened by keys rings its drag handle, which Enter presses). The tests' pictures are taken in touch mode for that reason. Tab reaches the scrub bar, whose arrows move 5 s. While Now Playing covers the pages the focus starts in it and stays in it. Menu or Shift+F10 opens the focused item's menu. Escape goes back a step in the app's window (and never closes the app), closes sheets and dialogs, and clears Search before leaving its field. New shortcuts, all in the system's shortcut helper: Shift+Left and Right (10 s), Ctrl+1 to 4 (the four pages), Ctrl+comma (Settings), Alt+Left (Back), Ctrl+R or F5 (refresh, which a mouse can't pull for), Ctrl+C (copy the picked songs as words).

**Mouse and trackpad.** Right click wherever a long press opens a menu, and on the mini player. Tooltips on the player's icon buttons, Back and the profile picture, shown to a pointer only. A hand over words that act as links. Shift and the wheel move sideways rows. Ctrl and the wheel size the lyrics. A moving mouse brings up Sleep mode's controls. A mouse's Back button is Android's Back.

**Second window.** The app doesn't offer one ("New window"): it has one queue and one player, and a request to open it again goes to the window already in front. Should the system make a second one anyway, each window has its own shortcuts, and the player stays connected while any is showing (no emulator test makes such a window).

## What isn't done, and why

- Menus stay the app's sheets (the owner chose them over popups), not desktop drop-down menus.
- No always-visible or fading scrollbar while scrolling with a mouse (Tier 1, `Scrollbar_Display`): Compose lists draw none, and drawing our own belongs with the look.
- Panes can't be resized or hidden by dragging (Tier 1, `UI_Config`).
- No picture-in-picture, full-screen button, printing or file handlers: none fits a music player, or it is separate work.
- Nothing can be dropped into the app from another app. Dragging out gives the song's words (android-0017). The pointer can't change during a system drag.
- Ctrl and the wheel zoom only the lyrics; there is no pinch zoom.
- Emulators prove window sizes by resizing the display. Googlebook, DeX and a Pixel's desktop mode need the devices.
