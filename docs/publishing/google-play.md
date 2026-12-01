# Publishing Encore on Google Play

Covers Android phones and tablets, Android Auto, Wear OS watches and Android TV. Facts read on **30 November 2026**. Read [README.md](README.md) first: it explains the marks (numbers, "excerpt", "not confirmed", "my advice") and the shared preparation.

## Words used here

| Word | Meaning |
| --- | --- |
| Play Console | The website where you manage your apps on Google Play |
| App ID / package name | The permanent technical name of an app |
| APK | An Android app file you can install directly (what GitHub releases have) |
| AAB (app bundle) | The file you upload to Play; Google makes the APKs from it |
| Signing key | A secret file proving that an app comes from you |
| Version code | A whole number that must go up with every upload |
| Track | A group of releases: internal test, closed test, open test, production (public) |
| Form factor | A kind of device: phone, watch, TV, car |
| Target API level | The Android version the app says it is made for |

## 1. What you will end up with

| Play listing (store page) | App ID | Contains |
| --- | --- | --- |
| Encore | the `applicationId` in `android/app/build.gradle.kts` | Phone and tablet app, Android Auto, and the Wear OS watch app (same ID) |
| Encore TV | the same ID plus `.tv` | The TV app |

The watch app **must** use the same app ID and signing key as the phone app [1]. The TV app has its own ID in the code today, so it is a second, separate app on Play with its own page and review.

## 2. Costs and time

- US$25 once, for the account [2]. Not refunded if identity checks fail [2].
- Testing: at least 14 days for a new personal account [3].
- Review: up to seven days or longer in exceptional cases [4]. The request for public release usually takes seven days or less [3].

## 3. Changes needed in Encore before the first upload

Give this list to whoever writes the code.

| # | What | Where | Why |
| --- | --- | --- | --- |
| 1 | Done in 1.1.0: the watch's version code (`1010100`) differs from the phone's (`10100`). Keep both rising with each release, the watch's always its own | `android/wear/build.gradle.kts`, `android/app/build.gradle.kts` | Every file in one app needs its own version code [5][6] |
| 2 | Add a way to sign with your upload key | both `build.gradle.kts` files, and a CI job | Today release builds are signed only with the key named `encore-test` (or the debug key) |
| 3 | Add a CI job that makes `.aab` files | `.github/workflows/` | `release.yml` makes only APKs. TV apps must be uploaded as bundles [7] |
| 4 | TV banner must show the app's name | `android/app/src/tv/res/drawable/tv_banner.xml` | It shows only the logo mark today; the name is required (TV-BN) [7] |
| 5 | Mark the TV build as TV-only (`android.software.leanback` required) and remove the phone-only parts it inherits: Android Auto entry, watch link, phone launcher entry | `android/app/src/tv/AndroidManifest.xml` | My advice, to avoid the TV app being offered to phones or reviewed as a car app |
| 6 | Show a watch "ongoing activity" while songs kept on the watch play, if it doesn't already | `android/wear/` (`KeptPlayerService`) | Required (WO-V4) [8]. No `OngoingActivity` code was found |
| 7 | Black backgrounds, a black start screen with the icon, round screens and large fonts are built in 1.1.0 and photographed in CI on emulators; check them on a real watch | `android/wear/` | WO-V13 to WO-V16 [8] |
| 8 | Privacy policy additions (see README) | `PRIVACY.md` | [9] |
| 9 | A public web page explaining how to delete data (draft in section 8) | new page | [10] |

Already fine: the apps target API 36. The rule since 31 August 2026 is API 36 for phones, 35 for Wear OS and 34 for Android TV [11]. Native code is built for 32-bit and 64-bit and aligned to 16 KB memory pages (`release.yml` checks it), as TV requires [7]. Cloud backup is off.

## 4. Open the developer account

