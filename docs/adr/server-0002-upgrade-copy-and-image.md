# ADR server-0002: A copy before every upgrade, and what the image carries

Date: 30 November 2026
Status: accepted (finish run)

## Context
A newer server upgrades its database as it starts, and an older one then refuses it. Going back needed a backup the owner had remembered to make. The server can serve the web player (ADR web-0001), but the Docker image didn't hold it. Neither the server's downloads nor its image carried the licence texts of the libraries built into them.

## Decision
- **Copy first.** Before upgrading an existing database the server copies it (SQLite's online backup) to `encore-server.before-upgrade-v<old version>.sqlite` beside it, under a temporary name until it is whole. No copy, no upgrade: the server stops with the reason. Once the upgrade succeeds, copies from earlier ones are removed, so one is kept. Any command that opens the database (`backup`, `devices`) upgrades it, and so copies it too.
- **The image carries the web player** at `/usr/share/encore/web`, built in the image's own build stages (the same steps as `web-build.yml`). Serving it stays off unless `ENCORE_WEB_DIR` is set, as ADR web-0001 decided.
- **Licence texts.** `tools/desktop/rust_licences.py`, made for the desktop app, also writes `THIRD_PARTY_LICENSES.txt` for the server: into the image (`/usr/share/doc/encore-server/`, with the server's licence) for the image's own target, and into each release download. A crate with no licence text fails the build.

## Consequences
- The copy holds whatever was in the database, including history cleared later; INSTALL.md says so.
- An upgrade needs free space for one copy.
- The image build now needs Node and Python base images, and `web/` and parts of `android/app/src/main/res/` in its context. A change that breaks the web build breaks the image too.
