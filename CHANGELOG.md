# Changelog

## Unreleased

Nothing changes in the released apps.

- **F-Droid preparation:** a `foss` build of the Android phone app without Google's libraries (so without Chromecast and the Wear OS link), store text, and a workflow for the project's own F-Droid source (`docs/publishing/fdroid.md`, ADR android-0021).

## 1.2.0 (2026)

The release notes are `docs/releases/v1.2.0.md`. Update over 1.1.3; nothing is converted.

- **Android, sleep timer:** swiping to another song just as the timer runs out no longer leaves the new song playing with no timer.
- **Android, status bar:** the clock and battery icons turn light or dark at the point where each reads better, so they no longer look faint partway through a fade from dark to light.
- **Android tablet, drag and drop:** a song that is already in the playlist can be added again with "Add anyway".
- **Android, sleep timer:** swiping to another song while it fades no longer brings the volume back up.
- **Android, Sleep mode:** the play button is round while paused, as elsewhere.
- **Web player on a phone with a notch or gesture bar:** the page stays clear of them.
- **Controlling another device:** swiping back goes to the previous song every time, as on the device itself; before, it restarted a song more than a few seconds in.
- **Windows and Linux, equalizer and crossfade:** the Android app's 10-band equalizer (presets, Custom, a preamp, -12 to +12 dB, never clipping, heard at once) and crossfade (1 to 12 s, never between songs that follow each other on the same album, off with Repeat One and before the sleep timer stops) are now in the desktop app, under Settings > Playback and lyrics. Both are off until turned on and are kept on the computer. With them off the sound and gapless play are exactly as before. A faded song counts as played to its end, once (ADR windows-0010).

## 1.1.3 (2026)

The release notes are `docs/releases/v1.1.3.md`. Update over 1.1.2; nothing is converted.

- **Private listening goes with the music:** moving playback from a device that is listening privately turns Private listening on where it arrives, so nothing is stored there either (undone if the move fails).
- **Playlists and Private listening:** songs added while listening privately, or with Learn from my listening off, no longer shape suggestions on any device. The songs are still added.
- **Clear listening history:** a play made on a watch before the Clear, and delivered after it, stays cleared.
- **Windows and Linux, year recap:** a song cut off by quitting or switching profile now counts, as on Android; before, it was left out as an interruption.
- **Sleep timer, web, LG and Samsung:** it now fades out over its last ten seconds, and what it stopped is no longer counted as a skipped song; on Roku too it is no longer counted as a skip.
- **Web, LG and Samsung:** if a paused song's connection fails, nothing starts by itself any more (it used to skip and play the next song aloud). Play tries the same song again.
- **Android, skip buttons:** after holding Previous or Next to scan and sliding the finger off, the next tap works again.
- **Android, swipes:** pausing right after swiping to another song now stays paused; before, the old song could restart and the new one then play.
- **Android, About:** the list of open-source libraries now shows the sound-analysis libraries and model, and 13 more that were missing.

## 1.1.2 (2026)

The release notes are `docs/releases/v1.1.2.md`. Update over 1.1.1; nothing is converted.

- **Windows and Linux, year recap:** while the pictures on the Share screen move, or are held between two, the narrow bars at the sides stay beside them instead of standing far out with wide gaps (reported 1 December 2026).
- **Sound analysis:** after each song it rests at least as long as the song took, so it works no more than about half the time, which leaves a slow computer room for everything else.
- **Android, scrolling pages:** on Home, Mixes, Settings and the artist, album, playlist, mix and genre pages, text no longer runs under the clock and battery icons: as a page moves, its own colour comes in behind the status bar.
- **Android, crossfade:** Settings > Playback and quality now says what happened to the last song's crossfade ("Faded over 6 s into the next song", or why not: the same album in order, the song not whole on the phone, a pause or jump near the end, and so on), because a crossfade can't be heard from a settings page. It shows from the first song played after the app starts.

## 1.1.1 (2026)

The release notes are `docs/releases/v1.1.1.md`. Update over 1.1.0; nothing is converted.