1. Make a new Google account only for publishing (my advice). Turn on 2-Step Verification.
2. Go to https://play.google.com/console/signup and sign in. You must be at least 18 [2].
3. Accept the Developer Distribution Agreement (the contract with Google) [2].
4. Pay US$25 with a credit or debit card. Prepaid cards are not accepted [2].
5. Choose **Personal** or **Organization** [2][12]:
   - **Personal**: you. Needs the closed test in section 9. Google shows your **legal name, country and developer email** to the public. If you earn money through Play, your full address too. In the EEA (European Economic Area) and UK, Google asks whether you are a "trader" (acting for business); a trader's phone number may also be shown [12].
   - **Organization**: needs a registered organisation and a D-U-N-S number (a free-to-look-up business ID issued by Dun & Bradstreet). Legal name and address are public [12].
6. Verify your identity. Google may ask for a government ID and a credit card in your legal name [2]. Your contact email, phone and developer email are checked with one-time codes [12].
7. Install the **Play Console app** on a real Android phone and confirm you have a device (personal accounts) [2].

**Developer verification.** From 30 September 2026, certified Android devices in Brazil, Indonesia, Singapore and Thailand began blocking installs from participating stores of apps whose developer is not verified, with worldwide expansion in 2027 [13]. For Play developers the verified Play identity counts, and new apps' package names are registered automatically. Check the Play Console home page, and register there any app you also give out outside Play (your GitHub APKs) with its key [14].

## 5. Decide about signing keys (read twice)

Two keys exist [15]:

- **App signing key**: signs what users install. Google keeps it ("Play App Signing").
- **Upload key**: you keep it and use it to sign what you upload. If you lose it, Google can reset it.

Android only updates an app if the new file has the **same** signature. So choose:

| Option | Result |
| --- | --- |
| **A (my advice).** Give Google the key your GitHub releases already use | People who installed from GitHub can update from Play, and the other way round |
| **B.** Let Google create a new key (the default) | GitHub users must uninstall Encore (losing its on-device data) to move to the Play version |

For option A: before the first open-test or public release, open the Play app signing page, click **Change key**, and provide your own key, following the on-screen steps [15]. Do the same for the phone/watch app and the TV app. The key is the one stored in the repository secrets `ENCORE_TEST_KEYSTORE_B64` and `ENCORE_TEST_KEYSTORE_PASSWORD` (alias `encore-test`). You need the original file: GitHub secrets cannot be downloaded again. If you cannot find the file, only option B is left.

Make a separate upload key (ask your developer to run this once, on a trusted computer):

```
keytool -genkeypair -v -keystore encore-upload.jks -keyalg RSA -keysize 2048 -validity 10000 -alias upload
```

It asks for a password. Back up the file and password as described in README. Upload keys must be RSA 2048-bit or larger [15].

## 6. Make the upload files

Do not build on a weak computer; use the CI job from change 3. The standard Android build commands, run inside `android/`, are:

```
./gradlew bundlePhoneRelease bundleTvRelease :wear:bundleRelease
```

(plus the signing settings from change 2). Expected results:

| File to upload | Where it appears | Upload to |
| --- | --- | --- |
| `app-phone-release.aab` | `android/app/build/outputs/bundle/phoneRelease/` | Encore, phone tracks |
| `wear-release.aab` | `android/wear/build/outputs/bundle/release/` | Encore, Wear OS tracks |
| `app-tv-release.aab` | `android/app/build/outputs/bundle/tvRelease/` | Encore TV, Android TV tracks |

These paths are the usual Android ones; **not confirmed** by a build.

## 7. Create the app and its store page

1. In Play Console click **Create app** [16].
2. Enter the name (30 characters at most), default language, "App", and **Free**. Add a contact email for users [16].
3. Tick the declarations, including the Play App Signing terms, and click **Create app** [16].
4. Check the package name carefully at the first upload: it is unique and permanent [16].
5. Fill in **Main store listing**. Limits: name 30, short description 80, full description 4,000 characters [16]. Use the README draft. Category: Music & Audio (my advice).

### Pictures [17]

