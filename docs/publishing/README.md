# Publishing Encore in app stores

These guides are for later. Today Encore is given out only on GitHub. Nothing here has been done yet, and no app was built while writing it.

All store facts were read on **30 November 2026**. Stores change their rules often, so open the linked page again before you act on it. In each guide:

- A number such as [3] points to the source list at the bottom of that file.
- **(excerpt)** means only a search-result excerpt of that official page was seen. Open the page yourself and check.
- **Not confirmed** means no official page that was read says it.
- **My advice** or **my draft** means it is a suggestion, not a store rule.

This is not legal advice.

## Which store reaches which devices

| Guide | Reaches | Cost to join | Difficulty | Biggest obstacle |
| --- | --- | --- | --- | --- |
| [Google Play](google-play.md) | Android phones and tablets, Android TV and Google TV, Wear OS watches, Android Auto | US$25 once | Hard | 12 testers for 14 days; code changes |
| [Amazon Appstore](other-stores.md#1-amazon-appstore-fire-tv-and-fire-tablets) | Fire tablets, Fire TV models that run Fire OS | Free | Medium | Newest Fire TV Sticks don't run Android apps |
| [Pebble appstore](pebble.md) | Pebble watches | Not confirmed (no fee mentioned) | Easy | Never tried on a real watch |
| [winget](windows.md#part-b-winget) | Windows PCs (command-line installs) | Free | Easy to medium | Unsigned installer may fail virus checks |
| [Microsoft Store](windows.md#part-a-microsoft-store) | Windows PCs | Account free; signing may cost money | Medium | A new package format, or a paid certificate |
| [Roku](roku.md) | Roku players and Roku TVs | Free | Very hard | The channel fails several current rules, and Roku restricts phone remote control |
| [LG](lg-webos.md) | LG TVs (webOS) | Not confirmed | Hard | Test documents; a demo server |
| [Samsung TV](samsung-tv.md) | Samsung TVs (Tizen) | Not confirmed | Hard | New sellers can publish in the United States only |
| [Flathub](linux-flathub.md) | Linux PCs | Free | Hard, may be refused | Flathub's rules on AI-written material |
| [F-Droid](fdroid.md) | Android, free software only | Free | Medium | Official catalogue from about February 2027; own source before that |
| [Others](other-stores.md) | Samsung Galaxy Store, a hosted web player | Mostly free | Varies | F-Droid forbids Google's libraries |

## Suggested order (my advice)

1. **Do the shared preparation below.** Every store needs it.
2. **Pebble and winget.** Cheap ways to learn how publishing works. Try the watchapp on a real watch first.
3. **Google Play**, phone app first. It reaches the most people. Start the 14-day test early.
4. **Google Play** for the watch, then the TV app.
5. **Microsoft Store** (package route that needs no paid certificate).
6. **Amazon**, if you own a Fire device to test on.
7. **LG**, then **Samsung**.
8. **Roku** only after the changes in its guide, or never.
9. **F-Droid** from about February 2027 ([fdroid.md](fdroid.md)); **Flathub** only after reading its blockers and deciding the work is worth it.

## Shared preparation (do this once)

1. **Decide the name.** "Encore" is a placeholder (`core/encore-core/src/brand.rs`, `docs/adr/core-0001-names-and-identifiers.md`). `docs/DECISIONS.md` says nobody has checked whether the name is free in each store. A quick web search found other apps and programs called Encore (an old Android music player, an iPhone concert diary and others). No trademark search was done. Search the trademark registers of the countries you care about (for the US, the USPTO search; for the UK and EU, their own registers), or ask a trademark lawyer.
2. **Decide the app ID.** The app ID (also called package name) is the permanent technical name of an app, written like a backwards web address. It is `applicationId` in `android/app/build.gradle.kts`. It uses a domain (web address) that the project's records say the owner holds. **After the first upload it can never change.** Make sure you still own that domain and will keep renewing it.
3. **Confirm the licence.** A licence is the text saying what others may do with your code. `LICENSE` is MPL-2.0 and `server/LICENSE` is AGPL-3.0, but `core/THIRD_PARTY_LICENSES.md` still says these are "a suggestion the owner has not confirmed". Confirm it, then fix that sentence.
4. **Finish the privacy policy.** A privacy policy is a public page saying what happens to people's data. `PRIVACY.md` is a good start. Add:
   - the words "Privacy policy" in its title;
   - who publishes the app (the same name as on the store) and a way to ask privacy questions (a contact address made for this);
   - how long data is kept and how to delete it, including on the companion server.

   Google requires these [1]. The public link will be `https://github.com/<your-GitHub-account>/encore/blob/main/PRIVACY.md`. The Android app already links to it (`android/app/src/main/kotlin/.../ui/settings/PrivacyPolicy.kt`). If the account or repository moves, change that file too.
5. **Make a demo server for reviewers.** A reviewer is the store employee who tries your app. Only the Android phone and TV code has the built-in demo library ("Try a demo library" on the first sign-in screen, `core/DemoLibrary.kt`). The Roku, web, LG, Samsung and desktop apps have none that was found, so reviewers need a real server:
   1. Run a separate Jellyfin server (not your own one) reachable on the internet with `https://`.
   2. Put only music you are allowed to share in it (for example music you made, or openly licensed music with credit given). Include a few songs with timed lyrics.
   3. Make a test user with a password and no administrator rights.
   4. Add the companion server if you want reviewers to see mixes.
   5. Keep it running for the whole review and for later updates.
   6. Never use a real person's password.
6. **Write one description** and reuse it. My draft:

   > Short: A music player for your own server: Jellyfin, Emby, Navidrome, Plex.
   >
   > Long: Encore plays the music you already own, from your own server (Jellyfin, Emby, Navidrome and other OpenSubsonic servers, or Plex) or from folders on your phone. Word-by-word lyrics, profiles for each person, mixes learned on your own devices, handoff between devices and a year-end recap. No ads, no analytics, no account with us. Encore does not provide any music: you need your own files or your own server. Encore is free and open source (MPL-2.0); source code: `<link to the repository>`. Encore is not affiliated with Jellyfin, Emby, Navidrome or Plex.

   Remove features a given app does not have (the TV, web and Roku apps support fewer servers and features). Jellyfin allows saying your app works with Jellyfin, but not using "Jellyfin" as the app's name or using its logo [2].
7. **Keep your keys safe.** A signing key is a secret file that proves an update comes from you. For every key: store the file and its password in a password manager, keep a second copy on a USB stick kept somewhere else, never put it in the repository, never send it by chat or email.

## Licence notes for every store

- MPL-2.0 lets you give out built apps, as long as people are told how to get the source code (LICENSE, section 3.2). Put the repository link in every store description.
- The companion server (AGPL-3.0) is not uploaded to any store in these guides.
- The Android apps include Google's closed-source Cast and Wear libraries (`android/THIRD_PARTY_LICENSES.md`). Fine for Google Play; not allowed on F-Droid, which gets the `foss` build without them ([fdroid.md](fdroid.md)).
- `flutter/THIRD_PARTY_LICENSES.md` says the licence texts of the desktop app's indirect packages have not been read one by one. Do that before publishing.
- Full agreements of the Roku, Samsung, LG and Amazon stores were not read, so whether any term clashes with open-source licences is **not confirmed**. Read each agreement when you sign up, looking for words about "open source", "copyleft" or "public software".

## Pages that refused automated reading

`developer.roku.com` answered "403 Forbidden" to an automated read, and several other pages came back empty. Nothing was done to get around this. Facts from them are marked (excerpt).

## Sources

1. Google, User Data policy: https://support.google.com/googleplay/android-developer/answer/10144311
2. Jellyfin, branding: https://jellyfin.org/docs/general/contributing/branding
