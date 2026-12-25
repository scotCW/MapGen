#!/usr/bin/env bash
#
# Builds the macOS release of the Tauri app: a universal (arm64 + x86_64)
# app, signed with Developer ID, notarized, in a DMG.
#
#   ./scripts/build-release.sh              # signed + notarized DMG (the release)
#   ./scripts/build-release.sh --unsigned   # unsigned DMG (ad-hoc signed, still
#                                           # sandboxed) — what 0.0.6 ships
#
# Output: dist-macos/Hunting-Map-Generator-<version>-macos-universal.dmg
# Signing setup: see .env.signing.example and BUILDING.md.
set -euo pipefail

UNSIGNED=0
for arg in "$@"; do
  case "$arg" in
    --unsigned) UNSIGNED=1 ;;
    *) echo "unknown option: $arg" >&2; exit 2 ;;
  esac
done

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"
cd "$REPO_ROOT"

VERSION=$(sed -nE 's/^  "version": "([^"]+)".*/\1/p' src-tauri/tauri.conf.json | head -1)
# Release file names use the tag form: 0.0.5+1 -> 0.0.5.1
FILE_VERSION="${VERSION/+/.}"
OUT_DIR="$REPO_ROOT/dist-macos"
DMG="$OUT_DIR/Hunting-Map-Generator-$FILE_VERSION-macos-universal.dmg"
TARGET_DIR="$REPO_ROOT/src-tauri/target/universal-apple-darwin/release"

# rustc embeds the source path of every crate in the binary (panic and
# file!() messages) — for dependencies that's ~/.cargo/registry/..., which
# names the local account. Rewrite both the home directory and the repo root.
# rustc applies the last matching prefix, so the more specific one goes last.
# (Cargo's trim-paths would do this, but it's still unstable.)
export RUSTFLAGS="${RUSTFLAGS:-} --remap-path-prefix=$HOME=~ --remap-path-prefix=$REPO_ROOT=."

check_no_home() {
  if strings -a "$1" | grep -q "$HOME"; then
    echo "ERROR: $1 still contains $HOME — path remapping didn't apply" >&2
    exit 1
  fi
}

mkdir -p "$OUT_DIR"

if [[ "$UNSIGNED" == "1" ]]; then
  echo "==> Building unsigned universal app ($VERSION)"
  PATH="$HOME/.cargo/bin:$PATH" yarn tauri build --target universal-apple-darwin --bundles app
  check_no_home "$TARGET_DIR/hunting-map-generator"
  APP_PATH="$TARGET_DIR/bundle/macos/Hunting Map Generator.app"
  # Without a signature carrying the entitlements the app would run outside
  # the App Sandbox. An ad-hoc signature keeps the sandbox and hardened
  # runtime; Gatekeeper still treats the app as unsigned.
  codesign --force --options runtime --sign - \
    --entitlements "$REPO_ROOT/src-tauri/entitlements.plist" "$APP_PATH"
  codesign -d --entitlements - "$APP_PATH" 2>/dev/null | grep -q app-sandbox \
    || { echo "ERROR: sandbox entitlement missing" >&2; exit 1; }
  STAGE="$(mktemp -d)"
  ditto "$APP_PATH" "$STAGE/Hunting Map Generator.app"
  ln -s /Applications "$STAGE/Applications"
  rm -f "$DMG"
  hdiutil create -volname "Hunting Map Generator" -srcfolder "$STAGE" -ov -format UDZO "$DMG" >/dev/null
  rm -rf "$STAGE"
  echo ""
  echo "==> Unsigned (ad-hoc, sandboxed) DMG: $DMG"
  shasum -a 256 "$DMG"
  exit 0
fi

if [[ -f "$REPO_ROOT/.env.signing" ]]; then
  echo "==> Loading signing settings from .env.signing"
  set -a
  # shellcheck source=/dev/null
  source "$REPO_ROOT/.env.signing"
  set +a
fi

echo "==> Building universal app ($VERSION)"
PATH="$HOME/.cargo/bin:$PATH" yarn tauri build --target universal-apple-darwin --bundles app
check_no_home "$TARGET_DIR/hunting-map-generator"

APP_PATH="$TARGET_DIR/bundle/macos/Hunting Map Generator.app"
[[ -d "$APP_PATH" ]] || { echo "ERROR: expected app not found: $APP_PATH" >&2; exit 1; }

"$SCRIPT_DIR/sign-and-notarize.sh" "$APP_PATH" "$DMG" "$REPO_ROOT/src-tauri/entitlements.plist"

echo ""
echo "==> Release DMG: $DMG"
shasum -a 256 "$DMG"
