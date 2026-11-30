# Encore on an Android phone or tablet

You need Android 9 or later. Menu names differ a little between phone makers.

## Install

1. On the phone, open the [Releases page](https://github.com/Gr3y50n1213/encore/releases/latest).
2. Under **Assets**, tap `encore-<version>.apk`. An APK is an Android app file.
3. Open the downloaded file (from the browser's download notice or your Files app).
4. Android may say your browser or Files app isn't allowed to install apps. Tap **Settings**, allow it for that one app, and go back.
5. Tap **Install**. Android or Play Protect may warn about an app from outside the Play Store. Continue only if you downloaded the file from the page above.
6. Open **Encore**.

You can turn the permission from step 4 off again afterwards.

## First run

1. Enter your music server's address and sign in. Plain `http://` works on your home network only. With no server, choose **Try a demo library**.
2. Optional: connect your [companion server](../server/INSTALL.md) under **Settings › Servers and sources › Companion server address**.

## Update

Download the newer APK and open it. It installs over the old one and keeps your data. Don't uninstall first: that erases the app's data on the phone. Coming from 1.0.0, read [Upgrading](upgrading.md).

## If it won't install

- "App not installed" can mean the file is older than the installed app, or the installed app was signed by someone else. Android refuses both.
- Check the file against `SHA256SUMS` ([how](../../README.md#download)).
