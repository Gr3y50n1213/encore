# Installing the companion server

The companion server (`encore-server`) runs beside your media server (Jellyfin, Emby, Navidrome or another OpenSubsonic server, or Plex), on any system those run on: Windows, Linux, macOS, or Docker (NAS boxes included). It keeps your listening history, profiles and learned taste in sync between your devices, carries music from one device to another, builds your mixes, and shares sound analysis. It never stores or plays music. It talks only to your own media server, and for Plex also to plex.tv, to learn which Plex account a sign-in belongs to.

The companion is optional: the app works without it. You need it only to share history, likes and mixes between devices, to hand music from one device to another, or to look lyrics up online.

It is small: one program and one SQLite database.

New to this? You need a computer that stays on (the one running your music server is ideal), and you need to be able to run commands and set "environment variables" (named settings given to a program) on it. The path: get the program (step 1), tell it your music server's address with `ENCORE_MEDIA_URLS` (step 2), keep it running (step 3), make it reachable (step 4) and connect your devices (step 5). Downloads need no GitHub account.

## 1. Get it

- **Docker (any system, NAS):** the image is `ghcr.io/gr3y50n1213/encore-server` (amd64 and arm64), tagged with each release's version and `latest`. `server/compose.yaml` uses it: set your music server's address there, then run `docker compose -f server/compose.yaml up -d`. To build the image yourself instead, follow the comment in that file.
- **Windows, macOS, Linux:** download `encore-server-<version>-<system>` from the [Releases page](https://github.com/Gr3y50n1213/encore/releases): Windows x64, macOS on Apple silicon, Linux x64 and arm64. The files are under **Assets**. Unpack yours: inside are the program (`encore-server`, with `.exe` on Windows), its licence, the licences of the libraries built into it (`THIRD_PARTY_LICENSES.txt`; in the Docker image they are in `/usr/share/doc/encore-server/`) and this guide. The programs are not code-signed, so Windows or macOS may warn about them or block them the first time. The Linux builds are made on Ubuntu 24.04; if one doesn't start on an older system, use Docker. Check the download against `SHA256SUMS` on the same page. Or build it yourself: `cd server && cargo build --release --locked`.

## 2. Settings

Everything is set with environment variables.

| Variable | What it is | Default |
| --- | --- | --- |
| `ENCORE_MEDIA_URLS` | Your media server's address as this machine reaches it, for example `http://127.0.0.1:8096` (Jellyfin or Emby), `http://127.0.0.1:4533` (Navidrome) or `http://127.0.0.1:32400` (Plex). Several, comma-separated, of any kind. Required (the older name `ENCORE_JELLYFIN_URLS` still works). Devices can only sign in with an account on one of these. | none |
| `ENCORE_SERVER_BIND` | Where it listens. | `127.0.0.1:8097` (this machine only) |
| `ENCORE_DATA_DIR` | The database folder. Back this up. | Windows `C:\ProgramData\Encore Server`, macOS `~/Library/Application Support/Encore Server`, Linux `/var/lib/encore-server`, Docker `/data` |
| `ENCORE_DISCOVERY` | Apps on the home network can search for this server (UDP port 8097) when it listens beyond its own machine or has an address to announce. `off` keeps it quiet. In Docker publish `8097:8097/udp` as well. | on |
| `ENCORE_ANNOUNCE_URL` | An `https://` address to give apps that search, such as your Tailscale address. Without it they get `http://<this machine>:<port>`. | none |
| `ENCORE_SERVER_NAME` | The name a search shows. | `Encore server` |
| `ENCORE_ONLINE_LYRICS` | `off` stops this server looking lyrics up on LRCLIB for devices that turned "Find lyrics online" on (it is off on every profile until someone turns it on). When on, the server sends LRCLIB only a song's title, artist, album and length, as `Encore/<version>`, one request at a time, and keeps the answers. | on |
| `ENCORE_WEB_DIR` | A folder holding the web player (`encore-web-<version>.zip` from the Releases page, unpacked). The server then serves it at `/web/`. See "The web player" below. | none (not served) |
| `ENCORE_PLAYER_ORIGINS` | Lets a player that comes from somewhere else (a TV app, or the web player on another web host) call the player's own routes from a browser (CORS): origins such as `https://player.example`, comma-separated, or `*` for any. The status page and the apps' routes are never opened this way. | none (closed) |

Listening on `127.0.0.1` is the safe start: nothing on the network can reach it until you put Tailscale, a tunnel or a LAN address in front of it (step 4).

## 3. Keep it running

- **Windows:** run it as a service, like Jellyfin, with NSSM (Jellyfin's Windows installer ships it):
  ```
  nssm install EncoreServer "C:\path\to\encore-server.exe"
  nssm set EncoreServer AppEnvironmentExtra ENCORE_MEDIA_URLS=http://127.0.0.1:8096 ENCORE_DATA_DIR=D:\EncoreServer\data
  nssm set EncoreServer AppExit Default Restart
  nssm start EncoreServer
  ```
- **Linux (systemd):** `/etc/systemd/system/encore-server.service`:
  ```
  [Unit]
  Description=Encore companion server
  After=network-online.target

  [Service]
  ExecStart=/usr/local/bin/encore-server
  Environment=ENCORE_MEDIA_URLS=http://127.0.0.1:8096
  StateDirectory=encore-server
  DynamicUser=yes
  Restart=on-failure

  [Install]
  WantedBy=multi-user.target
  ```
  then `systemctl enable --now encore-server`.
- **macOS (launchd):** a LaunchAgent plist with `ProgramArguments` set to the program, `EnvironmentVariables` for the settings and `KeepAlive` true, loaded with `launchctl load`.
- **Docker:** `restart: unless-stopped` in `server/compose.yaml`.

`encore-server health` asks a running server whether it is well (exit code 0 when it is).

## 4. Reach it from your devices

The app accepts `https://` anywhere, and plain `http://` only on the home network.

- **Tailscale (recommended):** HTTPS on your tailnet, on every device signed in to Tailscale, at home or away, with nothing opened to the internet:
  ```
  tailscale serve --bg --https=8443 http://127.0.0.1:8097
  ```
  In the app: `https://<machine>.<tailnet>.ts.net:8443`. Use a different port from anything already served (Jellyfin through Funnel often has 443).
- **Home network:** set `ENCORE_SERVER_BIND=0.0.0.0:8097`, allow port 8097 in the machine's firewall for the private network only, and use `http://<machine's LAN address>:8097`. Tokens travel unencrypted on the LAN this way, so prefer Tailscale when you can.
- **A public tunnel (Cloudflare Tunnel or similar):** point the tunnel at `http://127.0.0.1:8097` and use its `https://` address. The server is then reachable from the internet. Sign-in still needs a real account on your media server, and attempts are rate-limited. Every request through the tunnel seems to come from this machine, so all devices share one sign-in limit. The status page (`/admin/status`) refuses any request that came through a proxy or tunnel, so it answers only on the machine itself and the home network.

## 5. Connect each device

On the home network the app can find the server by itself (allow UDP port 8097 in the firewall for the private network only); check the address it shows before connecting. Otherwise type it: Settings › Servers and sources › Companion server address, then Connect. Each device signs in with its own media-server sign-in, so there is no new password. The Devices list there shows every device and can sign one out.

**A lost phone:** sign it out in the Devices list on another device, and sign it out on your media server too (Jellyfin and Emby: Dashboard › Devices; Navidrome: change the password; Plex: Settings › Authorized Devices). The companion trusts a sign-in the media server still accepts, so a phone still signed in there could sign in to the companion again.

## The web player

The Docker image carries the web player: set `ENCORE_WEB_DIR` to `/usr/share/encore/web` (the line is in `server/compose.yaml`). With the plain program, unpack `encore-web-<version>.zip` from the Releases page into a folder and set `ENCORE_WEB_DIR` to it.

`ENCORE_WEB_DIR` serves Encore in a browser: open `http://<the server's address>:8097/web/` (or the `https://` address you use in step 4). The page signs in to your Jellyfin or Emby itself, from the browser, so the browser must reach the media server too; a page opened over `https://` can only use a media server that also has an `https://` address. Connect it to this server in its Settings, "Listening history and mixes": it suggests this server's address, and needs no further setting.

The TV apps for LG webOS and Samsung Tizen come from their own packages (see `web/README.md`). If one of them can't connect to this server, set `ENCORE_PLAYER_ORIGINS=*`: a player signs in with its own key, never a cookie, so this gives other web pages nothing beyond what anything on your network can already ask.

### What a player may do here

A device that signs in as a player (`roku`, `web`, `webos` or `tizen`) can only send what it played (`POST /tv/plays`), read the day's mixes (`GET /tv/mixes`) and the kept year recap (`GET /tv/recap`, `GET /tv/recap/{year}`), and sign itself out (`DELETE /devices/{its own ID}?leave=true`). Anything else it asks with its sign-in is answered 403: no listening history, no other devices, no deleting the profile, no live link. The apps are not limited, and players signed in before this rule are, with nothing for you to do. The platform is what the device said when it signed in, and someone holding the device could sign in again with its media-server sign-in and say something else: for a lost browser or TV, sign it out here and on your media server (ADR server-0003).

## 6. Back it up

`encore-server backup <file>` writes a consistent copy of the database while it runs. Copy that file somewhere safe (a nightly task is enough). To restore, stop the server, remove `encore-server.sqlite-wal` and `encore-server.sqlite-shm` from the data folder if they are there, and put the copy back as `encore-server.sqlite`. Start the server again: devices notice the older data and send again what they made since the copy.

### The copy made before an upgrade

When a newer server finds a database that it has to upgrade, it first copies it to `encore-server.before-upgrade-v<number>.sqlite` in the data folder (the number is the old database's version), and says so in its log. If the copy can't be made (a full disk, say), the database is left as it was and the server doesn't start. Only the latest such copy is kept. It is a whole copy: it still holds anything cleared or deleted since, so delete it once you are happy with the new version. It doesn't replace your own backups, which should live somewhere else.

To go back to the older server: stop the server, move `encore-server.sqlite` (and its `-wal` and `-shm` files, if there) out of the data folder, rename the copy to `encore-server.sqlite`, and start the older program. What happened since the upgrade is not in it; devices send again what they had not yet synced.

## 7. A lost device

From any other device signed in with an Encore app: Settings > Devices > Sign out (a browser or TV player can sign out only itself). On this machine, without signing in:

- `encore-server devices` lists every profile's devices (ID, name, last seen, signed in or out);
- `encore-server revoke-device <id>` signs one out: its requests stop at once, its live link within a minute;
- `encore-server forget-device <id>` lets a signed-out device sign in again (it was found). Until then it can't, even with a valid media-server sign-in.

Also sign it out of your media server, which the companion can't do for you.

## 8. The status page

Open `http://<this machine>:8097/admin` (or `http://127.0.0.1:8097/admin` on the machine itself) for the background jobs, every profile's devices with Sign out and Forget, and what the server stores. It answers only on this machine and the home network, never through a proxy or tunnel, and it asks for the admin key:

```
encore-server admin-key
docker compose -f server/compose.yaml exec encore-server encore-server admin-key
```

(the first on a normal install, with the same `ENCORE_DATA_DIR` as the service; the second in Docker). The key is kept in `admin.key` in the data folder; delete that file and restart for a new one. It crosses the home network unencrypted unless the connection itself is, so don't open the page on a network you don't trust.

## 9. The year recap

From 1 December the server builds each profile's recap "so far" once a day, runs the final build from 1 January (again whenever a device syncs plays it missed), and locks it on 8 January. Every year is kept in the database (and so in its backups). A profile gets one once one of its apps has opened the recap, which is when the app tells the server how to build it.

The web, LG and Samsung players show the newest kept recap on Home (`GET /tv/recap` and `GET /tv/recap/{year}`). They only read: nothing is built for them, and they get only their own profile's top artist, songs, album, minutes and playlist, as your media server's items, so a phone must have synced its library (Jellyfin). The profile's choices are followed as for the mixes, and Recap off and Delete past recaps hold.

## 10. Updating

1. Back up first (step 6). A newer server may upgrade the database when it starts, and an older one then refuses to open it. (It also keeps a copy of the database as it was: see step 6.)
2. Docker, with the published image: keep `latest` (or set the new version tag), then run `docker compose -f server/compose.yaml pull` and `docker compose -f server/compose.yaml up -d`.
3. Otherwise: stop the service, replace the program with the new one and start it again. Settings and data stay where they are.
4. Check it with `encore-server health`.
