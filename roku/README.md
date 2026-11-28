# Encore for Roku

A Roku channel that plays the music the Encore app on your phone sends it, in Encore's look: colours from the cover, synced lyrics, the queue and a dim Sleep mode with a sleep timer (mock-up 51). The phone is the source; the Roku remote works too. The channel never signs in anywhere and stores nothing. It plays only from the phone's relay: a per-session address that can play nothing but the queue it was sent (ADR android-0007).

## Install it on your Roku (once)

Roku channels outside the Channel Store are installed through the Roku's developer mode.

1. **Let the phone control the Roku.** On the Roku, open Settings, System, Advanced system settings, Control by mobile apps, and choose **Enabled** (under Network access on some Rokus). With "Limited", the Roku refuses what Encore sends it. "Enabled" answers devices on your own network only; you don't need "Permissive".
2. **Turn on developer mode.** On the Roku remote, press Home three times, Up twice, then Right, Left, Right, Left, Right. Accept the terms, choose a password, and let the Roku restart. It shows its address, for example `http://192.168.1.x`.
3. **Get the channel.** Download `encore-roku.zip` from the Releases page, or from the `roku` workflow's run in GitHub Actions. (A zip made from the source alone has no fonts: the workflow makes them, with `tools/roku/fonts.py`.)
4. **Install it.** Open the Roku's address in a browser on the same Wi-Fi. Sign in as `rokudev` with the password from step 2, choose Upload, pick `encore-roku.zip`, then Install.

Encore appears among the Roku's channels. You don't need to open it: the phone starts it.

## Use it

In the Encore app, open Play on and pick the Roku under TVs. The channel opens on the TV and plays. Pick "This phone" to bring the music back.

On the Roku remote: the arrows and OK use the buttons on screen (Queue, Sleep mode, previous, play, next); Play pauses; Rewind and Fast Forward go to the previous and next song; Replay starts the song again; Back closes what is open. Lyrics, the queue and the skip buttons need an Encore app new enough to send them.

## How it talks to the phone

The phone uses Roku's External Control Protocol (ECP) on port 8060:

- `POST /launch/dev?url=…&title=…&artist=…&album=…&art=…&pos=…&ms=…&info=…&ctl=…` starts the channel on a song (`info`: its queue and lyrics as JSON; `ctl`: where the channel asks for `next`, `previous` or `jump/<entry>`);
- `POST /input?action=pause` (or `play`, `stop`, `seek&pos=…`, `info&info=…` when the queue changes, or a new `url=…`) drives it;
- `GET /query/media-player` reads back what is playing and where.

## Testing without a Roku

The `roku` workflow runs the channel in the BrightScript simulator with a stand-in phone (`tools/roku/sim`) and keeps pictures of each screen. The simulator plays no sound, so its build swaps in a silent player, and it is not a Roku: the last check is on a real one.
