#!/usr/bin/env bash
# build-swift-app.sh — builds the Swift/WKWebView version of Hunting Map Generator.
#
#   ./scripts/build-swift-app.sh            # universal release build + .app
#   ./scripts/build-swift-app.sh --debug    # debug build (native arch), run with
#                                           #   swift-app/.build/debug/HuntingMapGenerator
#   ./scripts/build-swift-app.sh --release  # .app signed with Developer ID,
#                                           #   notarized, in a DMG (see .env.signing.example)
#
# Outputs (release):
#   dist-macos/swift/Hunting Map Generator (Swift).app
#   dist-macos/Hunting-Map-Generator-<version>-macos-swift.dmg   (--release only)
set -euo pipefail

MODE=app
case "${1:-}" in
  "")        ;;
  --debug)   MODE=debug ;;
  --release) MODE=release ;;
  *) echo "unknown option: $1" >&2; exit 2 ;;
esac

REPO_ROOT="$(cd "$(dirname "$0")/.." && pwd)"
SWIFT_APP="$REPO_ROOT/swift-app"
RESOURCES_DIR="$SWIFT_APP/Sources/HuntingMapGenerator/Resources"
VERSION=$(sed -nE 's/^  "version": "([^"]+)".*/\1/p' "$REPO_ROOT/src-tauri/tauri.conf.json" | head -1)
FILE_VERSION="${VERSION/+/.}"

# Swift embeds source paths (#file) in assertion and crash messages; map the
# repo and home folder away so the binary doesn't name the local account.
SWIFT_FLAGS=(-Xswiftc -file-prefix-map -Xswiftc "$REPO_ROOT=." \
             -Xswiftc -file-prefix-map -Xswiftc "$HOME=~")

# ── 1. Build the React frontend ───────────────────────────────────────────────
echo "==> Building React frontend (Vite)..."
cd "$REPO_ROOT"
yarn build   # produces dist/
rm -rf "$RESOURCES_DIR/dist"
cp -R "$REPO_ROOT/dist" "$RESOURCES_DIR/dist"

# ── 2. Build the Swift executable ─────────────────────────────────────────────
cd "$SWIFT_APP"
if [[ "$MODE" == "debug" ]]; then
  echo "==> Building Swift app (debug, native arch)..."
  swift build --product HuntingMapGenerator "${SWIFT_FLAGS[@]}"
  BIN_DIR="$SWIFT_APP/.build/debug"
  rm -rf "$BIN_DIR/dist" && cp -R "$RESOURCES_DIR/dist" "$BIN_DIR/dist"
  echo "==> Done. Run: $BIN_DIR/HuntingMapGenerator"
  exit 0
fi

echo "==> Building Swift app (release, universal)..."
swift build -c release --arch arm64 --arch x86_64 --product HuntingMapGenerator "${SWIFT_FLAGS[@]}"
BIN="$SWIFT_APP/.build/apple/Products/Release/HuntingMapGenerator"
if strings -a "$BIN" | grep -q "$HOME"; then
  echo "ERROR: $BIN still contains $HOME" >&2
  exit 1
fi

# ── 3. Assemble the .app bundle ───────────────────────────────────────────────
OUT="$REPO_ROOT/dist-macos/swift"
APP="$OUT/Hunting Map Generator (Swift).app"
echo "==> Assembling $APP"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN" "$APP/Contents/MacOS/HuntingMapGenerator"
cp "$SWIFT_APP/Info.plist" "$APP/Contents/Info.plist"
/usr/libexec/PlistBuddy -c "Set :CFBundleShortVersionString ${VERSION%%+*}" \
                        -c "Set :CFBundleVersion $FILE_VERSION" "$APP/Contents/Info.plist"
cp "$RESOURCES_DIR/AppIcon.icns" "$APP/Contents/Resources/AppIcon.icns"
cp -R "$RESOURCES_DIR/dist" "$APP/Contents/Resources/dist"
printf 'APPL????' > "$APP/Contents/PkgInfo"

if [[ "$MODE" == "app" ]]; then
  # Ad-hoc signature so it launches locally (Apple silicon requires one).
  codesign --force --sign - --entitlements "$SWIFT_APP/App.entitlements" "$APP"
  echo "==> Done (unsigned/ad-hoc): $APP"
  exit 0
fi

# ── 4. Sign, notarize, package ────────────────────────────────────────────────
if [[ -f "$REPO_ROOT/.env.signing" ]]; then
  set -a
  # shellcheck source=/dev/null
  source "$REPO_ROOT/.env.signing"
  set +a
fi
"$REPO_ROOT/scripts/sign-and-notarize.sh" "$APP" \
  "$REPO_ROOT/dist-macos/Hunting-Map-Generator-$FILE_VERSION-macos-swift.dmg" \
  "$SWIFT_APP/App.entitlements"
