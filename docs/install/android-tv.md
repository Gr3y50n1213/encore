# Encore TV: Android TV, Google TV and Android projectors

You need Android 9 or later. **Encore TV** is a separate app made for a TV remote. TVs don't open downloaded app files as easily as phones, and menu names differ between makers.

## Install with a USB stick

1. On a computer, download `encore-tv-<version>.apk` from the [Releases page](https://github.com/Gr3y50n1213/encore/releases/latest) (under **Assets**) and copy it to a USB stick.
2. Plug the stick into the TV and open the file with a file manager app. If the TV has none, install one from its app store.
3. When asked, allow that file manager to install unknown apps, then choose **Install**.
4. Open **Encore TV** from the TV's apps.
5. Sign in to your music server.

## Or install from a computer (adb)

For people comfortable with a command line. `adb` is part of Google's free [Android platform tools](https://developer.android.com/tools/releases/platform-tools).

1. On the TV, open **Settings**, **About**, and press OK on **Build** (or "Android TV OS build") seven times to turn on developer options.
2. In **Developer options**, turn on USB debugging or network debugging. Note the TV's IP address.
3. On the computer, run `adb connect <TV address>:5555` and accept the prompt on the TV. (Some TVs use wireless debugging with a pairing code: `adb pair`, then `adb connect`.)
4. Run `adb install -r encore-tv-<version>.apk`.
5. Turn debugging off again.

## Update

Install the newer file the same way, over the old one. Coming from 1.0.0, read [Upgrading](upgrading.md).

## To send music to this TV from your phone

Connect the TV and the phone to the same [companion server](../server/INSTALL.md); the TV then appears in the phone's **Play on**.