| Picture | Size and format | How many |
| --- | --- | --- |
| App icon | 512 x 512, 32-bit PNG with transparency, up to 1 MB | 1 |
| Feature graphic (banner on the store page) | 1024 x 500, JPEG or 24-bit PNG, no transparency | 1 |
| Phone screenshots | each side 320 to 3840 px, 9:16 or 16:9 shapes, up to 8 MB, long side at most 2.3 times the short side | 2 to 8 |
| Tablet / large screen screenshots | each side 1080 to 7680 px, 16:9 or 9:16 | at least 4 |
| Wear OS screenshots | square, at least 384 x 384, no transparency, no round mask, no watch frame or added text [8] | at least 1 |
| Android TV screenshot | real, unaltered, current version [7] | at least 1 |
| Android TV banner (store) | 1280 x 720, JPEG or 24-bit PNG, no transparency | 1 |
| Android Auto | no separate phone-app screenshot rule found; **not confirmed** | |

The CI job "Screenshots: phone, tablet, tv, wear" in `.github/workflows/android.yml` makes pictures with invented data (artifacts `encore-showcase-<form>`). Check each size: the tablet emulator's shape is not 16:9, so crop. There is no 512 px icon or 1024 x 500 graphic in the repository; make them from `android/app/src/main/res/drawable/ic_launcher_*.xml`. Show no other company's logo and no real album covers.

## 8. "App content" forms

Find them under **Monitor and improve > Policy and programs > App content** [18]. The answers below are **my drafts from `PRIVACY.md`**. You are legally responsible for them.

### Privacy policy [9][18]
Paste the public link. It must work without a login, in every country, and must not be a PDF.

### Ads [18]
**No.**

### App access (sign-in details) [18][19]
Choose that parts need sign-in, and give up to five instruction sets. Sign-in details must work at all times, from anywhere, be reusable and be in English (excerpt) [19]. Draft:

> No account with the developer exists. Fastest way: open the app, tap Get started, then "Try a demo library" at the bottom of the Connect screen. It creates sample songs with lyrics on the device; no network needed. To test a server: address `<demo server address>`, user `<demo user>`, password `<demo password>`. Encore plays only the user's own files and does not provide, sell or download content from third-party services. Android Auto, widgets and "Play on" (TV casting) use the same library. The watch app needs the phone app installed and paired.

### Target audience [18]
Choose 13 and over (my advice). Including children brings in the stricter Families rules.

### Content rating [20]
A questionnaire that gives age labels (the IARC system). Every app needs one or it is removed. Draft: a music player utility; contains no content of its own; no violence, sex, drugs or gambling in the app; no user-to-user communication or public sharing; no purchases; no location sharing. Answer the actual questions truthfully.

### Data safety [21]
Google's definition: data is **collected** if the app sends it off the device, **shared** if it goes to another company. Transfers the user starts and expects need not count as sharing. Data kept only on the device need not be declared. The form is required even when nothing is collected, and so is a privacy policy [21].

Encore sends data only to servers the user chose, but that still leaves the device. My careful draft:

