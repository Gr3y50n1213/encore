# Encore for Roku

A Roku channel in Encore's look (mock-up 51). It works in two ways:

- **On its own.** Signed in to your Jellyfin server, it plays over your home network: Home, Library, album, artist and playlist pages, Search, Settings, a queue, synced lyrics, likes, shuffle and a dim Sleep mode with a sleep timer.
- **From your phone.** Pick the Roku in Play on and the phone sends it the music (the phone's relay, ADR android-0007), with the queue and lyrics. This works signed in or not, with any source Encore plays.

## Install it on your Roku (once)

Roku channels outside the Channel Store are installed through the Roku's developer mode.

1. **Let the phone control the Roku.** On the Roku, open Settings, System, Advanced system settings, Control by mobile apps, and choose **Enabled** (under Network access on some Rokus). With "Limited", the Roku refuses what Encore sends it. "Enabled" answers devices on your own network only; you don't need "Permissive".
2. **Turn on developer mode.** On the Roku remote, press Home three times, Up twice, then Right, Left, Right, Left, Right. Accept the terms, choose a password, and let the Roku restart. It shows its address, for example `http://192.168.1.x`.
3. **Get the channel.** Download `encore-roku.zip` from the Releases page, or from the `roku` workflow's run in GitHub Actions. (A zip made from the source alone has no fonts: the workflow makes them, with `tools/roku/fonts.py`.)
4. **Install it.** Open the Roku's address in a browser on the same Wi-Fi. Sign in as `rokudev` with the password from step 2, choose Upload, pick `encore-roku.zip`, then Install.

Encore appears among the Roku's channels.

## Sign in on the TV (to use it on its own)

1. Open Encore on the Roku. It looks for your Jellyfin server on the home network (or choose **Type the address instead**) and shows a six-digit code.
2. In the Encore app on your phone, open Settings, Servers, **Sign in a TV**, and enter the code. (Jellyfin's own app or web page works too: your profile, then **Quick Connect**.) No password is typed on the TV.

The TV keeps its own sign-in. On a home network it talks to Jellyfin over plain http, as Jellyfin's own apps do there, and the song addresses carry that sign-in's key. To end it, choose Settings, Sign out on the TV, or remove the device on Jellyfin's Devices page. Choose **Only play what my phone sends** to skip signing in.

## Use it

From the phone: in the Encore app, open Play on and pick the Roku under TVs. The channel opens on the TV and plays. Pick "This phone" to bring the music back. Starting something on the TV itself hands the phone's session back, paused.

On the TV: the menu on the left goes to Home, Library, Search, Playing and Settings. The ✱ button opens a menu for the selected song or album (Play next, Add to queue, favourites, Go to album, Play similar songs).

On the Roku remote: the arrows and OK use the buttons on screen (Queue, Sleep mode, previous, play, next); Play pauses; Rewind and Fast Forward go to the previous and next song; Replay starts the song again; Back closes what is open. Lyrics, the queue and the skip buttons need an Encore app new enough to send them.

## How it talks to the phone

The phone uses Roku's External Control Protocol (ECP) on port 8060:

- `POST /launch/dev?url=…&title=…&artist=…&album=…&art=…&pos=…&ms=…&info=…&ctl=…` starts the channel on a song (`info`: its queue and lyrics as JSON; `ctl`: where the channel asks for `next`, `previous` or `jump/<entry>`);
- `POST /input?action=pause` (or `play`, `stop`, `seek&pos=…`, `info&info=…` when the queue changes, or a new `url=…`) drives it;
- `GET /query/media-player` reads back what is playing and where.

## Testing without a Roku

The `roku` workflow runs the channel in the BrightScript simulator with a stand-in phone and a stand-in music server (`tools/roku/sim`) and keeps pictures of each screen. `tools/ci/check_roku.py` also fails on mistakes the simulator lets through (objects a Roku forbids on the screen's thread, component names Roku already uses, names that clash with functions). The simulator plays no sound, so its build swaps in a silent player, and it is not a Roku: the last check is on a real one.
