# Encore for Roku

A Roku channel in Encore's look (mock-up 51). It works in two ways:

- **On its own.** Signed in to your Jellyfin server, it plays over your home network: Home, Library, album, artist and playlist pages, Search, Settings, a queue, synced lyrics, likes, shuffle and a dim Sleep mode with a sleep timer.
- **With your phone.** Pick the Roku in Play on and the phone sends it the music, with the queue and lyrics, and is its remote. A Roku signed in to the same Jellyfin server plays its own copy of each song, so closing the app or leaving doesn't stop it. Otherwise the music comes through the phone (its relay, ADR android-0007): any source Encore plays, signed in or not. A phone can also take control of music started on the TV.

## Install it on your Roku (once)

Roku channels outside the Channel Store are installed through the Roku's developer mode.

1. **Let the phone control the Roku.** On the Roku, open Settings, System, Advanced system settings, Control by mobile apps, and choose **Enabled** (under Network access on some Rokus). With "Limited", the Roku refuses what Encore sends it. "Enabled" answers devices on your own network only; you don't need "Permissive".
2. **Turn on developer mode.** On the Roku remote, press Home three times, Up twice, then Right, Left, Right, Left, Right. Accept the terms, choose a password, and let the Roku restart. It shows its address, for example `http://192.168.1.x`.
3. **Get the channel.** Download `encore-roku-<version>.zip` from the [Releases page](https://github.com/Gr3y50n1213/encore/releases/latest), under **Assets** (no GitHub account needed), and don't unpack it. Developers can instead take `encore-roku.zip` from the `roku` workflow's run in GitHub Actions. (A zip made from the source alone has no fonts: the workflow makes them, with `tools/roku/fonts.py`.)
4. **Install it.** Open the Roku's address in a browser on the same Wi-Fi. Sign in as `rokudev` with the password from step 2, choose Upload, pick the zip, then Install.

Encore appears among the Roku's channels.

## Sign in on the TV (to use it on its own)

1. Open Encore on the Roku. It looks for your Jellyfin server on the home network (or choose **Type the address instead**) and shows a six-digit code.
2. In the Encore app on your phone, open Settings, Servers, **Sign in a TV**, and enter the code. (Jellyfin's own app or web page works too: your profile, then **Quick Connect**.) No password is typed on the TV.

The TV keeps its own sign-in. On a home network it talks to Jellyfin over plain http, as Jellyfin's own apps do there, and the song addresses carry that sign-in's key. To end it, choose Settings, Sign out on the TV, or remove the device on Jellyfin's Devices page. Choose **Only play what my phone sends** to skip signing in.

## History and mixes (with an Encore companion server)

If you run the Encore companion server, choose Settings, **Listening history and mixes** on the TV. It looks for the server on your network; press OK again to connect to the one it names. If the search finds nothing, choose **Type the Encore server's address** (it starts with your music server's computer and port 8097); once a server answers there, press OK on the row above to connect. From then on, what the TV plays on its own joins your Encore history (so mixes and the year recap see it), and your mixes show on Home under **Made for you**.

- The server and the phone app must be this version or newer. Open the phone app once after updating it: the TV waits to hear your privacy choices, and keeps up to 20 plays meanwhile.
- With Learn from my listening off, Private listening on or "Sync listening to my server" off on a phone, the TV's plays aren't kept and no mixes show.
- The server's computer must let the TV in: UDP 8097 (finding it) and its port (8097/TCP unless you changed it).
- Sign out, or pressing the row twice, removes the TV's sign-in from the server.

Without a companion server nothing changes.

## Use it

**From the phone.** In the Encore app, open Play on and pick the Roku under TVs. The row says what a tap will do:

- **Plays on its own · tap to send your music.** The TV fetches the songs itself. Now Playing says "Closing the app won't stop it", and the music goes on if the phone leaves the network or the app is closed: the TV takes over the queue as it last heard it.
- **Playing now · tap to control it** (nothing playing on the phone). The TV's queue becomes the phone's, and the phone its remote.

While a Roku plays, Now Playing has **Bring it back to this phone** (also "This phone" in Play on) and **TV sleep mode**. A song chosen on the phone plays on the TV. Starting something on the TV itself hands the phone's session back, paused.

**On the TV.** The menu on the left goes to Home, Library, Search, Playing and Settings. The * button opens a menu for the selected song or album (Play next, Add to queue, Add to playlist, Like, Go to album, Go to artist, Play similar songs). In the queue, * moves a coming song up or down, or removes it. During a phone's session, Play next and Add to queue go to the phone's queue.

A song or artist name too long for Now Playing or Sleep mode waits two seconds, glides to its end, waits and glides back. While a song plays, the progress bar keeps its full wave from start to end; paused, it lies flat.

**The mode button** on Now Playing goes through: in order, **Shuffle**, **Smart shuffle** (the spark symbol: shuffled, with a suggestion after every four songs, which leave when you turn it off; on the TV's own music the suggestions come from the music server's instant mix, the same artist and songs you like), **Repeat this song** and **Autoplay**. On the TV's own music, Autoplay mixes songs like what you're playing (the server's instant mix, the same artist) and songs you like into the queue, two of yours then one pick, never the same artist twice running when there's a choice, and carries on as it runs low; the picks are marked in the queue. During a phone's session the button sets the phone's Shuffle, Smart shuffle, Repeat and Autoplay.

On the Roku remote: the arrows and OK use the buttons on screen; Play pauses; a press of Rewind or Fast Forward goes to the previous or next song and holding one moves within the song; Replay starts the song again; Back closes what is open.

## How it talks to the phone

The phone uses Roku's External Control Protocol (ECP) on port 8060:

- `POST /launch/dev?url=…&title=…&artist=…&album=…&art=…&pos=…&paused=1&ms=…&info=…&ctl=…&own=<server>:<item>&from=…` starts the channel on a song (`info`: its queue and lyrics as JSON; `ctl`: where the channel answers; `own`: the song on the music server, which a TV signed in there plays itself);
- `POST /input?…` drives it: a new `url=…`; `action=pause`, `play`, `stop`, `seek&pos=…`, `info&info=…` (the queue changed); `action=attach&ctl=…` (take control); `action=free` (the phone is leaving: carry on); `action=sleep`;
- `GET /query/media-player` reads back what is playing and where.

Every `input` from the phone carries its `ctl`, so the channel listens only to the phone that has it. The channel answers with `GET <ctl>/…` to the phone's relay: `next`, `previous`, `jump/<entry>`, `move/<entry>/up|down`, `remove/<entry>`, `mode/off|shuffle|one|autoplay`, `add?server=…&where=next|end&ids=…`, `release?ms=…` (the session is over: the TV started music of its own, or another phone took it; `ms` is where this phone's song was), `own` or `relay` (where it gets the song), `finished`, `alone` (it went on without the phone: be its remote again) and `state?server=…&at=…&ms=…&playing=…&ids=…` (its queue, when asked to hand over). A request that gets no answer at all means the phone has gone: a TV playing its own copy then does the thing itself, and tells the phone `alone` for five minutes.

## Testing without a Roku

The `roku` workflow runs the channel in the BrightScript simulator with a stand-in phone and a stand-in music server (`tools/roku/sim`) and keeps pictures of each screen. `tools/ci/check_roku.py` also fails on mistakes the simulator lets through (objects a Roku forbids on the screen's thread, component names Roku already uses, names that clash with functions). The simulator plays no sound, so its build swaps in a silent player, and it is not a Roku: the last check is on a real one.
