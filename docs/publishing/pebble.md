# Publishing the Encore watchapp in the Pebble appstore

Facts read on **30 November 2026**. Read [README.md](README.md) first. The current Pebble appstore is run by **Core Devices LLC** [1]. A `.pbw` is the watchapp file.

## 1. Before publishing

1. **Test on a real watch or at least the emulator.** `pebble/README.md` says nobody has tried it. This matters more than usual: new releases go live **immediately, with no review** [2].
2. Check that the phone app works with the current Pebble phone app (the "Legacy PebbleKit" permission in `pebble/package.json`, and `PebbleLink.kt` on Android).
3. Never change the `uuid` in `pebble/package.json`: it identifies the app (my advice; the dashboard reads it from the file [3]).
4. Read the legal pages [1][4][5][6] before agreeing.

## 2. Legal points

- Using the developer site and appstore falls under Core Devices' terms and privacy policy; publishing also under the **Developer Distribution Agreement** and **Program Policies** [1].
- You grant Core Devices a free, worldwide, non-exclusive licence to distribute your app and to show it for operating and marketing the platform. You promise you hold the rights to everything in it. You can leave with 30 days' written notice; they can end it if you break it [4].
- The word **Pebble** is a trademark with usage rules; do not put it in the app's name. Saying "for Pebble watches" in the description should follow their trademark guidelines (guidelines **not read**) [1].
- If an app collects user or personal data, get the user's consent first [1]. Encore sends song title, artist, lyric line and like state from the phone to the watch (`PRIVACY.md`); say so in the description.
- SDK (the developer kit): an excerpt of the SDK licence says it may be used only to make Pebble apps and may not be redistributed [5] (excerpt). Another current page says the SDK comes from Apache-2.0 licensed PebbleOS [1]. Encore ships no SDK, only the built app. How these two statements fit is **not confirmed**.
- The distribution agreement says nothing about open-source licences [4]. No clash with MPL-2.0 was identified.

## 3. Account

Sign in to the Developer Dashboard with Google, GitHub or Apple. The account is created at first sign-in; always use the same method [2]. Fee and identity checks: none mentioned (**not confirmed**). Protect that login: it is your "key"; no separate signing file is mentioned.

## 4. Prepare [3]

| Item | Requirement |
| --- | --- |
| App file | `encore-pebble-<version>.pbw` from a GitHub release (up to 4.4 MB) |
| Name | "Encore" (or the final name) |
| Description | required, plain text |
| Category | choose for a watchapp |
| Screenshots | optional but without them the listing is nearly empty; up to 5 per watch type, PNG, JPEG or GIF, exact screen size, no watch frame, each up to 4.4 MB |
| Sizes | aplite, basalt, diorite, flint: 144x168; chalk: 180x180; emery: 200x228; gabbro: 260x260 |
| Banner | optional, 720x320 |
| Icons | optional: small 80x80, large 144x144 (made from the name if missing) |

CI takes emulator screenshots with invented music (`.github/workflows/pebble.yml`, artifact `encore-pebble-pictures`).

Draft description:

> Controls Encore, the music player on your Android phone: shows artist, title and the lyric line being sung; Up for previous, Select to play or pause, Down for next, hold Select to like. Needs the free Encore phone app (`<link>`) and the Pebble phone app; allow "Legacy PebbleKit" when asked. Song details go only to your watch. Open source (MPL-2.0): `<repository link>`.

## 5. Publish [2]

1. In the Developer Dashboard click **New**.
2. Upload the `.pbw`. The dashboard reads the type, ID, version and watch types.
3. Enter name, description, category; add pictures.
4. Choose visibility: **Unlisted** first to test, then **Listed**. (**Hidden** is also offered.)
5. Click **Submit App**. It is live at once. A release can be saved as a draft instead.

(There is also a `pebble publish` command; it needs at least one screenshot for a new app.)

## 6. Updates

Raise `version` in `pebble/package.json`, take the new `.pbw` from the release, add it as a new release in the dashboard. Only the newest published release is offered [2]. An older guide on another site (rebble.io) describes a different appstore with emailed submissions; follow the repebble.com pages for this store.

## Sources (read 30 November 2026)

1. Legal agreements: https://developer.repebble.com/legal/
2. Publishing an app: https://developer.repebble.com/guides/appstore-publishing/publishing-an-app/
3. Preparing a submission: https://developer.repebble.com/guides/appstore-publishing/preparing-a-submission/
4. Developer Distribution Agreement: https://developer.repebble.com/legal/distribution/
5. SDK licence (excerpt): https://developer.repebble.com/legal/sdk-license/
6. Program policies (not opened): https://developer.repebble.com/legal/program-policies/
