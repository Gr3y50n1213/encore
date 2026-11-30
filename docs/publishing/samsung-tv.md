# Publishing Encore for Samsung TVs (Tizen, TV Seller Office)

Facts read on **30 November 2026**. Read [README.md](README.md) first. Tizen is the system on Samsung TVs. **Seller Office** is Samsung's website for TV apps.

## Know this first

- A new account is a **Public Seller** and can publish **only in the United States** [1][2].
- Other countries need **Partner Seller** status: an offline contract with Samsung headquarters or a local subsidiary, then approval by a Samsung Content Manager [1][2].
- Encore for TV browsers has **never been tried on a real TV** (`web/README.md`). Do that first.

## 1. Changes needed in Encore

| # | Change | Where | Why |
| --- | --- | --- | --- |
| 1 | Replace the placeholder web address `http://encore.example/tv` | `web/packaging/tizen/config.xml` | Placeholder |
| 2 | Decide the Tizen ID and package ID (`EncoreMsc1`). Better to let Samsung's tool generate them. After publishing they must stay the same | same file | IDs must be unique and updates keep them [3] |
| 3 | The `name` must equal the title typed in Seller Office | same file, from `brand.rs` | Otherwise the automatic pre-test fails [3][4] |
| 4 | Make the store icons and background (sizes below) | new files; `tools/web/icons.py` makes only a 512x423 icon | [4] |
| 5 | A privacy policy page reachable from the TV or by link | `PRIVACY.md` | Required if personal data is collected [4]; the app stores the sign-in on the TV |
| 6 | Test the remote: Back, exit, and media keys on real TVs. Samsung's own key rules were **not read** | `web/src/` | Not confirmed |
| 7 | Consider a built-in demo mode, so a review does not depend on your server (my advice) | `web/src/` | |

## 2. Account

1. Make a Samsung Account used only for publishing. Its name and ID cannot be changed in Seller Office [1].
2. Sign in at https://seller.samsungapps.com/tv, enter email, country and time zone, accept the terms, click **Confirm** [1].
3. Fill in seller information. Samsung's terms mention that some laws require it to be registered (excerpt) [5]. Fees: none were mentioned; **not confirmed**. Identity checks: **not confirmed**.
4. Read the terms for open-source and licence clauses (**not read** for this guide).

## 3. Certificates (your signing keys)

A **certificate profile** is two certificates [6]:

- **Author certificate**: proves the app is yours. Every update must use the same one, or the store may treat it as a different app.
- **Distributor certificate**: says which TVs may install a test build (by the TV's ID number, the DUID). The store replaces it with its own (excerpt) [7].

Steps:
1. Install Tizen Studio with the TV extensions and Samsung's Certificate Extension.
2. **Tools > Certificate Manager > + > Samsung > TV**, name the profile [6].
3. Create a new author certificate, sign in with the Samsung account, choose a backup folder [6].
4. Create the distributor certificate; add your TV's DUID (on the TV: **Menu > Support > Contact Samsung > Unique Device ID**) [6].
5. **Back up** the `author.p12` file and password in two places. Never put it in the repository. Check its expiry date; renewal rules were **not confirmed**.

## 4. Make the upload file

The `.wgt` on GitHub (`encore-tizen-<version>-ci-signed.wgt`) is signed with a throwaway certificate and **cannot be submitted**. Re-sign it (from `web/README.md`):

1. Download it and unpack it into a folder (it is a zip file).
2. Delete `author-signature.xml` and `signature1.xml` from the folder.
3. Run `tizen package -t wgt -s <your profile name> -- <folder>`.
4. Test on your TV: turn on Developer mode (Apps, type 1 2 3 4 5), then `tizen install -n Encore.wgt -t <TV name>`.
5. The package must contain `config.xml`, `author-signature.xml` and `signature1.xml` [3].

## 5. Prepare these [3][4]

| Item | Requirement |
| --- | --- |
| Icon 1 | 1920x1080: a transparent 32-bit PNG logo and a separate JPG or 24-bit PNG background, each up to 300 KB |
| Icon 2 | 512x423 PNG, up to 300 KB |
| Background image | 1920x1080 JPG, up to 2 MB; the left 40% is darkened, keep text to the right |
| Screenshots | exactly 4, 1920x1080 JPG, up to 500 KB each (the launch checklist also allows 1280x720) |
| Title and description | per language, description up to 4,000 characters, at least 3 search tags separated by commas. Remove languages you don't fill in |
| UI description file | Samsung's template explaining screens and how to use them, for the testers. Its detailed rules were **not read** |
| Test accounts | at least one per TV model group you request; if your servers block countries, allow Samsung's testers |
| Contact email | for user questions |
| Age rating | choose honestly; some countries need extra certificates |
| Privacy policy link | see above |

CI makes TV-shaped pictures with invented data (`web.yml`, artifact `encore-web-pictures`); the Tizen ones are 1280x720.

**Notes for testers (my draft):** "Encore plays music from the user's own Jellyfin or Emby server; it provides no content. Test server: `<https address>`, user `<name>`, password `<password>`. On the first screen type the address, choose password sign-in. Back goes back; on Home, press Back twice to leave."

## 6. Submit [8]

1. In Seller Office open **Applications**, create an app.
2. Upload the `.wgt` under **App Package**. An automatic pre-test lists problems.
3. Fill in images, titles, descriptions, service information, countries (US only as a Public Seller), TV model groups, test accounts and the UI description.
4. Optional: run a beta test.
5. **Applications > Distribute**: request release.
6. Samsung reviews and runs verification tests. Review time is **not stated** [8].
7. If rejected, fix the listed defects and submit again; ask through **1:1 Q&A** [8].

Likely rejection reasons (my judgement): testers cannot reach or sign in to the server, title mismatch, remote-key behaviour, crashes on older TV models (`config.xml` asks for Tizen 3.0 and later; test old models).

## 7. Updates

Raise the version (format x.y.z, always higher), keep the same Tizen ID and **the same author certificate**, upload, update information, request release again [3][8].

## Sources (read 30 November 2026)

1. Becoming Seller Office members: https://developer.samsung.com/tv-seller-office/guides/membership/becoming-seller-office-member.html
2. Becoming partners: https://developer.samsung.com/tv-seller-office/guides/membership/becoming-partner.html
3. Launch checklist: https://developer.samsung.com/tv-seller-office/checklists-for-distribution/launch-checklist.html
4. Entering application information: https://developer.samsung.com/tv-seller-office/guides/applications/entering-application-information.html
5. Seller Office terms (excerpt): https://seller.samsungapps.com/tv/portal/terms
6. Creating certificates: https://developer.samsung.com/smarttv/develop/getting-started/setting-up-sdk/creating-certificates.html
7. Creating certificate (excerpt): https://developer.samsung.com/tizen/certificate-signing/creating-certificate.html
8. Publication process: https://developer.samsung.com/tv-seller-office/application-publication-process.html
