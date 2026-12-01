# Contributing

Bug reports, ideas, tests on hardware nobody here has, and code are all useful. Be polite and assume good intent.

## Without writing code

- [Open an issue](https://github.com/Gr3y50n1213/encore/issues/new/choose) (needs a free GitHub account) and pick a form. Search the open issues first.
- Reports from real hardware help most: LG and Samsung TVs, Pebble, Google Cast, Wear OS watches and Linux have little or no real-world testing.
- **Issues are public.** Remove tokens, passwords, server addresses, names and personal details from text, logs and screenshots. A stream address can contain a key (`ApiKey`).
- A security problem goes to [SECURITY.md](SECURITY.md), never to an issue.

## Layout

| Path | What it holds |
| --- | --- |
| `core/` | The shared Rust core and its bindings |
| `server/` | The companion server (Rust, AGPL-3.0) |
| `android/` | The phone, tablet and TV app, and the Wear OS app (Kotlin) |
| `flutter/` | The Windows and Linux app |
| `web/` | The web, LG webOS and Samsung Tizen player (TypeScript) |
| `roku/` | The Roku channel (BrightScript) |
| `pebble/` | The Pebble watchapp (C) |
| `tools/` | CI checks, code generation, fixtures and test tools |
| `design/` | Design tokens and wireframe boards |
| `docs/` | Plans, decision records, API contracts and guides ([index](docs/README.md)) |
| `.github/` | CI workflows, issue and pull request templates |

There is no `apple/` folder yet.

## Making a change

A "fork" is your own copy of the repository on GitHub; a "pull request" asks for your changes to be taken in.

1. For anything large, or any new library or outside service, open an issue first. New dependencies need approval.
2. Fork, make a branch, and change one thing at a time.
3. Run the checks below.
4. Open a pull request against `main` and fill in the template.

## Building and testing

GitHub Actions builds and tests the project, so you don't need every toolchain. The test workflows run on pull requests and on `main` when their part of the repository changes (GitHub may hold a first-time contributor's runs until the maintainer approves them):

| Workflow | Covers |
| --- | --- |
| `core.yml` | Core and server: every target, tests, licence and privacy checks |
| `android.yml` | Android phone, TV and Wear OS |
| `flutter.yml` | Windows and Linux |
| `web.yml` | Web, webOS and Tizen |
| `roku.yml` | Roku |
| `pebble.yml` | Pebble |
| `recap.yml` | The recap engine |
| `release.yml` | Builds a draft release when a `v*` tag is pushed (maintainer) |

Locally, with the toolchain for that part:

- Core and server: `make check-core` (Rust stable: format, clippy, tests). Server image: `docker build -f server/Dockerfile .`
- Android: `make check-android`. Windows and Linux: `make check-flutter`. (Plain `make check` also asks for the Apple track, which has no folder yet, so it fails.)
- Web: in `web/`, `npm test` and `npm run build` ([more](web/README.md#build-and-test)).
- Roku: `python3 -I -B tools/ci/check_roku.py roku`
- Pebble: [pebble/README.md](pebble/README.md#build-it)

Each app builds the core for its own targets ([CORE-API.md](docs/core/CORE-API.md), "How every platform gets the core").

## Before every commit

```
python3 -I -B tools/ci/check_public.py
```

It must exit with 0. Then go through the [public repository checklist](docs/PUBLIC-REPO-CHECKLIST.md). In short:

- No personal details, credentials, keys, real addresses, real listening history, or other people's art, audio or lyrics.
- Commit with your GitHub `noreply` email address.
- Don't claim a test that didn't run. Say what is untried.

## Rules

- Privacy first: no telemetry, analytics or crash reporting, and no new connection to anything but the user's own servers and devices without approval.
- A decision that is hard to undo gets a record in `docs/adr/` (start from `0000-template.md`).
- The apps built on the core use it through [CORE-API.md](docs/core/CORE-API.md). Missing something from another part? See [requests](docs/requests/README.md).
- Released database migrations are never edited; add a new one.
- Take design values from `design/tokens.json`.
- GitHub Actions are pinned to a commit SHA, with the fewest permissions needed.

## Licence

A change is under the licence of the part you change: MPL-2.0 ([LICENSE](LICENSE)), or AGPL-3.0 in `server/` ([server/LICENSE](server/LICENSE)).
