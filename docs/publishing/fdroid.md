# Encore and F-Droid

Facts read on **4 December 2026**. There are two separate things:

| | The project's own source | The official F-Droid catalogue |
| --- | --- | --- |
| Who finds it | People you give the address to | Everyone who searches F-Droid |
| What it serves | The files from GitHub releases | A build F-Droid makes itself, without Google libraries |
| Chromecast and Wear OS watch | Yes | No |
| When | **Live since 4 December 2026** | Not before about 6 February 2027 |

## 1. The project's own source

Address: `https://gr3y50n1213.github.io/encore/fdroid/repo`. The page
`https://gr3y50n1213.github.io/encore/` has the button and the fingerprint.

`.github/workflows/fdroid-source.yml` publishes it when a release is published, or when run by
hand. It takes the phone and TV APKs of the two newest releases, checks their sums and
signature, and signs the index with the source's own key. It builds nothing.

**Set up on 4 December 2026 (needed again only if the repository moves):**

1. Two repository secrets: `ENCORE_FDROID_REPO_KEYSTORE_B64` (the keystore file, base64) and
   `ENCORE_FDROID_REPO_KEYSTORE_PASSWORD`. Key name inside the keystore: `encore-repo`.
2. GitHub Pages set to "GitHub Actions" (Settings > Pages), and, so that publishing a release
   can deploy, a `v*` tag rule on the `github-pages` environment (Settings > Environments).

**The key.** It signs the list of apps, not the apps. If it is lost or changed, everyone who
added the source has to remove it and add it again. Keep two copies off GitHub; never commit it.

The watch app is left out: it has the phone app's ID and a higher version code.

`fdroidserver` is installed from `fdroid-source/requirements.txt`, at exact versions with file
hashes (Ubuntu's own is too old for apps built with the newest Android).

## 2. The official catalogue

**Rules that matter** (Inclusion Policy):

- "The application should have been actively developed for at least 3 months in public, unless"
  it has proven users, the author already maintains F-Droid apps, or it is for an event. Encore
  became public on 6 November 2026.
- No Google Play services or other closed libraries. The `foss` build flavour is made for this
  ([ADR android-0021](../adr/android-0021-a-build-without-google.md)).
- No rule about software written with AI help was found. It was being discussed. Say plainly in
  the request that Encore was written with an AI assistant, and check the policy again first.
  (IzzyOnDroid, another catalogue, **rejects** such apps, so do not submit there.)

**Ready in the repository:** the `foss` flavour, checked by `make check-android`, and the store
text, icon and phone screenshots (owner approved) in `fastlane/metadata/android/en-US/`.

**Not tried yet:** the `foss` build is compiled by every check but has never been run on a
device or emulator. Before submitting, install it, sign in to a server over `https` (its
certificate check is compiled from the copied source) and play a song.

**Steps, in February:**

1. Check the policy pages again, and try the `foss` build on a device (see above).
2. Make a normal release, so a tag contains the `foss` flavour and the store text. Add
   `fastlane/metadata/android/en-US/changelogs/<versionCode>.txt` (500 characters at most).
3. Create a free account on gitlab.com and fork `fdroid/fdroiddata`.
4. Add `metadata/uk.gcartee.encore.yml`, starting from the draft below with the new version.
5. Open a merge request marked "New App". Its checks build the app; fix what they report.
   Review has no promised time.

**Signing, decide before the first submission.** By default F-Droid signs with its own key, so
someone with a GitHub copy must uninstall before installing F-Droid's. Reproducible builds let
F-Droid ship the project's signature instead; that needs a signed `foss` APK on each GitHub
release and more work. It cannot be changed later without everyone reinstalling.

**Likely questions from reviewers:**

- `core/encore-analysis/model/yamnet-v1.bin` is a ready-made model (YAMNet, Apache-2.0; see the
  `NOTICE` beside it and `tools/sound-spike/export_yamnet.py`, which converts it).
- Plex support signs in through plex.tv, which may earn a `NonFreeNet` label.
- `android/gradle/wrapper/gradle-wrapper.jar` and `settings.gradle.kts`'s extra Maven folder
  (not used by `foss`) are removed by the recipe.

## Draft recipe (never run)

This has **not** been tested on F-Droid's build server. Treat the merge request's checks as the
first real test.

```yaml
Categories:
  - Multimedia
License: MPL-2.0
AuthorName: Gr3y50n1213
SourceCode: https://github.com/Gr3y50n1213/encore
IssueTracker: https://github.com/Gr3y50n1213/encore/issues
Changelog: https://github.com/Gr3y50n1213/encore/blob/HEAD/CHANGELOG.md

AutoName: Encore

RepoType: git
Repo: https://github.com/Gr3y50n1213/encore.git

Builds:
  - versionName: X.Y.Z
    versionCode: XYZ00
    commit: vX.Y.Z
    subdir: android/app
    sudo:
      - apt-get update
      - apt-get install -y gcc libc6-dev rustup
    gradle:
      - foss
    prebuild:
      # The extra Maven folder serves only the phone and tv builds.
      - sed -i -e '/exclusiveContent {/,/^        }/d' ../settings.gradle.kts
      - rustup default stable
      - rustup target add aarch64-linux-android armv7-linux-androideabi x86_64-linux-android
        i686-linux-android
    scandelete:
      - flutter
      - pebble
      - roku
      - web
    ndk: r28c
```

Check before using it: how the build server wants Rust installed (look at a recent Rust app in
`fdroiddata`), that `cargo` is found by Gradle, and the Rust version to pin.
