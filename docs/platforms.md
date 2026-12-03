# What works where

Encore's apps don't all do the same things. This page says what each one does, what it can't do, and why. It was checked against the code on 1 December 2026, for version 1.1.2.

Nothing here has been tried on every kind of device. The [release notes](releases/v1.1.0.md#not-yet-tried) list what has only run on build servers.

## At a glance

"Yes" means it is there. A dash means it isn't; the reasons are below.

| Feature | Android phone, tablet | Windows, Linux | Web browser | LG, Samsung TV | Roku on its own |
| --- | --- | --- | --- | --- | --- |
| Jellyfin | Yes | Yes | Yes | Yes | Yes |
| Emby | Yes | Yes | Yes | Yes | - |
| Navidrome and other Subsonic servers, Plex | Yes | Yes | - | - | - |
| Music files stored on the device, and the demo library | Yes | - | - | - | - |
| Several servers in one profile; several profiles, PINs, Guest | Yes | Yes | - | - | - |
| Home, Library, albums, artists, playlists, Search | Yes | Yes | Yes | Yes | Yes |
| Genres, artists' top songs and similar artists | Yes | Yes | - | - | - |
| Queue, shuffle, Smart shuffle, Repeat, Autoplay | Yes | Yes | Yes | Yes | Yes |
| Synced lyrics, Sleep mode and sleep timer | Yes | Yes | Yes | Yes | Yes |
| Find missing lyrics online (through the companion server) | Yes | Yes | - | - | - |
| Like songs; add songs to a playlist | Yes | Yes | Yes | Yes | Yes |
| Make and delete playlists | Yes | Yes | - | - | - |
| Rename and reorder playlists | Yes | Yes | Yes (reorder: Jellyfin only) | Yes (reorder: Jellyfin only) | - |
| Made for you mixes | Yes | Yes | With the companion | With the companion | With the companion |
| Moods from how songs sound | Yes | Yes | - | - | - |
| Listening history shared with your other devices | With the companion | With the companion | With the companion | With the companion | With the companion |
| Downloads and offline play | Yes | Yes (while the app is open) | - | - | - |
| Volume normalization | Yes | Yes | - | - | - |
| Equalizer and crossfade | Yes | Yes | - | - | - |
| Move music to another of your devices ("Play on") | Yes | Yes | - | - | Receives from the phone |
| Send music to a Chromecast, Roku or DLNA player | Yes | - | - | - | - |
| Year recap | Yes | Yes | With the companion (Jellyfin) | With the companion (Jellyfin) | - |
| Widgets | Yes | - | - | - | - |

## Windows and Linux

**Works:** all the "Yes" rows above, with the desktop's own comforts: a song table you can sort and resize, drag and drop, box selection, keyboard shortcuts, a mini player and the system's media controls. On Windows also the app's own title bar, taskbar buttons and progress, a Jump List, an optional icon by the clock, and Windows Hello for profiles with a PIN.

**Can't, and why:**

| Not there | Why |
| --- | --- |
| Music files stored on the computer, and the demo library | Only the Android app can pick folders and hand their files to the shared engine so far. |
| Sending music to a Chromecast, Roku or DLNA player | Planned as a phone feature: the phone stays the remote. |
| Widgets on the Windows Widgets board | Windows takes widgets from Microsoft Store apps only, and Encore is not in the Store. |
| Downloads while the app is closed | There is no background service. |
| Replaying recent songs without the network | The desktop player keeps no cache; download what you want offline. |
| Dimmed songs when one of your servers can't be reached | The desktop's link to the shared engine lacks that question. A song that fails is tried from another server, or skipped. |
| A progress notification, the Mica backdrop | Not built. The taskbar button shows progress. |
| Linux: the desktop's own header bar, a tray icon | Both need parts that can't be tried without a Linux desktop. The system's title bar is used. |
| A signed installer | A signing certificate costs money, so Windows warns about the download ([why](windows-linux/INSTALL.md#the-windows-protected-your-pc-warning)). |

Small limits: a change to volume normalization starts with the next song; a crossfade needs the next song set at least its length plus a few seconds before the end, so one turned on near the end of a song starts with the next, and a pause during a fade pauses it rather than ending it (on Android it ends); the recap's song snippets are not equalized; sound analysis runs only while the app is open, the computer is plugged in (one with no battery counts) and battery saver, or the power saver profile on Linux, is off; screen readers (Narrator, Orca) have not been tried.

## Web browser

**Works:** sign in to Jellyfin or Emby; Home, Library, Search; the queue; synced lyrics; likes; Sleep mode; the keyboard, media keys and the system's media controls; light and dark after the system. It fits phones, tablets and computers. With the companion server and Jellyfin, Home also offers your newest year recap: the story with snippets, Play album, the year's playlist, and pictures to save as PNG (or share, where the browser can).

**Can't, and why:**

| Not there | Why |
| --- | --- |
| Navidrome and other Subsonic servers | Their saved sign-in works like the password, so keeping it would be keeping the password. |
| Plex | Its sign-in goes through Plex's own website, which the player's privacy rules don't allow. |
| Downloads and offline play, equalizer, crossfade, volume normalization | The player is deliberately small and plays straight from your server. |
| Gapless play | A browser can't join two songs without a gap or an overlap unless the server converts every song. |
| "Play on" to the browser | A web page can't listen for other devices. |
| Finding servers on your network | A web page can't search a network. You type the address. |
| Reordering Emby playlists | Emby's position numbers can't be trusted, and a half-done change could damage the list. |
| Volume buttons on iPhone and iPad | Apple keeps volume to the device's own buttons. |
| Genres, moods, profiles | Only in the apps built on the shared engine (Android, Windows, Linux). |
| A year recap without the companion server, or with Emby | The server builds the recap from your devices' history, and names its songs by the Jellyfin items your phone sends. |
| Monthly recaps, earlier years, saving the year's playlist | Monthly recaps are built on a device; only the newest year is offered; the player can't make playlists. |

## LG (webOS) and Samsung (Tizen) TVs

The same player as the web one, in the TV look, used with the remote: arrows, OK, Back and the play keys; hold OK for a song's menu. The "can't" list of the web browser applies. The year recap keeps still on a TV, and its pictures can't be saved or shared there.

**Not yet tried on a real TV.** The builds are tested in old browser engines on a build server.

| Not there | Why |
| --- | --- |
| TVs older than about 2017 (webOS 3, Tizen 3) | Their browser engines are too old. |
| An app store install | Neither store has been applied to. LG needs developer mode; Samsung needs your own Samsung certificate ([how](../web/README.md)). |

## Roku

**Works on its own** with Jellyfin: Home, Library, album, artist and playlist pages, Search, the queue, synced lyrics, likes, shuffle, Smart shuffle, Repeat, Autoplay, Sleep mode with a sleep timer, and (with the companion server) your mixes and history.

**Works with your phone:** the phone sends it music from any source Encore plays, and is its remote.

| Not there | Why |
| --- | --- |
| Signing in to Emby, Navidrome or Plex | The channel was written for Jellyfin. Send those from the phone. |
| Downloads, equalizer, crossfade, volume normalization | A Roku channel plays what the server streams to it. |
| Renaming and reordering playlists, the year recap, profiles | Kept to the other apps. |
| A Channel Store install | The channel is installed through the Roku's developer mode ([how](../roku/README.md#install-it-on-your-roku-once)). |

## Android TV and watches

- **Encore TV** (Android TV, Google TV, Android projectors) is its own app with the TV look. See its [install guide](install/android-tv.md).
- **Wear OS watches** control the phone, start your mixes and can keep songs the phone has downloaded. **Pebble** watches control the phone. Both follow the phone; they don't sign in to a server.

## Companion server's status page

The optional [companion server](server/INSTALL.md) has a page at `/admin` for its owner: people's devices (sign one out, or let it back in), background jobs and what is stored. It answers only on your home network, only with the admin key, and has no `https://` of its own.

## Apple

There are no iPhone, iPad, Mac, Apple TV or Apple Watch apps yet ([roadmap](ROADMAP.md)): they need a Mac to build.
