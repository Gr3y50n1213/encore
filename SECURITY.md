# Security

Encore is a music player for your own media server (apps for Android, Android TV, watches, Roku, web browsers, LG and Samsung TVs, Windows and Linux), with an optional companion server you run yourself. There is no telemetry, no analytics and no account with the project. The few other places it can connect to, such as an online lyrics service you turn on yourself, are listed in [PRIVACY.md](PRIVACY.md).

## Reporting a vulnerability

Please report it privately through GitHub: the repository's **Security** tab, then **Report a vulnerability**. Don't open a public issue for it. Include what you found, how to reproduce it, and what it affects (which app, the core, or the companion server) and the version. Leave out your own tokens, passwords and server addresses. You'll get an answer there.

## What protects your data

- **Tokens**:
  - The Android, Windows and Linux apps keep media-server and companion tokens in the operating system's keychain or keystore (on Windows, Credential Manager; on Linux, the keyring). The core holds them in memory only and never writes them to disk or a log.
  - The web, LG and Samsung player keeps its sign-in in the app's local storage on that device. Encore on Roku keeps its own sign-in on the TV. Signing out removes it. Someone with access to that browser or device may be able to use it.
  - The companion server stores only SHA-256 hashes of its own tokens, which are 32 random bytes from the operating system. Refresh tokens rotate; reusing an old one signs the device out.
- **The network**:
  - In the Android, Windows and Linux apps: https with the operating system's certificate checks, plain http only to addresses on your home network, and a self-signed certificate trusted only after you accept its fingerprint.
  - On a home network, Roku and the web and TV player may talk to your servers over plain http, where the sign-in travels unencrypted, also in song addresses.
  - A TV or speaker your phone plays to (Chromecast, Roku, DLNA) gets no server sign-in from the phone: only a pass for the songs in that queue, which ends with the session.
- **The companion server**:
  - It never stores music or your media-server token.
  - Devices only see devices of their own profile.
  - A player's sign-in (browser, LG, Samsung or Roku) can only send what it played, read the day's mixes and the cut-down year recap, and sign itself out; everything else, the listening history included, is refused. This narrows what a leaked companion token can do. It is not proof of what holds it: the device says what it is when it signs in, and whoever also has its media-server sign-in could sign in again as something else, so sign a lost player out on both ([ADR server-0003](docs/adr/server-0003-what-a-players-sign-in-may-do.md)).
  - Browser players on another address can use its player routes only if you set `ENCORE_PLAYER_ORIGINS`.
  - Sign-in is rate-limited.
  - The status page answers only on the home network.
  - The live link has size and rate limits.

  For use away from home, put it behind your own https reverse proxy or VPN. Behind a proxy, every request seems to come from the proxy's address, so all devices share one sign-in limit, and the status page refuses requests that came through a proxy.
- **A lost phone**: sign it out in the app's Devices list (or on the server, see [the server guide](docs/server/INSTALL.md#7-a-lost-device)), and on your media server too. A device signed out this way can't sign back in to the companion until you let it.
- **Watches**: a locked Wear OS watch shows no titles, covers or lyrics. A Pebble has no lock, so with "Hide listening history while locked" on it shows a song only while it plays.
- **The phone app**: only Android Auto, the system's media controls and apps you trusted with media (such as a watch app with notification access) can connect to Encore's media session.
- **Privacy**: Private listening, Guest and "Learn from my listening" off record nothing. History and likes stay on your devices and your own companion server.

## Supported versions

Fixes go to the main branch and the next release. Only the latest release on the Releases page is supported: update to it before reporting.

## Checking a download

Every release lists the SHA-256 of each file in `SHA256SUMS`. The Android APKs are signed with the project's own key, so Android refuses an APK signed by anyone else as an update to the one you have. The Windows programs are not code-signed.
