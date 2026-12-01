# Encore in a browser, on LG webOS and on Samsung Tizen

One player, built three ways. It signs in to your Jellyfin or Emby server itself and plays: Home, Library, album, artist and playlist pages, Search, a queue, synced lyrics, likes, playlist renaming (and reordering on Jellyfin), shuffle and Smart shuffle, repeat, Autoplay, volume in a browser and a dim Sleep mode with a sleep timer. With an Encore companion server, what it plays joins your history, your mixes show on Home and, on Jellyfin, so does your year recap. The choices behind it are in `docs/plan-web.md` and `docs/adr/web-0001-web-and-tv-player.md`.

**Not yet tried on a real TV.** The TV packages are built and tested in CI only.

## Get it

From the [Releases page](https://github.com/Gr3y50n1213/encore/releases/latest) (under **Assets**; no GitHub account needed), or from the `web` workflow's run in GitHub Actions (the files named `release-*`):

| File | For |
| --- | --- |
| `encore-web-<version>.zip` | a browser |
| `encore-webos-<version>.ipk` | an LG TV |
| `encore-tizen-<version>-ci-signed.wgt` | a Samsung TV emulator; a real TV needs your own signature (below) |

## In a browser

1. Download `encore-web-<version>.zip` and unpack it into a folder on the computer that will serve it.
2. Serve that folder, in one of two ways:

- let the companion server serve it: set `ENCORE_WEB_DIR` to the folder and open `http://<server>:8097/web/` (see `docs/server/INSTALL.md`); or
- put the folder on any web server of your own. To connect such a player to the companion, set `ENCORE_PLAYER_ORIGINS` on the companion to the player's origin.

Opening `index.html` straight from the disk isn't supported. A page served over `https://` can only reach a media server and a companion that have `https://` addresses too.

3. Open the player's address in the browser.
4. Sign in with your media server's address. On Jellyfin the player shows a Quick Connect code (approve it in the Encore app under Settings, Servers, **Sign in a TV**, or in Jellyfin: your profile, then **Quick Connect**), or you can use your password. Emby takes the password. A password is sent to your server once and never stored.

## On an LG TV

An app outside LG's store is installed through developer mode.

1. On the TV, install **Developer Mode** from the LG Content Store, sign in with a free LG developer account, turn developer mode on and let the TV restart. Turn **Key Server** on.
2. On a computer, install LG's command line tools (`npm install -g @webos-tools/cli`) and add the TV: `ares-setup-device`, then `ares-novacom --device <name> --getkey` with the passphrase the Developer Mode app shows.
3. `ares-install --device <name> encore-webos-<version>.ipk`, then open Encore on the TV.

LG ends a developer mode session after a while (the app shows the time left and can extend it); the installed app is removed when it ends.

## On a Samsung TV

A Samsung TV installs only apps signed with a **Samsung certificate** made for that TV. CI has none and must not: the `.wgt` it makes is signed with a throwaway certificate, which shows that the package is well formed and installs on an emulator. To put Encore on a TV:

1. Install Tizen Studio with the TV extensions and Samsung's Certificate Extension.
2. On the TV, open Apps, type 1 2 3 4 5 on the remote, turn **Developer mode** on, enter the computer's address and restart the TV. Connect to it in Device Manager.
3. In Certificate Manager, make a **Samsung** certificate (TV): it needs your Samsung account, and a distributor certificate that lists the TV's DUID (Device Manager fills it in).
4. Sign the player again with it. Unpack the `.wgt` (it is a zip) into a folder, delete `author-signature.xml` and `signature1.xml`, then run `tizen package -t wgt -s <your profile> -- <folder>`.
5. `tizen install -n Encore.wgt -t <TV name>`.

Publishing in LG's or Samsung's store needs a seller account and their review; none of that is set up.

## On the remote

Arrows move, OK presses, Back goes back (on Home it leaves the app; a Samsung TV asks for a second press). **Hold OK** on a song, album or playlist for its menu (the yellow key does the same where there is one). Play, Pause, Rewind and Fast Forward work everywhere; on the progress bar, Left and Right move ten seconds.

## If something doesn't work

- **A TV can't reach the companion** though the address is right: set `ENCORE_PLAYER_ORIGINS=*` on the companion.
- **No mixes:** open the Encore app on your phone once after updating it, and let it sync its library.
- **A song stops or won't seek:** try Settings, Sound quality, Smaller, which has the server convert it.

## Build and test

Everything runs in GitHub Actions (`web.yml`): type check, unit tests (`npm test`), the build (`npm run build`, into `dist/`), browser tests against stand-in servers (`npm run e2e`), tests against real Jellyfin, Emby and companion servers (`e2e/real.mjs`), the TV build in Chromium 38, 47 and 53 (`e2e/old.mjs`), and the packages (`web-build.yml`). The pictures each test takes are the run's artifacts.

## About LG's packaging tool

LG's `@webos-tools/cli` ships its own fixed list of dependencies, some with published security advisories (GitHub's Dependabot lists them against `web/packaging/webos/package-lock.json`). They can't be updated from here: the tool locks them, and no newer release exists. The tool runs only in this repository's build, with a read-only token and no secrets, on files made by that same build, and none of it goes into the app.