- **Companion server:** the sign-in of a browser, LG, Samsung or Roku player now opens only what a player does: sending what it played, reading the day's mixes and the year recap, and signing itself out. Everything else, the listening history, other devices and deleting the profile among it, is refused. Apps are unchanged, and players already signed in are covered. The player itself says what it is when it signs in, so a lost one should still be signed out on the media server too (ADR server-0003).
- **Windows and Linux:** sound analysis runs only while the computer is plugged in and battery saver (on Linux, the power saver profile) is off, and says when it waits. A computer with no battery counts as plugged in.
- **Windows and Linux:** Home offers the year recap as the Android app does, a card from 1 December to 8 January with a New dot until the story is finished and, in January, the plays that arrived since you last looked.
- **Windows and Linux:** a second press of Play, Previous or Next inside 200 ms is ignored, and a song that can't be played or a wrong password gives a small shake (none with Motion off).
- **Windows:** the app's title bar takes the year recap's colours while the story is open.
- **Android, sheets:** every sheet opens as tall as what it holds, and scrolls where the screen is too small. "Who's listening?" opened half way, its Settings button under the gesture bar.
- **Android, wide windows:** the rows of Settings and its pages keep a readable width, in the middle of the window.
- **Windows and Linux, welcome:** "I already have a profile" can always be pressed, as on Android. With no profile on the computer yet it opens sign-in, instead of being a button too faint to see.
- **Windows and Linux, year recap:** each screen's main button (Next, Play, Save) stays whole at the foot in the smallest window and with large text. Where a screen is cut, its edge fades and the scroll bar shows.
- **Windows and Linux, small fixes:** a button that can't be pressed yet, such as Sign in before a name is typed, can be seen; in the recap, "Picture saved" no longer covers the dots under the pictures.
- **Web, LG and Samsung:** short messages ("Picture saved to your downloads", a mode's name, "Connected") show in a strip at the top that pages never reach, so they no longer cover buttons, queue rows or mix names. A narrow screen gives a long one two lines.
- **Web player in a narrow window:** the queue beside the player keeps room for the song names, which were cut to a few letters or run over by their own buttons. In a window 840 to 1199 px wide, moving a song up or down is in its menu, as on a phone; below 1000 px removing it is too. In Firefox the four buttons under the player stay on one line.
- **Web player on a phone:** on its side, Now Playing fits the screen: a smaller cover beside the song's name, more of the queue next to it, a narrow menu, and a Sleep mode whose words and buttons keep apart. On a narrow phone (320 to 389 px) the four buttons under the player stay on one line, and the queue keeps room for the song names.
- **Web, LG and Samsung:** the search box's focus ring goes round the whole box, magnifier included.

## 1.1.0 (2026)

The release notes are `docs/releases/v1.1.0.md`. Upgrading from 1.0.0: `docs/install/upgrading.md`.

- **The same on every version:** a playlist's cover mixes the albums in it (one album is shown whole), never four copies of one cover; the shuffle button goes off, shuffle, Smart shuffle (the spark symbol), on Android, the web, TVs and Roku, with the music server's picks as suggestions on the web and Roku; the web and Roku progress wave keeps its full height from start to end while playing.
- **Wear OS, polish:** a wavy progress ring that is flat when paused; play, pause and skips shaped like the phone's; scrolling screens with the time and a scroll bar; your mixes and Liked Songs in the app as well as on the tile; a long press removes one kept song; the crown's volume steps and a phone out of reach are shown; a tile that fills small and large watches; a black start screen.
- **Pebble, polish:** the like heart sits on the rule, so long artist names keep their room; round Pebbles lay out inside the circle; a larger text size on the watch is followed; the Encore mark on the waiting screens and in the watch's list of apps.
- **Small look fixes:** on a TV pages end above the mini player, with smaller album covers; full-screen lyrics on Windows and Linux fade out at the edges; the welcome screen there shows the app's mark with the name centred under it; the web player's button reads Sleep mode and the Roku queue panel is titled Queue.
- **Windows and Linux, caught up with Android:** Genres and Downloaded in the Library, sorting by plays and skips, an artist's top songs and similar artists, searching downloads only, sound analysis and moods, lyrics choices, a Guest banner, holding Previous or Next to scan, the time left on the progress line, and messages that no longer cover the player bar. What each app can and can't do: `docs/platforms.md`.
- **Windows and Linux, the year recap anew:** the same seven music-first screens as the Android app (welcome, top artist, your songs, top album, time listened, share, playlist) in colours taken from the art, two panes in a wide window; a song on each screen, Play album, and the Top Songs playlist with Play, Shuffle and Save to library; share pictures saved through the system's Save box. The chart cards and design packs are gone (ADR windows-0009).
- **Companion server status page** in the apps' look.
- **Android in desktop windows:** resizable at any size without restarting, a focus ring on every control, more shortcuts, right click, tooltips and the mouse's Back button (ADR android-0019).
- **Volume normalization** also levels songs that have no ReplayGain, from the loudness the sound analysis measured (on this device, or on another through the companion server), and Opus files on the device with their own R128 gains.
- **Companion server:** before upgrading its database it keeps a copy of it as it was; the Docker image carries the web player (set `ENCORE_WEB_DIR=/usr/share/encore/web`); the downloads and the image carry the licence texts of the libraries built into them.
- **Made for you:** pinned and hidden mixes sync between your devices, and a TV on its own shows the pins and leaves the hidden ones out.
- **Year recap on Android, remade:** seven screens about the music (your top artist, songs, album and time, pictures to share and your top songs playlist), with colours from the artwork and layouts for phones, tablets and TVs. It replaces the card story and its design packs (ADR android-0020).
- **Pebble:** the lyric line sits at the foot of rectangular screens, as in the design.
- **Windows and Linux, polish:** a cleaner wavy progress line; a player bar that never moves with a song's name, with long names scrolling; far less work while playing and idle; a table that sorts and sizes its columns, box selection, a keyboard focus ring, softer past lyric lines and lyric pictures; a mini player; the system's file chooser; a Motion choice under Appearance. On Windows also the app's own title bar, one copy at a time, taskbar buttons, progress and Jump List, an optional notification area icon and Windows Hello for PIN profiles.
- **Android, TV and watch:** a long song name scrolls in the players instead of being cut, and nothing moves with it.
- **Android:** songs of a server that can't be reached are dimmed, and a tap on the server retries it; refusing drop targets dim and say why; large screens dock Up next, Lyrics and Info; foldables keep the player, sheets and dialogs off the hinge.
- **Year recap on the web, LG and Samsung:** with the companion server connected, Home offers the newest year as the seven music-first screens, with snippets of your songs, Play album, the year's playlist and, in a browser, 9:16 pictures to save as PNG. The updated server is needed; it gives a player only its own profile's recap, under your choices (ADR web-0002).
- **Web, LG and Samsung, polish:** a wavy progress bar, scrolling names, volume in a browser, cover colours, and playlist renaming and (on Jellyfin) reordering.
- **Roku, polish:** long names glide, the progress wave moves smoothly, the Encore server's address can be typed, and the tile, splash and waiting screens carry the Encore logo.
- **Android TV:** Sleep mode after a while untouched (off until chosen).
- **One look and wording:** the web player and Roku say Like and Liked Songs, as the apps do; the desktop title bar and About show the app's sign; the server's status page fits a phone screen.
- **Licences:** the Apache 2.0 text ships beside the Material icons.
- **Watch:** plays made on the watch join the history; removing a profile removes its songs from the watch; the watch's own player has a progress ring, seeking and the crown's volume; sending songs carries on with the phone app closed.
- **Windows and Linux, the rest:** Share copies a song, album or mix in words; downloads check the free space; "Play on" in the narrow player bar; profile pictures; search in Settings; song snippets in the recap; southern-hemisphere seasons; the licence page holds the Rust crates' licence texts; being offline is noticed even with virtual network adapters.
- **Play on a TV:** Chromecast and Google TV, Roku and DLNA players, from the phone.
- **Roku channel, Wear OS app and Pebble watchapp.**
- **Year recap:** the story, its card and a widget on Android.
- **Android:** a 10-band equalizer and crossfade; online lyrics (LRCLIB, off by default, through the companion server); Hide explicit songs; profile PINs, server pages, sign-out and a Devices list; Liked Songs, genres, playlist reordering, smart shuffle, radio, time capsules and library sorts; several servers in one profile; finding the companion server; opt-in household learning; volume normalization and lyric sharing; a demo library and a choice of server libraries.
- **Windows on ARM:** a native arm64 installer and portable zip.
- **Windows and Linux downloads:** a Windows installer (for one person, no administrator rights) and a portable zip, a Linux `tar.gz` and AppImage, all with the Encore icon. How to install them: `docs/windows-linux/INSTALL.md`.
- **Tablets, foldables and keyboards:** drag songs and albums onto playlists and the queue; fold layouts; keyboard shortcuts, right-click menus and predictive back; a touch that wakes the screen does nothing.
- **Watch:** "Play on" from the watch, and songs the phone has downloaded can be kept on the watch and played without it.
- **Windows and Linux, lyrics and playlists:** synced lyrics (also full screen), Sleep mode, the sleep timer, likes and Liked Songs, playlists you make, reorder, rename and delete, song and album menus with radio and Why this song, drag and drop, and a pane you can resize.
- **Windows and Linux, sign in and play:** Jellyfin (with Quick Connect), Emby, Navidrome and other Subsonic servers, and Plex; sign-ins kept in Windows Credential Manager or the Linux keyring; Home, Mixes, Library, album, artist and playlist pages, Search, the queue, Now Playing; media keys and the system's media controls; keyboard shortcuts; the window's size is remembered.
- **Web, LG and Samsung:** a player for a browser, LG webOS TVs and Samsung Tizen TVs, signed in to Jellyfin or Emby itself, with history and mixes through the companion server. The server can serve it at `/web/` (`ENCORE_WEB_DIR`, off unless set). Not yet tried on a real TV.
- **Recap:** turning it off now holds on every device and on the companion server; past recaps can be deleted (also when clearing listening history); years the server keeps are listed; monthly recaps show.
- **Made for you** can be turned off, and its refresh time chosen.
- **Lyrics:** Search again on "No lyrics", when Find lyrics online is on.
- **Several servers:** a song that fails moves to its copy on another server. Swipe a server left to remove it.
- **Music on the device:** ReplayGain tags are applied, and WAV files keep their tags. Files are read once more at the next look.
- **Windows and Linux, the first two stages:** the app's foundations (it starts the core and shows its words) and the desktop audio engine (gapless playback, seeking, volume and ReplayGain, from a server or a file).
- **Roku on its own:** connected to the companion server (Settings on the TV), its plays join Encore's history under your privacy choices, and your mixes show on Home. Needs the updated server and phone app.

## 1.0.0 (2026)

The first release: the Android app, Encore TV and the companion server. The release notes are `docs/releases/v1.0.0.md`.

Security work before this release (an independent review of the companion server, 27 November 2026):

- **Sign-in:**
  - An Emby check uses a fresh device ID every time, so a token can't be taken for another person's earlier sign-in.
  - A Navidrome API key is named by the server, never by the name sent beside it.
  - A Navidrome profile's server is named by the companion, not by the device.
- **Rate limits:**
  - Sign-in is rate-limited per address, with IPv6 limited by its /64.
  - A second limit covers all sign-in attempts together.
  - Refreshes have their own limit.
  - Sign-in bodies are read only after the limit.
- **The status page** refuses requests that came through a proxy or tunnel.
- **Limits:**
  - A profile may have at most 100 devices.
  - Presence messages may be at most 16 KB.
  - Live messages are shared rather than copied for each device.
  - Each profile may run one mix build and one training at a time.
  - Every request has a two-minute limit.
- **Clearing listening history** can't be undone by a mix build or training that was running at the time.
- **Sound analysis** rows must have a version from 1 to 1000.
- **Android:** only Android Auto, the system's media controls, and apps you have trusted with media (watch apps, for example) may connect to Encore's media session. Other apps can no longer browse the library or the listening history through it.
