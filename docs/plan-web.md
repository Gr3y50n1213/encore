# Plan: Encore in a browser, on LG webOS and on Samsung Tizen

One web code base in `web/`, built three ways. It follows the Roku channel (ADR android-0010 and android-0014): it signs in to the music server itself and plays on its own.

## Built with

- TypeScript, no framework, **no runtime dependencies**. Build tools only: TypeScript, esbuild, Node's own test runner and Playwright, pinned with a lockfile.
- esbuild bundles; TypeScript then lowers the bundle to **ES5**. The type check allows ES5 library calls plus `Promise`, so a newer one fails the build.
- Network calls use `XMLHttpRequest`. The styles use flexbox and `vw`; no CSS grid, custom properties or flex `gap`.
- Colours come from `design/tokens.json` and icons from the Android app's Material Symbols drawables, both at build time.

## Engines

| Target | Oldest engine it is built for | Source |
| --- | --- | --- |
| LG webOS TV 3.x (2016) and later | Chromium 38 | LG, "Web API and web engine" |
| Samsung Tizen 3.0 (2017) and later | Chromium 47 | Samsung, "Web engine specifications" |
| Browsers | current Chrome, Edge, Firefox and Safari | |

webOS 1.x and 2.x and Tizen 2.x (WebKit, 2014 to 2016) are not supported. CI runs the TV build in Chromium 38, 47 and 53 on Linux: the engines' versions, not the TVs' own builds of them.

## Music servers

- **Jellyfin**: Quick Connect, or the password once (never stored).
- **Emby**: the password once (never stored); Emby has no Quick Connect.
- **Left out: Navidrome and other Subsonic servers.** Their sign-in token is made from the password and works as one, so keeping it would be keeping the password.
- **Left out: Plex.** Its sign-in goes through plex.tv, a third party the player's rules don't allow.

## Features (all targets)

Home (Jump back in, Made for you, Recently added, Liked albums, Playlists), Library (Albums, Artists, Playlists, Songs, Liked), album, artist, playlist and mix pages, Search, Now Playing with synced lyrics, queue (jump, move, remove), song menu (Play next, Add to queue, Add to playlist, Like, Go to album or artist, Play similar songs), likes, one mode button (in order, shuffle, Smart shuffle with its spark symbol, repeat the song, Autoplay), Sleep mode with a sleep timer, the last queue kept, playback reports, and the companion server for history and mixes.

- Short messages show in a strip at the top. Pages, menus and the recap's buttons start below it, so a message covers no control, scrolled or not; on a narrow screen a long one takes two lines.
- Now Playing as in the apps: the wavy progress bar (its full height while playing; flat when paused and with reduced motion), names that don't fit glide to and fro (they end in "..." with reduced motion) and never move the layout, and the cover's colours behind.
- **Playlists**: rename (Jellyfin and Emby); change the order on Jellyfin (arrows in a browser, a song's menu on a TV).
- **Year recap** (ADR web-0002; with the companion, Jellyfin): a card on Home for the newest kept year, then Android's seven screens, each only with its data: welcome, top artist, your songs, top album, time listened, share and the playlist. A tap on the left 35 % goes back and elsewhere forward; arrows step; a hold or Space pauses; a swipe down or Escape closes; it goes on where it was for 30 days. Screens with a song play 12 s of it; Play album and the playlist (Play, Shuffle) use the player's queue. Browsers save the 9:16 pictures as PNG and share them where they can. TVs: the remote, Next on every timed screen, no motion, no saving.
- **Browser**: responsive (bottom bar on phones, rail on tablets, wide rail with a player bar on computers), light and dark after the system, keyboard and media keys, the system's media controls, volume and mute (not on iPhone and iPad, which keep volume to their buttons).
- **TVs**: the shared TV look (mock-up 45 and the Roku channel), arrows, OK and Back, the remote's media keys; hold OK for a song's menu.

## Left out, and why

- Playing what a phone sends (Play on): needs a phone-side change and a way for a phone to find the player; browsers can't listen for connections.
- Finding servers on the network: web apps can't send UDP. Addresses are typed.
- Downloads and offline play, equalizer, crossfade.
- Gapless: two audio elements can't join songs without a gap or overlap, many TVs play only one at a time, and a true join (Media Source) needs every song converted into pieces by the server.
- Changing a playlist's order on Emby: its entry numbers can't be trusted (ADR core-0022), and the apps' way, writing the whole list again, could be left half done by a closed tab.

## Companion server

History and mixes use `/auth/exchange`, `POST /tv/plays` and `GET /tv/mixes` (android-0014), with the platforms `web`, `webos` and `tizen` beside `roku`. The recap uses `GET /tv/recap` and `GET /tv/recap/{year}` (web-0002), which only read. Two additions, both **off by default**:

- `ENCORE_WEB_DIR`: the companion serves the built web player at `/web/`.
- `ENCORE_PLAYER_ORIGINS`: lets a player served from somewhere else (a TV app, another web host) call the player's own routes (CORS).

## Keeping it safe

Tokens stay in the app's local storage. A strict Content-Security-Policy allows only the app's own scripts and styles; it must allow any `http`/`https` address for music, covers and requests, because the server's address is the user's. The app only calls the music server and the companion. No `innerHTML`, no `eval`, no third-party requests (CI checks both).

## Packaged and tested

- `.github/workflows/web.yml`: type check, unit tests, build, browser tests against stand-in servers (screenshots uploaded), tests against real Jellyfin, Emby and companion servers started in CI, the TV build in old Chromium, and (`web-build.yml`) the webOS `.ipk` with LG's `ares-package` and the Tizen `.wgt` with Tizen Studio's CLI.
- The `.wgt` is signed with a throwaway certificate made in CI. A retail Samsung TV only installs a package signed with the owner's Samsung certificate (see `web/README.md`).
- `release.yml` adds the web player (zip), the `.ipk` and the `.wgt` to a release.
- Only a real TV can check: sound formats, the remote's keys, the screen saver, the on-screen keyboard and memory use.
