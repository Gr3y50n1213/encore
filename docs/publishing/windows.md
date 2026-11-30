# Publishing Encore for Windows: Microsoft Store and winget

Facts read on **30 November 2026**. Read [README.md](README.md) first.

**Words.** *Code signing*: stamping a program with a certificate so Windows knows who made it. *Certificate Authority*: a company Windows trusts to issue certificates. *MSIX*: Microsoft's newer app package format. *Installer (.exe)*: the setup program Encore already makes. *winget*: Windows' command-line app installer. *SmartScreen*: the "Windows protected your PC" warning.

What Encore makes today (`release.yml`, `tools/desktop/package_windows.ps1`): `encore-desktop-<version>-windows-x64-setup.exe` (Inno Setup, installs for one user without administrator rights) and a `.zip`. Neither is signed.

# Part A: Microsoft Store

## 1. Choose a route

| | MSIX package (my advice) | The existing `.exe` installer |
| --- | --- | --- |
| Signing cost | Free: Microsoft signs it [1][2] | You must sign the installer **and every program file inside** with a certificate from a trusted authority [3] |
| Work in Encore | Add MSIX packaging to the build (none exists in `flutter/windows/`) and test it | Add signing to `package_windows.ps1`; make sure silent install works |
| Hosting | Microsoft | You give a permanent, versioned `https` download link whose file never changes [3] |

Certificate prices from Microsoft [1]: Azure Artifact Signing about US$9.99 a month, for individuals **only in the USA and Canada** (organisations also EU and UK); an "OV" certificate US$150 to 300 a year, with the key on a hardware token or cloud key service; "EV" US$400+, no longer worth it for warnings. Microsoft's comparison table marks Azure and OV as not "Store eligible" while its installer page asks only for a trusted-authority certificate: ask support before buying for the Store. **SignPath Foundation** signs qualifying open-source projects for free; it requires an open-source licence, no proprietary parts, builds made from source and a signing policy on the project page (excerpt) [4]. Encore includes Microsoft's runtime files; whether SignPath accepts that is **not confirmed**.

## 2. Account [5]

1. Start at https://storedeveloper.microsoft.com (only this entrance is free).
2. Click **Get started for free** and choose **Individual developer** (for a hobby project) or Company. You cannot switch from individual to company later.
3. Sign in with a personal Microsoft account.
4. Verify identity: photo of a government ID plus a selfie, taken on a phone.
5. Finish the profile and open Partner Center (the management website). No registration fee.

## 3. Reserve the name

In Partner Center create a new app and reserve "Encore" or your final name [6]. If it is taken, choose another and change `brand.rs`.

## 4. Prepare [6][7][8]

| Item | Requirement |
| --- | --- |
| Privacy policy link | Required if the app sends personal information; Encore sends account and listening data to the user's servers, so give it (policy 10.5.1) |
| Description | up to 10,000 characters (installer route form) |
| Screenshots | at least 1, up to 10; PNG; **1366x768 or larger**; up to 50 MB. Four or more recommended. CI makes pictures (`encore-desktop-screenshots-windows`): check their size |
| Store logos | 1:1 box art (1080x1080 or 2160x2160) listed as required on the installer route; 300x300 app tile recommended |
| Licence terms | paste or link MPL-2.0 (`LICENSE`) |
| Copyright field | "Copyright the Encore authors. MPL-2.0." |
| Age rating | answer the questionnaire |
| Notes for certification | up to 2,000 characters; give a **working demo account** (policy 10.3.1) and the server must be running (10.3.2) |

Draft notes: "Encore plays the user's own music from their own server; it offers no content. Demo server `<https address>`, user `<name>`, password `<password>`. Enter the address on the first screen and sign in. The app has no purchases, ads or analytics. Source: `<repository link>`."

Other policy points: names, logos and pictures must be yours or licensed (11.2); the listing must describe the app truthfully (10.1) [8].

## 5. Submit [6][9]

1. **Pricing and availability**: Free, choose countries.
2. **Properties**: category Music; privacy link; support contact.
3. **Age ratings**.
4. **Packages**: MSIX route: upload the `.msix`. Installer route: paste the versioned link, choose x64, type EXE, and enter the silent install setting. For Inno Setup the usual one is `/VERYSILENT /SUPPRESSMSGBOXES /NORESTART` (the build script uses these on Inno's own setup; test on Encore's installer).
5. **Store listings**: text and pictures.
6. Add certification notes, then **Submit**.
7. Review usually takes up to three business days; the listing appears soon after [9].
8. If it fails, read the certification report, fix, submit again.

Before submitting an MSIX, run the **Windows App Certification Kit** on it [9].

Likely rejections: reviewer cannot sign in; unsigned or changed installer; installer shows windows during silent install; crashes.

## 6. Updates

MSIX: upload a higher version. Installer: new signed file at a **new** link, updated in Partner Center [3].

# Part B: winget

winget lists apps through public text files ("manifests") in Microsoft's GitHub project `microsoft/winget-pkgs`. Free; you need only a GitHub account [10].

1. Publish the GitHub release. Use the direct file link of the `-setup.exe` and its SHA-256 (from the release's `SHA256SUMS`). The link must come from the publisher's own release place and must not change afterwards [10].
2. Choose a permanent identifier, `Publisher.AppName`.
3. Write the manifest files following Microsoft's manifest page [11]: installer type `inno`, architecture x64, installed per user. Include licence `MPL-2.0`, description and the privacy link.
4. Check it: `winget validate <folder>` [10].
5. Test it in Windows Sandbox with the `SandboxTest.ps1` script from the project [10]. (Windows Home has no Sandbox; ask your developer.)
6. Fork the project on GitHub, add the files under `manifests/<first letter>/<publisher>/<app>/<version>/`, and open a pull request (a request to add them), one app version per request [10].
7. Automatic checks install, scan for viruses and uninstall; then a moderator reviews. If asked to fix something, answer within 10 days or it closes [10].
8. For each new version, send a new request.

Requirements: silent install; clean install and uninstall with and without administrator rights; passes virus scans [10]. Signing is not listed as required, but unsigned files may be flagged (my judgement). Review time **not confirmed**.

**Licences:** no conflict identified for MPL-2.0 in what was read. Keep `LICENSE` and the third-party licence files inside the package (the build does).

## Sources (read 30 November 2026)

1. Code signing options: https://learn.microsoft.com/en-us/windows/apps/package-and-deploy/code-signing-options
2. MSIX certification (signing): https://learn.microsoft.com/en-us/windows/apps/publish/publish-your-app/msix/app-certification-process
3. MSI/EXE package requirements: https://learn.microsoft.com/en-us/windows/apps/publish/publish-your-app/msi/app-package-requirements
4. SignPath Foundation conditions (excerpt): https://signpath.org/terms.html
5. Open a developer account: https://learn.microsoft.com/en-us/windows/apps/publish/partner-center/open-a-developer-account
6. Create an MSI/EXE submission: https://learn.microsoft.com/en-us/windows/apps/publish/publish-your-app/msi/create-app-submission
7. Screenshots and images: https://learn.microsoft.com/en-us/windows/apps/publish/publish-your-app/msix/screenshots-and-images
8. Microsoft Store Policies 7.20: https://learn.microsoft.com/en-us/windows/apps/publish/store-policies
9. Same as 2
10. Submit to the winget repository: https://learn.microsoft.com/en-us/windows/package-manager/package/repository
11. Manifest format: https://learn.microsoft.com/en-us/windows/package-manager/package/manifest (not opened for this guide)
