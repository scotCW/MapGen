# Build environment for the Linux packages (.deb, .rpm, AppImage, Flatpak).
# Used by scripts/build-linux-docker.sh; see BUILDING.md → Linux Packages.
#
# Ubuntu 22.04 is deliberate: the binary's glibc floor is set by the build
# host, and 22.04 is the oldest release with webkit2gtk-4.1 (Tauri v2).
#
# Every download is pinned to an exact version and checked against a SHA-256,
# and the base image is pinned by digest, so a compromised or moved upstream
# release fails the build instead of ending up in the packages. To update one,
# change the version and its checksum together.
FROM ubuntu:22.04@sha256:b000e69a50ff940390233025e7a337fb8469b509e2334fa4d018ac30f3e18cdb

ENV DEBIAN_FRONTEND=noninteractive
RUN apt-get update && apt-get install -y --no-install-recommends \
      libwebkit2gtk-4.1-dev libgtk-3-dev libayatana-appindicator3-dev librsvg2-dev \
      build-essential curl wget file ca-certificates git xz-utils \
      libssl-dev libxdo-dev patchelf rpm \
      flatpak flatpak-builder \
    && rm -rf /var/lib/apt/lists/*

# Node 22 (Vite 8 needs >= 20.19) and Yarn 1. Checksum from
# https://nodejs.org/dist/v$NODE_VERSION/SHASUMS256.txt
ARG NODE_VERSION=22.20.0
ARG NODE_SHA256=00bbd05e306ea68b6e13e17360d0e2f680b493ef95f2fea1c4296ff7437530bc
RUN curl -fsSLo /tmp/node.tar.xz "https://nodejs.org/dist/v${NODE_VERSION}/node-v${NODE_VERSION}-linux-x64.tar.xz" \
    && echo "${NODE_SHA256}  /tmp/node.tar.xz" | sha256sum -c - \
    && tar -xJf /tmp/node.tar.xz -C /usr/local --strip-components=1 \
    && rm /tmp/node.tar.xz \
    && npm install -g yarn@1.22.22

# Rust: a pinned rustup-init (checksum from its .sha256 file) installing a
# pinned toolchain, rather than piping https://sh.rustup.rs into sh.
ARG RUSTUP_VERSION=1.29.3
ARG RUSTUP_SHA256=b1c8cb14e30889e7e2999e6b69e62d9e9b9ffc0f4df8180564d306d9680e6c55
ARG RUST_TOOLCHAIN=1.100.0
ENV RUSTUP_HOME=/usr/local/rustup CARGO_HOME=/usr/local/cargo PATH=/usr/local/cargo/bin:$PATH
RUN curl -fsSLo /tmp/rustup-init "https://static.rust-lang.org/rustup/archive/${RUSTUP_VERSION}/x86_64-unknown-linux-gnu/rustup-init" \
    && echo "${RUSTUP_SHA256}  /tmp/rustup-init" | sha256sum -c - \
    && chmod +x /tmp/rustup-init \
    && /tmp/rustup-init -y --no-modify-path --profile minimal --default-toolchain "${RUST_TOOLCHAIN}" \
    && rm /tmp/rustup-init

# The AppImage helpers Tauri's bundler would otherwise download unpinned. It
# skips a download when the file is already in its cache (~/.cache/tauri), so
# seed exactly the paths tauri-bundler 2.13 uses (see its
# bundle/linux/appimage/linuxdeploy.rs and gst_plugin.rs; the GTK and
# GStreamer linuxdeploy plugins are built into it). A Tauri upgrade can change these names: the build then
# fails in build-linux-docker.sh, which allows no unpinned file in the cache.
# The AppImage plugin's ELF magic (bytes 8-10) is zeroed: x86_64 emulation
# (Rosetta/QEMU binfmt) rejects AppImages with "Exec format error" otherwise.
# (Tauri zeroes linuxdeploy's own copy itself.)
RUN set -eux; c=/root/.cache/tauri; \
    fetch() { mkdir -p "$(dirname "$c/$1")"; curl -fsSLo "$c/$1" "$2"; \
              echo "$3  $c/$1" | sha256sum -c -; chmod 0770 "$c/$1"; }; \
    fetch AppRun-x86_64 \
      https://github.com/tauri-apps/binary-releases/releases/download/apprun-old/AppRun-x86_64 \
      f30140a43a0a59e46db21bdefdf749b9e9f2c6946e92afabbacf98b8ae73fb4f; \
    fetch linuxdeploy-07333c6-x86_64/linuxdeploy-07333c6-x86_64.AppImage \
      https://github.com/tauri-apps/binary-releases/releases/download/linuxdeploy-07333c6/linuxdeploy-x86_64.AppImage \
      36a2d7e274d12e1050d0e9ecfe11d339ed54720b2bec464c286d53f8b07f5c62; \
    fetch linuxdeploy-plugin-appimage-x86_64/linuxdeploy-plugin-appimage.AppImage \
      https://github.com/linuxdeploy/linuxdeploy-plugin-appimage/releases/download/1-alpha-20250213-1/linuxdeploy-plugin-appimage-x86_64.AppImage \
      992d502a248e14ab185448ddf6f6e7d25558cb84d4623c354c3af350c25fccb3; \
    fetch gstreamer-1.0/x86_64/libgsttauriasset.so \
      https://github.com/tauri-apps/tauri-gstreamer-plugin/releases/download/gst-plugin-tauri-v0.0.2/libgsttauriasset-x86_64.so \
      7e94585bd146e20022df4fee574f10967840bae9ded3b5099a13b182cdb0d2f8; \
    printf '\0\0\0' | dd of="$c/linuxdeploy-plugin-appimage-x86_64/linuxdeploy-plugin-appimage.AppImage" \
      bs=1 seek=8 count=3 conv=notrunc; \
    find "$c" -type f | sort | xargs sha256sum > /root/tauri-helpers.sha256

RUN flatpak remote-add --if-not-exists flathub https://flathub.org/repo/flathub.flatpakrepo
