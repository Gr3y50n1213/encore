# syntax=docker/dockerfile:1.7
#
# The companion server image (plan section 5): one small container next to
# Jellyfin, for amd64 and arm64 (a PC, a NAS, a Raspberry Pi 5). Build from the
# repository root, because the server shares crates with the apps:
#
#   docker build -f server/Dockerfile -t encore-server .
#   docker buildx build -f server/Dockerfile --platform linux/amd64,linux/arm64 .
#
# The build runs on the builder's own CPU and cross-compiles for the other one, so
# an arm64 image doesn't need an hour of emulation. Settings are environment
# variables (server/compose.yaml shows them); data lives in the /data volume, and a
# backup is a copy of it or `encore-server backup /data/backup.sqlite`. The web player
# is in the image too, served only when ENCORE_WEB_DIR=/usr/share/encore/web.

ARG RUST_IMAGE=rust:1.99.1-slim-trixie
ARG RUNTIME_IMAGE=debian:trixie-slim
ARG NODE_IMAGE=node:22-trixie-slim
ARG PYTHON_IMAGE=python:3.13-slim-trixie

# The web player (web/), which the server serves when ENCORE_WEB_DIR names it. Built as
# web-build.yml builds it. Its files are the same on every CPU, so it is built once, on
# the builder's own. First the font weights and the icons ...
FROM --platform=$BUILDPLATFORM ${PYTHON_IMAGE} AS web-art
WORKDIR /src
COPY tools/web tools/web
COPY tools/roku/images.py tools/roku/images.py
COPY android/app/src/main/res android/app/src/main/res
RUN set -eux; \
    echo "fonttools==4.68.0 --hash=sha256:d76f8fdcb6936f5e1045a0c9dd721a4bf11112e60d1e243bfa1d39f06a8b3104" > /tmp/fonttools.txt; \
    pip install --quiet --no-cache-dir --require-hashes --only-binary=:all: --no-deps -r /tmp/fonttools.txt; \
    python -I -B tools/web/fonts.py; \
    python -I -B tools/web/icons.py

# ... then the player itself.
FROM --platform=$BUILDPLATFORM ${NODE_IMAGE} AS web
WORKDIR /src
COPY web/package.json web/package-lock.json web/
RUN cd web && npm ci --ignore-scripts --no-audit --no-fund
COPY web web
COPY design/tokens.json design/tokens.json
COPY LICENSE LICENSE
COPY android/app/src/main/res android/app/src/main/res
COPY android/app/src/main/assets/licenses android/app/src/main/assets/licenses
COPY --from=web-art /src/web/dist web/dist
RUN cd web && npm run build

FROM --platform=$BUILDPLATFORM ${RUST_IMAGE} AS build
ARG TARGETARCH
ARG BUILDARCH
RUN set -eux; \
    case "$TARGETARCH" in \
      amd64) t=x86_64-unknown-linux-gnu; cc=x86-64-linux-gnu ;; \
      arm64) t=aarch64-unknown-linux-gnu; cc=aarch64-linux-gnu ;; \
      *) echo "unsupported architecture: $TARGETARCH" >&2; exit 1 ;; \
    esac; \
    echo "$t" > /rust-target; \
    apt-get update; \
    if [ "$TARGETARCH" = "$BUILDARCH" ]; then \
      apt-get install -y --no-install-recommends gcc libc6-dev python3; \
    else \
      apt-get install -y --no-install-recommends "gcc-$cc" "libc6-dev-$TARGETARCH-cross" python3; \
      rustup target add "$t"; \
    fi; \
    rm -rf /var/lib/apt/lists/*
# Used only when cross-compiling (C code in SQLite and ring needs the target's compiler).
ENV CARGO_TARGET_AARCH64_UNKNOWN_LINUX_GNU_LINKER=aarch64-linux-gnu-gcc \
    CC_aarch64_unknown_linux_gnu=aarch64-linux-gnu-gcc \
    AR_aarch64_unknown_linux_gnu=aarch64-linux-gnu-ar \
    CARGO_TARGET_X86_64_UNKNOWN_LINUX_GNU_LINKER=x86_64-linux-gnu-gcc \
    CC_x86_64_unknown_linux_gnu=x86_64-linux-gnu-gcc \
    AR_x86_64_unknown_linux_gnu=x86_64-linux-gnu-ar

WORKDIR /src
COPY core core
COPY server server
COPY design/tokens.json design/tokens.json
COPY tools/desktop/rust_licences.py tools/desktop/rust_licences.py
RUN --mount=type=cache,target=/usr/local/cargo/registry \
    set -eux; \
    t="$(cat /rust-target)"; \
    if [ "$TARGETARCH" = "$BUILDARCH" ]; then \
      unset CARGO_TARGET_X86_64_UNKNOWN_LINUX_GNU_LINKER CC_x86_64_unknown_linux_gnu AR_x86_64_unknown_linux_gnu \
            CARGO_TARGET_AARCH64_UNKNOWN_LINUX_GNU_LINKER CC_aarch64_unknown_linux_gnu AR_aarch64_unknown_linux_gnu; \
    fi; \
    cargo build --release --locked --manifest-path server/Cargo.toml --target "$t"; \
    cp "server/target/$t/release/encore-server" /encore-server; \
    python3 -I -B tools/desktop/rust_licences.py server encore-server /THIRD_PARTY_LICENSES.txt "$t"

FROM ${RUNTIME_IMAGE}
# ca-certificates: the operating system's trust store, which the certificate check
# uses for an https Jellyfin.
RUN set -eux; \
    apt-get update; \
    apt-get install -y --no-install-recommends ca-certificates; \
    rm -rf /var/lib/apt/lists/*; \
    useradd --system --uid 10001 --home-dir /data --shell /usr/sbin/nologin encore; \
    mkdir -p /data; \
    chown encore /data
COPY --from=build /encore-server /usr/local/bin/encore-server
# The server's licence and those of the crates linked into it. The base image's own
# packages keep theirs in /usr/share/doc.
COPY server/LICENSE /usr/share/doc/encore-server/LICENSE
COPY --from=build /THIRD_PARTY_LICENSES.txt /usr/share/doc/encore-server/
# The web player, with its licences. Served only when ENCORE_WEB_DIR names this folder.
COPY --from=web /src/web/dist/web /usr/share/encore/web
USER encore
ENV ENCORE_SERVER_BIND=0.0.0.0:8097 \
    ENCORE_DATA_DIR=/data
VOLUME /data
EXPOSE 8097
EXPOSE 8097/udp
HEALTHCHECK --interval=30s --timeout=5s --start-period=10s CMD ["encore-server", "health"]
ENTRYPOINT ["encore-server"]
