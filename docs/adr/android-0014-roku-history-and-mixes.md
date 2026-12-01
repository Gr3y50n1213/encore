# android-0014: A Roku on its own writes history and shows mixes through the companion

Status: accepted (30 November 2026)

## Context

android-0010 left two gaps: music the Roku plays from its own sign-in counted on Jellyfin but never reached Encore's history, and Encore's mixes stayed on the phone.

Two things stop the TV from simply pushing events like a phone. A play is named by the stable song key (core-0004), which needs Unicode normalization a Roku doesn't have. And the profile's privacy choices live on the devices: a TV doesn't know them.

## Decision

- **Connecting is a choice on the TV.** Settings, "Listening history and mixes": the TV searches the home network (core-0032), shows what answered, and only a second press sends it the Jellyfin token, once (`POST /auth/exchange`, platform `roku`). It keeps the server's address and its own refresh token beside the Jellyfin ones, and sends one request at a time so the token is never used twice at once. Disconnect and Sign out send what waits, remove the TV on the server (`DELETE /devices/{own id}?leave=true`) and forget everything. No password is involved.
- **The server builds the play** (`POST /tv/plays`). The TV sends what Jellyfin says about the song, when it started, how long it was heard and how it ended. The server adds the song key and the skip signal with the core's own code and stores an ordinary `play` event under the TV's device, so history, mixes, the ranker and the year recap read it like any other. The event's ID comes from the TV, so sending twice stores once.
- **The devices say the choices.** The core writes a `listeningChoices` event when Learn from my listening, Private listening, "Sync listening to my server" or Hide explicit songs changes (and once after this update). It syncs like any event; older apps skip it. The server takes each signed-in device's latest word and the most careful one wins. A play is dropped for good when the choices refused it when it started or refuse it now. Until some device has said, nothing is stored and no mix is shown: the TV keeps up to 20 plays and asks again.
- **Never twice.** The TV writes down only its own music. During a phone's session the phone does. When the TV takes a phone's queue over, the song then on stays the phone's. When a phone takes control of the TV's music, the TV closes its part as handed off, which nothing counts.
- **A phone's queue taken over** is written down only if the phone's song details named a `listener`: the Jellyfin user name, sent by the Android app only while it records (not in Private listening, Guest or with learning off). It must be the TV's own user. So a guest's or another person's music never enters this history.
- **Mixes** (`GET /tv/mixes`): the same day's set the phones see, as Jellyfin item numbers; one is built only if there is none for today. Phones now send each song's items by server in the catalog (`items`). Home shows them in "Made for you"; none under the same choices that stop plays.
- Without a companion the channel does what it did before.

## Consequences

- Needs the updated companion server and the updated phone app: plays wait on the TV, and no mixes show, until a phone has synced once with this version (mixes also need one library sync, for the item numbers).
- A device with learning off or Private listening on stops the TV's plays for the whole profile, even if another device records. Signing that device out ends it.
- The TV's pinned and hidden mixes are not known: it shows the server's set, and a mix hidden on one phone still shows on the TV. (Done since: ADR core-0036.)
- The TV is left out of the phones' handoff devices; it is listed on the Devices page, where it can be signed out.
- The search finds servers on the home network only. An address can also be typed (30 November 2026): the TV asks `GET /health` there first and sends the sign-in only on a further press. A server's firewall must let the TV reach UDP 8097 and the server's port.
- A play whose channel is closed mid-song is sent at the next start as ended by the system, with the time heard at the last ten-second note.
