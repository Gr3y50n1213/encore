# Other places to publish Encore

Facts read on **30 November 2026**. Read [README.md](README.md) first.

## 1. Amazon Appstore (Fire TV and Fire tablets)

**Reach.** Amazon ended its Appstore for ordinary Android phones on 20 August 2025; it continues on Fire TV and Fire tablets (excerpt) [1]. Newer Fire TV Sticks (for example the 4K Select of 2025 and the 2026 HD and 4K models) run **Vega OS**, which does not take Android APK files; Android apps reach it only through a cloud streaming programme for apps Amazon picks (excerpt) [2][3]. Encore has no Vega version. Fire OS devices still take APK or AAB files (excerpt) [3].

**Cost.** The developer account is free [4].

**Before submitting**
1. Test on a real Fire tablet and Fire OS TV. Fire devices have no Google Play services, so "Play on" with Google Cast and the Wear link cannot be expected to work: ask a developer to hide them on Fire (code: `android/app/build.gradle.kts` dependencies, `playback/tv/`, `wear/`).
2. Fix the TV items from the Google Play guide (banner with name, TV-only manifest).

**Files.** Fire tablet: `encore-<version>.apk`. Fire TV: `encore-tv-<version>.apk`, both from a GitHub release (or `.aab` files).

**Steps**
1. Create an Amazon account, then sign in to the Amazon Developer Console with the same email [4][5]. Identity checks exist but their rules were **not read**.
2. Read the Presubmission Checklist [4].
3. Add a new app, upload the file, choose the devices [6].
4. Listing: 512x512 PNG icon with transparency and 3 to 10 screenshots (excerpt) [5]; for Fire TV, 1920x1080 screenshots without transparency and, per older material, a 1280x720 app image without transparency (excerpt, follow the form) [7].
5. Description (README draft), privacy link, content rating answers.
6. In testing instructions give the demo library steps and demo server.
7. Submit.

**Signing.** Whether Amazon re-signs your app, and how to keep your own key, was **not confirmed**. Check before releasing: it decides whether GitHub installs can update from Amazon.

**Review time** and rejection list: **not confirmed**; Amazon says content policy violations are the most common reason (excerpt) [5]. Updates: upload a higher version code to the same listing. Agreement and licence terms: **not read**.

## 2. F-Droid (Android, free software only)

**Today Encore is not eligible.** F-Droid forbids Google Play services libraries; the app must offer a build without them [8]. Encore uses `play-services-cast-framework`, `play-services-wearable` (and `media3-cast`, which depends on Cast).

**Changes needed**
1. A second build variant without Cast and without the Wear link (`android/app/build.gradle.kts`, code in `playback/tv/` and `wear/`). The watch app depends on the same library, so leave it out.
2. Build everything from source with free tools, including the Rust core; justify the model file `yamnet-v1.bin` (Apache-2.0, see its `NOTICE`); ready-made binaries only from the sources F-Droid allows [8].
3. Declare any "anti-features" (warnings such as dependence on a non-free service); hiding them leads to rejection [8].
4. Add store text and pictures in the repository in the "Fastlane" folder layout [9].

**Steps** [9]
1. No fee; a GitLab account.
2. Tag the release in git.
3. Copy (fork) the `fdroiddata` project, add `metadata/<app ID>.yml`.
4. Run `fdroid lint`, `fdroid rewritemeta`, `fdroid build`, or use the online checks.
5. Open a merge request marked "New App". Staff review it (time **not confirmed**). After merging, the app appears in about 24 to 48 hours.

**Signing.** F-Droid signs with its own key, so users cannot switch between the GitHub and F-Droid versions without reinstalling. "Reproducible builds" (F-Droid proves its build equals yours and can ship your signature) avoid this; decide at the start because switching later is hard [9].

An AI-material rule was not found on the page read (**not confirmed**).

## 3. Samsung Galaxy Store (Samsung Android phones and tablets)

