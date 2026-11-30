# Publishing Encore in the Roku Streaming Store

Facts read on **30 November 2026**. Read [README.md](README.md) first. Roku calls apps "apps" or "channels".

**Important: Roku's main developer site, `developer.roku.com`, refused automated reading (403). Everything cited from it is a search excerpt. Read those pages yourself before doing anything.**

**Short answer: do not submit today.** The channel would fail Roku's checks, and one rule affects how the phone app controls the Roku.

## Words

- **Package**: the signed file Roku distributes (made on your own Roku from the `.zip`).
- **Certification**: Roku's tests and review before an app is public.
- **Static Analysis**: Roku's automatic code check.
- **Deep link**: opening the app straight at one song or album from outside.
- **ECP (External Control Protocol)**: the way another device on the network sends remote-control commands to a Roku.
- **Beacon**: a one-line signal the app sends to report that it finished loading.

## 1. The ECP problem (decide first)

Roku's ECP page says ECP commands may not be sent from third-party platforms, for example mobile apps (excerpt) [1]. Encore's Android app does exactly that: `android/app/src/main/kotlin/.../playback/tv/Roku.kt` uses `launch/dev`, `keypress`, `query` and `input` on port 8060. Also, since Roku OS 14.1 many commands work only when the user enables "Control by mobile apps" (excerpt) [1].

Before publishing: read the page and the developer agreement, and ask Roku (developer forum or support) in writing whether a music app's phone remote is allowed. If not, publish only the "plays on its own" mode, and consider removing the Roku option from the phone app. The same page also says apps must not send ECP commands themselves; the channel was not seen to do that, but have it checked.

## 2. Changes needed in Encore

| # | Change | Where | Rule |
| --- | --- | --- | --- |
| 1 | Send the "AppLaunchComplete" beacon when Home is drawn. Send the dialog beacons around the sign-in screen. None found in the code | `roku/components/MainScene.brs`, `Setup.brs` | 3.2; a missing beacon blocks publishing (excerpt) [2] |
| 2 | Add `rsg_version=1.3` and set the minimum system version Roku asks for (15.1.0). It was due to become an error on 1 October 2026 (excerpt) | `roku/manifest` | Static Analysis (excerpt) [2] |
| 3 | Support deep links (`contentId`, `mediaType`), or get Roku's written view on how this applies to a personal-server music app | `roku/source/main.brs` | 8.1 "all content types" [3]; (excerpt) [4] |
| 4 | Fast forward and rewind at three speeds. Today a press skips songs and holding seeks | `roku/components/NowPlaying.brs` | 9.9 [3] |
| 5 | Do not block Roku's screensaver for music, and check that "Sleep mode" is not seen as an in-app screensaver, which is banned (excerpt) | `roku/components/SleepView.*` | 3.11 [3]; [2] |
| 6 | Loading screen for waits over 3 seconds; Home fully drawn within the time limit (the checklist says 20 s, another Roku excerpt 15 s: aim under 15) | components | 6.1, 6.2 [3] |
| 7 | Clear messages when the server or network is down | components | 3.9 [3] |
| 8 | First screens must clearly show how to connect; the app must be usable or explain itself when not signed in | `Setup.brs` | 3.6, 3.7 [3] |
| 9 | Replace the development app number `dev` in the phone app with the store app's number (only if ECP is allowed) | `Roku.kt` (`CHANNEL = "dev"`) | The store app is not called `dev` |
| 10 | Pictures: nothing brighter than RGB 235,235,235; splash screen 1920x1080 and 1280x720 listed correctly; store poster and splash different; nothing stretched | `roku/images/`, `manifest` (HD splash points at the FHD file) | 4.8, 4.9, 5.2, 5.4, 5.5 [3] |
| 11 | Package at most 4 MB (check the built zip; fonts are added at build time) | `release.yml` job `roku` | 4.11 [3] |
| 12 | Updating must not sign users out or lose settings | registry code in `main.brs` | 3.1 [3] |
| 13 | Rewrite the old comment in `manifest` ("never signs in anywhere") and the subtitle: the app also works on its own | `roku/manifest` | Descriptions must be true (my advice) |
| 14 | The app must use the network only for its own purpose | all | 4.15, new in 2026 (excerpt) [5] |

Items 9.17 (low bitrates) and 9.5 (bookmarks for items 15 minutes or longer) are worded for video; how they apply to music is **not confirmed** [3].

## 3. Account

