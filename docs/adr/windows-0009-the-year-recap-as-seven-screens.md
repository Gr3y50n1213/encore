# ADR windows-0009: The year recap as the Android app's seven screens

Date: 1 December 2026
Status: accepted (the owner approved the mock-up for every version but Apple's; supersedes the recap parts of ADR windows-0005, windows-0006 and windows-0008)

## Context
The Android app replaced its recap of text-and-chart cards in four design packs with seven screens about music, albums and artists (ADR android-0020). Windows and Linux copy it.

## Decision
The same screens, words, story rules and colour numbers (`RecapPages`, `RecapWords`, `RecapRules`, `RecapTones` in `flutter/lib/recap/`), drawn from the same unchanged document. No new library and no core change. The core's `recap` call still asks which packs an app draws, so the four names are passed and the answer ignored.

What a computer does differently:
- **Story:** a click on the left 35 % goes back and elsewhere forward, Left and Right step, Space pauses, Escape closes, a held mouse pauses and hides the top row. There is no swipe to close. Every timed screen has Next. The story and its sound stop while another window is in front.
- **Layout:** two panes in a window at least 700 wide and wider than tall, else one column; everything up to 1.35 times larger in a window of 600 or more both ways. A screen's main button stays whole at its foot in any window and text size; in a short window the rest (the song card, "Watch again", the way on from Share) scrolls, and large text keeps Play album and Next on one row. A cut edge fades and the scroll bar stays while there is more.
- **Share:** no share sheet and no Copy picture. Save opens the system's Save box (a new `saveFile` call in both runners, beside the file chooser); without one the picture goes to `Pictures/Encore`.
- **Sound:** a snippet runs on an engine of its own. Moving to another screen cuts it (Android lets the old one fade under the new one).
- **Save to library:** songs are found by the core's keys, then by title and artist where the recap names them. Android also rebuilds the keys of the whole library for the rest; the desktop does not.
- **Numbers** are written with commas whatever the computer's region.
- **Home** keeps its row in December and January.

A slow computer: the progress bar, the welcome's shapes and the wave repaint their own areas on the shared 20-a-second clock, nothing runs on the Share and playlist screens, and no shader is animated. Motion off (the app's setting or the computer's) keeps everything still; the story still moves on. With a screen reader nothing moves or plays by itself and two buttons step through.

## Alternatives considered
- Keeping the packs on the desktop: two recaps to keep in step.
- A package for sharing or for the clipboard's pictures: the plan approves no new dependency, and Copy picture would need native code on both systems for little.

## Consequences
The chart cards, the packs and the Save picture of any card are gone. To undo: revert the commits; no stored data changed.

## Not done
- Copy picture to the clipboard; a square share picture.
