# Upgrading from 1.0.0 to 1.1.0

## The Android apps (phone and TV)

- **This is one way.** On first start, 1.1.0 upgrades the app's saved data. Version 1.0.0 cannot open it afterwards.
- A copy of the data from before the upgrade is kept, inside the app's private storage. There is no button that takes you back with it, and Android won't install an older version over a newer one (uninstalling erases the app's data, copy included).
- To keep your own copy of your history, likes and playlists first, export them under **Settings › Privacy and data**.
- Install the new APK **over** the old app. Don't uninstall first.
- Music on the phone is read once more the next time Encore looks at it (for ReplayGain and WAV tags).

## The companion server

Update it too. Several 1.1.0 features need it, among them online lyrics, history and mixes from a Roku or the web player, finding the server by itself, turning recaps off everywhere, and keeping a signed-out lost device out.

1. Make a backup with the **old** version: `encore-server backup <file>` (in Docker: see the comments in [server/compose.yaml](../../server/compose.yaml)).
2. The new server upgrades its database when it starts, and 1.0.0 cannot open it afterwards. Before it does, it keeps a copy of the database as it was in its data folder ([the copy made before an upgrade](../server/INSTALL.md#the-copy-made-before-an-upgrade)). Keep your own backup too: that copy sits on the same disk.
3. Replace the program, or pull the new image, and start it ([how](../server/INSTALL.md#10-updating)).

**Finding the server by itself** uses UDP port 8097. If you want it, allow that port in the server's firewall for your private network only, and in Docker publish `8097:8097/udp`. The server stays quiet while it listens only on its own machine and no `ENCORE_ANNOUNCE_URL` is set. Typing the address works as before.

After updating, open the phone app once and let it sync.