1. Make a Roku account for publishing, then enrol in the Developer Program. Enrolling, developing and publishing cost nothing (excerpt) [6].
2. Accept the Roku distribution agreement. Its text was **not read**; check it for open-source and trademark terms.
3. Identity checks for a free app: **not confirmed**. Bank and tax checks apply only to paid apps (excerpt) [7].
4. A buy-a-Roku-to-test step: you need a real Roku in developer mode (see `roku/README.md`, steps 1 and 2).

## 4. Make the upload file

1. Download `encore-roku-<version>.zip` from a GitHub release (made by the `roku` job in `release.yml`; a zip made by hand has no fonts).
2. Install it on your Roku in developer mode (`roku/README.md`) and test everything.
3. Make your signing key on the Roku with the `genkey` tool (excerpt, from older Roku material; steps **not confirmed**) [8][9]. It gives a developer ID and password.
4. Use the Roku's developer web page to **package** the installed app with that password. You get a package file; that, not the zip, is what you upload (excerpt) [9].
5. **Back up** the developer ID, password and one package file. Updates must be packaged with the same key; moving the key to another Roku ("rekey") needs an old package and its password. No way to recover a lost one was found [9].

## 5. Test with a beta app

1. In the Developer Dashboard add an app and choose **Beta**; upload the package; give testers the access code [10].
2. Limits: 10 beta apps, 20 testers each, a beta app is deleted after 120 days (excerpt) [10].
3. Raise the version numbers in `roku/manifest` for each new upload [10].

## 6. Create the public app

1. Add a public app in the Developer Dashboard [11].
2. Name: at most 30 characters, without the word "Roku" [11] (excerpt).
3. Descriptions: 300 characters shown on the TV, 1,500 online (excerpt) [11]. Use the README draft, shortened, and mention that a Jellyfin server is needed. Roku's version supports Jellyfin and the phone link only.
4. Poster: 540x405 JPEG or PNG (`roku/images/icon_fhd.png` is that size; check rule 4.8). Up to six screenshots, 1920x1080 (excerpt) [11]. CI makes simulated pictures (`tools/roku/sim`, artifact in `web.yml`); real captures from your Roku are better.
5. Answer **Yes** to the sign-in question in the app profile (excerpt) [11].
6. Support contact and privacy policy link: use `PRIVACY.md` (whether required for a free app: **not confirmed**). Choose countries and a content rating as the forms ask.
7. Give testers the demo server (README, step 5): address, user, password, plus how to type them on the TV. The channel signs in with a Quick Connect code, so add a password route for reviewers or write exact steps to approve the code in Jellyfin's web page. A reviewer without a phone must be able to get in.
8. Upload the package, run Static Analysis and the automatic behaviour tests until they pass (required to publish, excerpt) [5], run the checklist [3], then submit and schedule.

## 7. Review, rejections, updates

- Review time: **not confirmed**. After release, rollout can take up to 24 hours (excerpt) [12].
- Likely rejections: the items in section 2; reviewer cannot sign in; crashes (rule 3.3).
- Updates: raise the version, package with the same key, upload, pass the tests again. Roku usually announces rule changes in spring and autumn [5].

## Sources (read 30 November 2026)

1. External Control Protocol (excerpt): https://developer.roku.com/dev/docs/external-control-api
2. Static Analysis tests (excerpt): https://developer.roku.com/dev/docs/static-analysis-tool-1
3. Certification checklist: https://docs.roku.com/api/v1/published/channelcertificationchecklist/en/US/text
4. Certification criteria (excerpt): https://developer.roku.com/dev/docs/certification
5. Fall 2026 certification update (excerpt): https://blog.roku.com/developer/channel-certification-criteria-updates-october-2026
6. Account setup and first steps (excerpt): https://developer.roku.com/dev/docs/account-setup
7. Partner payouts (excerpt): https://developer.roku.com/dev/docs/partner-payouts
8. Packaging tutorial, old (excerpt): https://blog.roku.com/developer/tutorial-channel-packaging
9. Packaging Roku apps (excerpt): https://developer.roku.com/dev/docs/packaging-channels
10. Developer Dashboard, beta apps (excerpt): https://developer.roku.com/dev/docs/dashboard
11. App publishing (excerpt): https://developer.roku.com/dev/docs/channel-publishing-guide
12. Publishing FAQ (excerpt): https://partnersuccess.roku.com/hc/en-us/articles/15838538005911-FAQ-Channel-Publishing