- Needs a Samsung account and **commercial seller status even for free apps**; that involves a business or identity check and verifiable bank or PayPal details, documents in English, and can take days to weeks [10] (excerpt for "free apps too" [11]). A company address email is preferred [10]. Fees: none listed; a D-U-N-S business number may cost money outside the US [10].
- New Galaxy Watches (Wear OS) get apps from Google Play, not here (excerpt) [11].
- Phone apps need a recent target API level, 64-bit code and, since 1 July 2026 for apps on Android 15+, 16 KB page support (excerpt) [11]. Encore appears to meet these.

**Steps:** create the account at Seller Portal, apply for commercial status [10], register the app, upload the phone `.apk` from the GitHub release (or `.aab`, excerpt), add listing, privacy link and tester instructions, submit [12]. Picture sizes, signing rules and review times: **not confirmed**. My advice: low value if you are already on Google Play.

## 4. Hosting the web player

Not a store: you put the web player on a web address.

1. Take `encore-web-<version>.zip` from the release and unpack it.
2. **Easiest and safest:** let each user's companion server serve it (`ENCORE_WEB_DIR`, see `docs/server/INSTALL.md`).
3. **Public site:** upload the folder to any web host. Then:
   - a page on `https://` can only reach servers that also use `https://` (`web/README.md`);
   - users connecting a companion server must add your site's address to `ENCORE_PLAYER_ORIGINS`.
4. **GitHub Pages** (free hosting from GitHub): not meant for running a business or for sensitive transactions such as sending passwords; limits are 1 GB site size and about 100 GB traffic a month [13]. The player sends the password straight to the user's own server, not to GitHub, but read that rule and decide; another static host avoids the question (my advice).
5. Show a link to `PRIVACY.md` and the source code. Note that your host sees visitors' network addresses; say so in the policy.
6. Keys: protect the hosting login and domain. Updates: upload the new folder.

## 5. Already covered or not applicable

- **Apple App Store (iPhone, iPad, Mac, Apple TV):** applies only once Encore has Apple apps; none exist yet. See `docs/shared/PLAN-PRODUCT.md`.
- **Amazon on ordinary Android phones, Amazon on Windows:** discontinued.
- **Vega OS store:** needs a new app in a different technology.
- **Galaxy Store for Tizen watches:** closed to new watch apps.
- **Fitbit:** no way to ship an app there for this project (owner's earlier finding; not re-checked).
- **Google Cast:** nothing to publish; Encore uses Google's default receiver.
- **Chrome Web Store, Steam:** nothing of Encore fits.
- **Companion server:** already published as a container image and files on GitHub; no store needed.
- **Possible later, not researched:** Snap Store (Linux), Huawei AppGallery, Vizio, Homebrew (needs a Mac app).

## Sources (read 30 November 2026)

1. Amazon Appstore changes (excerpt): https://developer.amazon.com/apps-and-games/blogs/2025/02/upcoming-changes-to-amazon-appstore-for-android-devices-and-coins-program
2. Vega (excerpt): https://developer.amazon.com/apps-and-games/vega
3. Fire OS overview and submitting apps (excerpts): https://developer.amazon.com/docs/fire-tv/ja-fire-os-overview.html and https://developer.amazon.com/docs/app-submission/submitting-apps-to-amazon-appstore
4. Amazon getting started: https://developer.amazon.com/docs/app-submission/getting-started.html
5. Understanding submission (excerpt): https://developer.amazon.com/docs/app-submission/understanding-submission.html
6. Upload your app file (excerpt): https://developer.amazon.com/docs/app-submission/upload-app-file.html
7. Fire TV asset specifications forum post (excerpt, old): https://forums.developer.amazon.com/articles/39345/what-are-the-specifications-of-the-new-fire-tv-ass.html
8. F-Droid inclusion policy: https://f-droid.org/en/docs/Inclusion_Policy/
9. F-Droid submitting guide: https://f-droid.org/en/docs/Submitting_to_F-Droid_Quick_Start_Guide/
10. Galaxy Store, get started: https://developer.samsung.com/galaxy-store/prepare.html
11. Galaxy Store notices and FAQ (excerpt): https://developer.samsung.com/galaxy-store/faq.html
12. Register your app (excerpt): https://developer.samsung.com/galaxy-store/launch.html
13. GitHub Pages limits: https://docs.github.com/en/pages/getting-started-with-github-pages/github-pages-limits