| Question | Draft answer |
| --- | --- |
| Does the app collect or share data? | Yes, collects. Shares nothing |
| Types | Listening activity (play history, likes, playlists, search/browsing on the user's server), user name or ID on the user's server, a random device identifier or device name |
| Why | App functionality only. No advertising, no analytics |
| Optional? | Sync to a companion server and "Find lyrics online" are optional |
| Encrypted in transit? | **No.** Yes is allowed only if *all* sent data is encrypted (excerpt) [21]. Encore permits plain `http` on a home network, including TV relay |
| Can users ask for deletion? | Yes: Settings > Privacy and data (clear history; delete profile and its data) |

**Check before you submit:** the exact names of Google's data type boxes were not read (**not confirmed**). Google says its Cast library collects device and app activity data [22]. Encore removes the part that sends it (`AndroidManifest.xml`, "CctBackendFactory"); have a developer confirm with a network test that nothing is sent. No data statement for the Wear library was found (**not confirmed**).

### Data deletion page [10]
Apps that let people create accounts need an in-app deletion path **and** a web link. Encore creates no account with you, but its plan (`docs/shared/PLAN-PRODUCT.md`) treats profiles as accounts. Publish this page and give its link (my draft):

> **Delete your Encore data.** The Encore project stores nothing about you. In the app: Settings > Privacy and data > Delete profile and its data. This also removes the profile on your own companion server. Without the app: open your companion server's admin page, or ask whoever runs it, to delete your profile; deleting its data folder removes everything. Your media server account and music are not touched. Questions: `<privacy contact>`.

Have a developer confirm each sentence (especially the admin page) before publishing.

### Foreground service permission [23]
A "foreground service" keeps working while the app is not on screen. Encore declares the **media playback** type.
1. Describe it: "Keeps playing the music the user started when the screen is off or another app is open."
2. Impact if stopped: "Music stops mid-song."
3. Record a screen video: open Encore, press play on a demo song, go to the home screen, show the notification still playing. The user must start playback.
4. Upload it somewhere viewable by link, paste the link, choose the Media playback use case.

### Other declarations
Government app: no. Financial features: none. Health features: none (my answers; the forms themselves were **not read**).

## 9. Testing (required for new personal accounts) [3]

Applies to personal accounts created after 13 November 2023. Plan for it to apply to each of your two apps (**not confirmed** whether once per account is enough).

1. Optional: use **Internal testing** first, for yourself.
2. Finish app setup, then create a **Closed testing** release and upload the `.aab`.
3. Add testers by email list or Google Group. Send them the opt-in link.
4. At least **12 testers** must stay opted in for **14 days in a row**. Recruit about 20 in case some leave (my advice).
5. Ask them to really use it and report problems. Write down what they said and what you changed.
6. On the Dashboard click **Apply for production**. Answer about: how easy recruiting was, what testers used, feedback and how you collected it; audience, value, expected installs; what you changed and why it is ready.
7. Wait (usually seven days or less). If refused, keep testing and apply again.

Google also produces a **pre-launch report** from automatic tests on test uploads [5]. Read it.

## 10. Release, device kind by device kind

### Phone and tablet
1. **Test and release > Production > Create new release**, upload (or promote the tested one), write release notes.
2. Choose countries. Click **Review release**, fix errors (warnings do not block), then roll out [4]. Start with a small percentage (my advice).
3. Tip: **Managed publishing** lets you choose when an approved change goes live [4].

### Android Auto [24][25]
1. **Test and release > Advanced settings > Form factors > Add form factor > Android Auto**.
2. Release the phone bundle to a testing track.
3. Google reviews against the car quality rules; this can take longer. A rejected car build blocks open testing and production, not closed testing [24].
4. Key media rule: no automatic playing on startup without the user choosing it (MA-1) [25]. Read the whole media checklist and test with Google's Desktop Head Unit (a car screen simulator).
5. Android Automotive (software built into cars) is a different thing; Encore has no build for it. Do not tick it.

### Wear OS [5][8]
1. **Advanced settings > Form factors > Add form factor > Wear OS**; add watch screenshots.
2. Upload `wear-release.aab` to the **Wear OS** closed test track.
3. Opt in to Wear OS and accept the review policy, then roll out.
4. The app is marked "not standalone" (needs the phone), which is allowed. The phone part must connect properly (WO-P5).
5. Put in the description: "Wear OS app: controls Encore on your phone and plays songs you send to the watch. Needs the Encore phone app. Includes a tile with your mixes and a complication showing the current song." Tiles and complications (small items on the watch face) must be mentioned. One Google page lists leaving out "Wear OS" as a common rejection [5], so include the words.
6. Common rejections: broken function, missing watch screenshot, bad layout on round screens [5].

### Android TV (the second app) [7]
1. Create the **Encore TV** app (section 7), then **Advanced settings > Form factors > Add Android TV**.
2. Upload `app-tv-release.aab`, add TV screenshot and TV banner, repeat sections 8 and 9.
3. Reviewers check: TV home screen icon and banner with name; everything usable with arrows and OK; Back returns to the TV home screen; no Menu button needed; nothing cut off at the edges; media controls while playing in the background; play/pause keys work; the screen saver ("Ambient Mode") is not blocked during music unless the screen shows moving pictures (check Sleep mode, `ui/player/SleepMode.kt`, which keeps the screen on while playing).
4. In App access, include the demo instructions or server (TV-G5). Check on a real TV that the "Try a demo library" button can be reached with the remote.

## 11. Common rejection reasons for this kind of app (and the cure)

| Reason | Cure |
| --- | --- |
| Reviewer cannot get in | Demo library steps **and** a working demo server [19] |
| Looks like another company's official app | "Not affiliated" line; no other logos; "Jellyfin", "Plex" and so on not in the name (excerpt) [26] |
| Screenshots with copyrighted covers or other brands | Use invented demo data |
| Data safety does not match the policy or the app | Compare all three before each release [9] |
| Foreground service video missing or unclear | Section 8 |
| Broken on a device kind you ticked | Test on that device or emulator first |

If rejected, read the email, fix, and for sign-in problems edit **Sign-in details**, save, then **Publishing overview > Send for review** [18]. Appeal only if you believe Google is wrong.

## 12. Updates later

1. Raise `versionName` and every `versionCode` (the release tag must match, see `release.yml`).
2. Build the `.aab` files in CI, signed with the upload key.
3. Create a release, test, then promote to production.
4. Every year Google raises the required target API level (deadline has been 31 August) [11].
5. Update Data safety and the privacy policy whenever data handling changes.
6. Keep the demo server running.

## Licence check

MPL-2.0 code with Apache-2.0 libraries and Google's closed Play services libraries: no conflict was identified. The full Developer Distribution Agreement was **not read** for this guide. Put the source link in the description. The app shows third-party licences (built from `android/THIRD_PARTY_LICENSES.md` and `core/THIRD_PARTY_LICENSES.md`).

## Sources (read 30 November 2026)

1. Wear OS packaging: https://developer.android.com/training/wearables/packaging
2. Get started with Play Console: https://support.google.com/googleplay/android-developer/answer/6112435
3. Testing rules for new personal accounts: https://support.google.com/googleplay/android-developer/answer/14151465
4. Publishing status and review: https://support.google.com/googleplay/android-developer/answer/9859751
5. Same as 1
6. Multiple APK support (version codes): https://developer.android.com/google/play/publishing/multiple-apks
7. TV app quality: https://developer.android.com/docs/quality-guidelines/tv-app-quality
8. Wear OS app quality: https://developer.android.com/docs/quality-guidelines/wear-app-quality
9. User Data policy: https://support.google.com/googleplay/android-developer/answer/10144311
10. Account deletion: https://support.google.com/googleplay/android-developer/answer/13327111
11. Target API level: https://developer.android.com/google/play/requirements/target-sdk
12. Required account information: https://support.google.com/googleplay/android-developer/answer/13628312
13. Developer verification: https://developer.android.com/developer-verification
14. Developer verification in Play Console: https://developer.android.com/developer-verification/guides/google-play-console
15. Play App Signing: https://support.google.com/googleplay/android-developer/answer/9842756
16. Create and set up your app: https://support.google.com/googleplay/android-developer/answer/9859152
17. Preview assets: https://support.google.com/googleplay/android-developer/answer/9866151
18. Prepare your app for review: https://support.google.com/googleplay/android-developer/answer/9859455
19. Sign-in details for review (excerpt): https://support.google.com/googleplay/android-developer/answer/15748846
20. Content ratings: https://support.google.com/googleplay/android-developer/answer/9898843
21. Data safety: https://support.google.com/googleplay/android-developer/answer/10787469
22. Cast data disclosure: https://developers.google.com/cast/docs/android_sender/data_disclosure
23. Foreground service declaration: https://support.google.com/googleplay/android-developer/answer/13392821
24. Distribute car apps: https://developer.android.com/training/cars/distribute
25. Car app quality: https://developer.android.com/docs/quality-guidelines/car-app-quality
26. Impersonation (excerpt): https://support.google.com/googleplay/android-developer/answer/9888374
