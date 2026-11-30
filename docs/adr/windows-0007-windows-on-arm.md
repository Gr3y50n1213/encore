# ADR windows-0007: A native app for Windows on ARM

Date: 30 November 2026
Status: accepted

## Context
The x64 app already runs on Windows 11 on ARM under emulation. The owner asked for a native version. Flutter lists Windows on Arm64 as [supported](https://docs.flutter.dev/reference/supported-platforms) (checked for Flutter 3.50), and GitHub gives public repositories a hosted [Windows ARM runner](https://docs.github.com/en/actions/reference/runners/github-hosted-runners), `windows-11-arm`.

Flutter builds for the processor of the Dart SDK that runs it; it does not cross-compile Windows apps. Its [release archives](https://storage.googleapis.com/flutter_infra_release/releases/releases_windows.json) for Windows are all x64.

## Decision

- **Built on `windows-11-arm`**, in the same jobs as x64: `flutter.yml` analyzes, tests, builds, runs the app against the replay and companion servers, checks the remembered window, then packages, installs, updates and uninstalls. `release.yml` adds the arm64 files to the release and to `SHA256SUMS`.
- **Flutter on ARM** is its repository at the pinned release's commit (the same revision as the x64 archive), with `FLUTTER_HOST_ARCH=arm64`. It fetches its arm64 Dart SDK and engine itself from Google's storage.
- **The core** is built by the arm64 Rust toolchain for `aarch64-pc-windows-msvc`; `ring` needs the runner's clang.
- **Packaging checks every `.exe` and `.dll`** in the build: its PE header must name the package's processor.
- **Two installers** from one script (`encore.iss`, `/DArch`). The arm64 one is allowed only on Windows on ARM. The x64 one stays allowed there too (Inno Setup's `x64compatible`): it works under emulation, and refusing it would strand someone who has it. Both share the AppId, so either installs over the other and the data stays.

## Consequences
- A new Flutter version means changing the version, both archive checksums, and the revision in `desktop-setup` (twice for the version: the Linux and x64 archive names, and the ARM clone's tag).
- The ARM Dart SDK and engine are not checked against a checksum of ours, only the Flutter commit that names them.
- Nothing has been tried on a real ARM computer: sound output, media keys and controls, Windows Credential Manager with a real sign-in, graphics, sleep and battery.
