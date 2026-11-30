# Publishing Encore for LG TVs (webOS, LG Seller Lounge)

Facts read on **30 November 2026**. Read [README.md](README.md) first. webOS is the system on LG TVs. **Seller Lounge** is LG's website for submitting TV apps. The app file ends in `.ipk`.

Encore's LG app has **never been tried on a real TV** (`web/README.md`). Do that first, with LG's Developer Mode (steps in that file).

## 1. Changes needed in Encore

| # | Change | Where | Why |
| --- | --- | --- | --- |
| 1 | Add `"requiredACG": []` (the list of special TV features used; empty if none). Have a developer confirm none are used | `web/packaging/webos/appinfo.json` | Mandatory for webOS 27 and later; submission fails without it (excerpt) [1] |
| 2 | Decide the app `id` now. It **cannot change after publishing**. Allowed: lowercase letters, digits, minus, period; LG suggests ending `.app.<name>` | same file | [2] |
| 3 | `vendor` is shown to users; set it to your publisher name | same file | [2] |
| 4 | Make a 400x400 store icon | new file | Uploaded separately [2] |
| 5 | Magic Remote (pointer) support: every button usable with the on-screen cursor, with a visible highlight on everything selectable. Scrolling follows the wheel | `web/src/` (no hover handling was found: test) | Mandatory in LG's checklist [4] |
| 6 | Back on the first screen must go to the TV's Home on webOS 23 to 25 | `web/src/` (`web/README.md` says Back on Home leaves the app: test) | [4] |
| 7 | Play and Pause keys each toggle; show a loading sign | same | Recommended [4] |
| 8 | Review the security part of the checklist: saved sign-in values should be encrypted, and it flags names containing "password" or "token" | `web/src/media/server.ts`, `web/src/main.ts`, `web/src/companion/companion.ts` | [4]. `PRIVACY.md` says the sign-in is kept in the app's local storage; check what LG accepts |

## 2. Account

1. Go to https://seller.lgappstv.com and click **Sign Up** [5].
2. Choose **Individual seller** (your personal name appears as seller) or **Corporate seller** (a registered business) [5].
3. Accept the terms, fill in the form, verify your email [5].
4. Documents and fees: none mentioned on the pages read; **not confirmed**. The seller agreement was **not read**: check it for open-source terms.

## 3. Upload file and keys

- The file is `encore-webos-<version>.ipk` from a GitHub release (made by the `webos` job in `.github/workflows/web-build.yml` with LG's own packaging tool). The build uses no signing key. No LG signing key requirement was found (**not confirmed**).
- Protect the Seller Lounge account instead: strong password, kept in a password manager.
- Test the exact file: install it with `ares-install` (`web/README.md`).

## 4. Prepare

| Item | Requirement |
| --- | --- |
| Package | `.ipk`, with `id`, `title`, `type`, `main`, `icon`, `version` in `appinfo.json` [2] |
| Package icons | 80x80 and 130x130 PNG, for testing only [2] (made by `tools/web/icons.py`) |
| Store icon | 400x400 [2] |
| Screenshots | needed with the other images [6]; size and number **not confirmed**: follow the upload form. CI makes 1920x1080 pictures (`web.yml`, `encore-web-pictures`) |
| Descriptions | use the README draft; say a Jellyfin or Emby server is needed; limits **not confirmed** |
| Privacy policy | link to `PRIVACY.md` (whether LG requires it: **not confirmed**) |
| **UX scenario** | LG's template (from Seller Lounge) describing every screen and how to test it [6] |
| **Self checklist** | LG's current form, filled in with real test results. An old version or missing results means rejection [4][6] |
| Demo account | put the demo server address, user and password in the UX scenario (my advice; see README step 5) |

## 5. Submit

1. Test on a real TV and fill in the self checklist [4].
2. In Seller Lounge: **App Management > App Submission** (excerpt of an older LG document) [3].
3. Upload the `.ipk`, images, UX scenario and checklist; fill in countries, price (free), age rating and descriptions as asked.
4. Watch **App Management > App Submission Status** (same) [3].
5. LG runs a pre-test (your information), a function test and a content test. Failures come back with a list; fix and resubmit [6].
6. Review time: **not stated** [6].

Likely rejections: missing or old checklist; reviewer cannot sign in; pointer or Back behaviour; crashes on older TVs (CI tests old Chromium engines, but that is not a TV).

## 6. Updates

Every change needs a new approval [6]. The version must be new and higher; the same version cannot be uploaded twice [2]. Use the current checklist each time.

## Sources (read 30 November 2026)

1. ACG guide (excerpt): https://webostv.developer.lge.com/develop/guides/acg-guide
2. appinfo.json: https://webostv.developer.lge.com/develop/references/appinfo-json
3. Submitting an app, older NetCast-era document (excerpt): https://webostv.developer.lge.com/assets/netcast/NetCast-Submitting_App.pdf
4. App self checklist: https://webostv.developer.lge.com/distribute/app-self-checklist
5. Seller registration: https://seller.lgappstv.com/seller/guide/sellerRegistration.lge
6. App approval process: https://webostv.developer.lge.com/distribute/app-approval-process
