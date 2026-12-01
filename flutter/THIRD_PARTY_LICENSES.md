# Third-party licences: the Windows and Linux app

What `flutter/` adds to the core's list (`core/THIRD_PARTY_LICENSES.md`). Kept current with every dependency change. The app also shows Flutter's own licence page, which gathers the licence file of every package it ships.

| What | Used for | Licence |
| --- | --- | --- |
| Flutter and Dart SDK 3.50.1 | The app | BSD-3-Clause |
| flutter_riverpod 3.5.0 (with riverpod) | State | MIT |
| go_router 18.1.4 | Navigation | BSD-3-Clause |
| flutter_rust_bridge 2.13.0 | Calls into the core | MIT |
| Inter 4.1 (`assets/fonts/InterVariable.ttf`) | Type | SIL Open Font License 1.1 (`assets/licenses/Inter-OFL.txt`) |
| Material Icons (Flutter's own font) | Icons, until Material Symbols is bundled | Apache-2.0 |
| integration_test, flutter_test (Flutter SDK) | Tests only, not shipped | BSD-3-Clause |
| Inno Setup 6.7.4 (its setup and uninstall programs) | The Windows installer | Inno Setup licence |
| AppImage type2-runtime 20251108 (the start of the `.AppImage` file) | The AppImage | MIT; built with libfuse (LGPL-2.1), squashfuse, zlib and zstd (their own licences) |
| appimagetool 1.9.1 | Packs the AppImage, not shipped | MIT |
| YAMNet, a model by Google (`data/yamnet-v1.bin`, with its notice beside it) | Sound analysis | Apache-2.0 |

Stage D3 added no Dart package. What it added is in the core (`core/THIRD_PARTY_LICENSES.md`, "Added with sign in and play"): `zbus` and `secret-service` on Linux, the `windows` and `windows-sys` crates on Windows.

Stage D5 added no package: saved files go to the person's own Documents and Pictures folders without a file chooser, and the network check reads the computer's own interface list.

The licence texts of the Rust crates in the app's library are gathered at each build (`tools/desktop/rust_licences.py`) into `data/RUST_LICENSES.txt` inside the app, which the licence page shows. The Rust standard library is under MIT or Apache-2.0.

Packages these bring along are listed, with their versions, in `pubspec.lock`; their licence texts have not been read one by one.

The Windows build also carries Microsoft's Visual C++ runtime files, redistributed as Visual Studio's licence allows. The Linux build uses the system's GTK 3 and ALSA libraries and ships neither.
