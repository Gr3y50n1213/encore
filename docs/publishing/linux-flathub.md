# Publishing Encore on Flathub (Linux)

Facts read on **30 November 2026**. Read [README.md](README.md) first. **Flathub** is the main app store for Linux. A **Flatpak** is its app format. The **manifest** is the recipe file saying how Flathub builds the app. **MetaInfo** is the file holding the store description.

## Read this first: AI rules [1]

Flathub's current rules say:

- "Submitters must disclose any AI-generated code, documentation, packaging, or other material" that they know or reasonably believe is in the app or its Flathub packaging, saying which parts and roughly how much.
- "Flathub manifests must not contain AI-generated or AI-assisted content." Disclosing it does not help.
- Reviewers may reject a submission because of how much was generated; disclosure does not mean acceptance.
- "AI tools or agents must not open or automate Flathub submission pull requests", nor write their commit messages, descriptions or replies.
- Hidden or misrepresented use can lead to rejection, and repeats to a permanent ban.

**What this means for Encore:** much of this repository was written with AI help (the commit history says so). You must disclose that, and Flathub **may refuse the app**. The manifest, the pull request and every reply must be written by a human, without AI. This guide was also written with AI, so **do not copy any of its words** into the submission, the manifest or the MetaInfo. It gives no template on purpose. Do not ask an AI tool to write or fix the manifest.

My advice: before doing the work, ask Flathub's maintainers (in your own words) whether an app with this history can be accepted.

If refused, keep offering the AppImage and `.tar.gz` from GitHub releases, which already exist.

## 1. Requirements and the changes they need [1]

| Requirement | State of Encore |
| --- | --- |
| App ID in reverse web-address form, 3 to 5 parts, on a domain you control that answers over `https` | The code uses the ID in `flutter/linux/CMakeLists.txt` (`APPLICATION_ID`). The project's notes say nothing is hosted on that domain: set up a small `https` site. Or switch to an `io.github.<account>.<app>` ID before submitting |
| Name and icon distinct, no trademark clash | Name not yet checked (README). Icons up to 512x512 PNG exist in `flutter/linux/packaging/icons/` (SVG preferred; at least 256) |
| Desktop file | Exists: `flutter/linux/packaging/encore.desktop`. Its name and icon must match the app ID in the Flatpak (check the linter) |
| MetaInfo file that passes validation, ID matching exactly | **Missing.** Write it yourself; include licence MPL-2.0, description, screenshots, links, release notes, content rating |
| Built entirely from source, **no network during the build**, all sources listed; no ready-made binaries | **Large job.** The build today downloads Rust crates, Dart packages and the Flutter kit (`.github/actions/desktop-setup`). All must become listed sources. The sound model `core/encore-analysis/model/yamnet-v1.bin` is a data file; keep its `NOTICE` |
| Licence files installed under `share/licenses/<app ID>` | Add `LICENSE` and both third-party licence files |
| Only the permissions really needed; use system "portals" (safe dialogs) where they exist | The app needs: network, sound output, a window, the password keyring, and media controls. Request nothing else and explain each |
| Stable releases only | Submit a released version |

## 2. Account

A GitHub account with two-factor login. No fee was mentioned. No identity document was mentioned (**not confirmed**).

## 3. Signing

Flathub builds and signs the app itself; you hold no signing key (**not confirmed** on the pages read). Protect your GitHub account and your domain: whoever controls them controls the listing.

## 4. Test, then submit [2]

1. Write the manifest and MetaInfo yourself, using Flathub's documentation.
2. Build and run with `org.flatpak.Builder`; run Flathub's linter; test sign-in, playback, media keys and saving the password.
3. Fork `flathub/flathub` on GitHub with "Copy the master branch only" **unticked**; start from the `new-pr` branch.
4. Add your files, commit, push.
5. Open a pull request **to `new-pr`** (not `master`), titled "Add <app ID>". Explain the permissions and give the AI disclosure.
6. Volunteers review when they can (no promised time). Answer yourself. Comment `bot, build` to start a test build once comments are solved.
7. If approved, accept the invitation to the new app repository within one week.

What to give reviewers: a demo server (README step 5) with sign-in details; the app has no built-in demo library that was found.

## 5. After approval

1. **Verify** the listing: in the Flathub Developer Portal open **Verification**, take the token, and place it at `https://<your domain>/.well-known/org.flathub.VerifiedApps.txt`, or add the DNS record it describes [3].
2. Updates: change the version in the app's Flathub repository (by hand, without AI), let it build, merge.

Common refusal reasons: AI rules; network use during build; too many permissions; invalid MetaInfo; name or ID problems.

## Licence notes

Flathub needs a licence that allows redistribution, declared in MetaInfo [1]: MPL-2.0 does. ALSA (a sound library, LGPL) comes from the system. The AppImage-only parts are not used here. `flutter/THIRD_PARTY_LICENSES.md` says indirect packages' licences were not read: do that.

## Sources (read 30 November 2026)

1. Requirements, including the generative AI policy: https://docs.flathub.org/docs/for-app-authors/requirements
2. Submission: https://docs.flathub.org/docs/for-app-authors/submission
3. Verification: https://docs.flathub.org/docs/for-app-authors/verification
