# Encore on a Wear OS watch

For Wear OS 3 or later (for example Samsung Galaxy Watch 4 and later, or Pixel Watch). The watch is a remote for the music on your phone; it can also keep songs your phone has downloaded and play them to headphones without the phone.

**Tested on build servers only, not yet on a real watch.** Installing needs a computer and some patience, because the app is not in the watch's store. Menu names differ between watches.

1. Install the [phone app](android.md) first, **from the same release**. The two only talk to each other when both are signed with the same key, as the files of one release are.
2. On the computer, get Google's free [Android platform tools](https://developer.android.com/tools/releases/platform-tools) (they include `adb`) and download `encore-wear-<version>.apk` from the [Releases page](https://github.com/Gr3y50n1213/encore/releases/latest).
3. On the watch, open **Settings**, **About watch** (then **Software information** on Samsung), and tap **Software version** or **Build number** seven times.
4. In **Developer options**, turn on **ADB debugging** and **Wireless debugging** (or "Debug over Wi-Fi"). Put the watch on the same Wi-Fi as the computer.
5. Choose **Pair new device**. On the computer run `adb pair <address>:<pairing port>` and type the code.
6. Run `adb connect <address>:<port>` with the port shown on the Wireless debugging screen (it differs from the pairing port). Older watches skip step 5 and use port 5555.
7. Run `adb install -r encore-wear-<version>.apk`.
8. Turn debugging off on the watch.
9. Open Encore on the phone, then on the watch.

To update, repeat with the newer file.
