# Privacy

Encore is a music player for your own music. The project runs no servers and collects nothing: no analytics, no crash reporting, no ads, no account with the project.

## What Encore keeps, and where

- **On your device:**
  - your library's list of songs;
  - your listening history, likes and playlists;
  - what Encore has learned about your taste;
  - downloads and settings;
  - the names of TVs you sent music to in the last seven days.

  Each profile keeps its own history, likes and taste. Android protects them with its file encryption. Sign-ins are kept in the Android Keystore, never in plain files or logs. Nothing is backed up to Google's cloud or copied to a new phone. The Windows and Linux apps keep their data in your user folder and their sign-ins in Windows Credential Manager or the Linux keyring. The web, TV and Roku apps are described below.
- **On your media server** (Jellyfin, Emby, Navidrome or another OpenSubsonic server, or Plex): what any player of that server sends, such as what is playing, play counts and likes. That server is yours.
- **On your companion server**, if you run one: your profiles' history, likes, mixes, year recaps, devices and sound analysis, so your devices can share them. That server is also yours. It never stores music or your media-server password. You can see your devices there and sign one out. Before a newer version upgrades its database, it keeps a copy of it beside it; history or profiles deleted later stay in that copy until the next upgrade or until you delete the file.

## What Encore connects to

- The media servers and the companion server you add. Lyrics and covers come from your media server or from the files themselves.
- **Online lyrics, only if you turn on "Find lyrics online"** (off until you do): when your server and the file have no lyrics, your companion server asks [LRCLIB](https://lrclib.net) for them, sending the song's title, artist, album and length. LRCLIB sees your server, not your devices, and gets nothing about you or your listening. Whoever runs the server can switch this off there.
- **Plex only:** plex.tv, which Plex itself uses for signing in and for finding your server. A companion server checking a Plex sign-in also asks plex.tv which account it belongs to.
- **TVs and speakers on your own network**, looked for only while "Play on" is open (see below).
- **A companion server on your home network**, when the app searches for one: it asks the local network (UDP port 8097) and connects only to the one you pick.
- Nothing else.

Plain http is used only for addresses on your home network. Everywhere else it is https.

## TVs and speakers

- **From your phone** (Chromecast and Google TV, Roku, DLNA): the TV never gets your server sign-in. The phone passes the music on with a pass that works only for the songs in that queue and ends with the session. It travels over your home network.
- **Google Cast** uses Google's Cast library in Google Play services, which has its own privacy terms. Encore removes the part of that library that would report usage to Google, and starts it only when "Play on" is opened.
- **Encore on a TV that is signed in itself** (Android TV, Google TV, Roku): it connects to your media server like any other device. On Roku it keeps its own sign-in on the TV, and on a home network it talks to Jellyfin over plain http, with the sign-in's key in the song addresses. Sign out on the TV, or remove the device on your server, to end it.
- **A Roku on its own and your companion server:** only if you connect it in the TV's Settings. The TV sends your Jellyfin sign-in token once, so the server can check who you are, then what it played (title, artist, album, length, when, for how long). Your devices tell the server your listening choices (Learn from my listening, Private listening, Sync listening, Hide explicit songs), and the TV's plays are kept only when they allow it. Sign out on the TV removes its sign-in.
- **Encore in a browser, on LG webOS and on Samsung Tizen:** it signs in to your Jellyfin or Emby itself and keeps that sign-in in the app's local storage on that device (a password is sent once and never kept). It talks only to your media server and, if you connect it in Settings, to your companion server, which then gets the same as from a Roku. The sign-in that a Roku or one of these players holds to the companion can't read your listening history, change your profile or touch your other devices: it sends what was played, reads the day's mixes and the year recap, and signs itself out. Someone who has the device, and with it your media-server sign-in, could still sign in again as something else. On a plain http address the sign-in travels unencrypted, also in song addresses. Sign out removes it.
- **The year recap in a browser or on an LG or Samsung TV:** a connected player may read your own profile's kept recap from your companion server: the top artist, songs and album, the minutes and the year's playlist. It gets nothing about anyone else, and nothing while Sync listening or Learn from my listening is off, Private listening is on or Recap is off; deleted years are gone, and explicit songs are left out when you hide them. It keeps on the device only where you stopped in the story and whether its sound is on. A recap picture you save or share is made on that device. Anyone who can use that browser or TV can see what it shows.

## Watches

- **Wear OS:** your phone and watch talk through Google Play services' Wearable Data Layer, which only the two Encore apps can read from each other. A locked watch shows no titles, covers or lyrics. Guest, Private listening and profiles with a PIN send no mixes. If you send songs to the watch, they are copied into the watch app's private storage until you remove them (one song with a long press, or "Remove all"). A play of such a song goes back to the phone (which song, when, for how long and how it ended; no titles) and joins your history, unless Private listening, Guest or "Learn from my listening" off kept nothing at that time. To play them with the screen off, the watch app can keep running in the background.
- **Pebble:** the phone sends the song, artist, lyric line and Like state to the Pebble app on your phone, which passes them to the watch.

## Music on this phone

Encore reads only the folders you choose, and never changes or deletes a file. Nothing from those folders leaves the phone, except that "Find lyrics online", if on, can look up such a song's title, artist, album and length. "Stop using" a folder removes its songs from Encore and gives back Encore's access to it.

## Your choices

- **Private listening and Guest mode** record nothing.
- **"Learn from my listening"** can be turned off.
- **"Hide explicit songs"** can be kept on with a PIN, for a child's profile.
- **Settings › Privacy and data** lets you:
  - see what the app connects to;
  - export your history, likes and playlists as a file;
  - clear your listening history on every device;
  - delete a profile and all its data, here and on the companion server. If the server can't be reached, the app keeps trying and says it is waiting.

  Your media server's account and music are never touched.

## Changes

This page changes with the app. Its history is in the project's repository.
