#!/usr/bin/env bash
#
# Builds the macOS release: a universal (arm64 + x86_64) app.
#
#   ./scripts/build-release.sh              # build, sign, notarize, package DMG
#   ./scripts/build-release.sh --unsigned   # build an unsigned DMG only (what the
#                                           # releases ship until signing is set up)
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
ENV_FILE="$REPO_ROOT/.env.signing"

# rustc embeds the source path of every crate in the binary (panic and
# file!() messages) — for dependencies that's ~/.cargo/registry/..., which
# names the local account. Rewrite both the home directory and the repo root.
# rustc applies the last matching prefix, so the more specific one goes last.
# (Cargo's trim-paths would do this, but it's still unstable.)
export RUSTFLAGS="${RUSTFLAGS:-} --remap-path-prefix=$HOME=~ --remap-path-prefix=$REPO_ROOT=."

if [[ "$UNSIGNED" == "1" ]]; then
  echo "==> Building unsigned universal DMG"
  cd "$REPO_ROOT"
  PATH="$HOME/.cargo/bin:$PATH" yarn tauri build --target universal-apple-darwin --bundles dmg
  DMG_DIR="$REPO_ROOT/src-tauri/target/universal-apple-darwin/release/bundle/dmg"
  BIN="$REPO_ROOT/src-tauri/target/universal-apple-darwin/release/hunting-map-generator"
  # Fail loudly if the account name still leaks into the binary.
  if strings -a "$BIN" | grep -q "$HOME"; then
    echo "ERROR: the binary still contains $HOME — path remapping didn't apply" >&2
    exit 1
  fi
  echo ""
  echo "==> Unsigned DMG in $DMG_DIR"
  exit 0
fi

if [[ -f "$ENV_FILE" ]]; then
  echo "==> Loading signing credentials from .env.signing"
  set -a
  # shellcheck source=/dev/null
  source "$ENV_FILE"
  set +a
else
  echo "==> .env.signing not found — expecting env vars to already be set"
fi

echo "==> Step 1: Build universal binary (arm64 + x86_64)"
cd "$REPO_ROOT"
PATH="$HOME/.cargo/bin:$PATH" yarn tauri build --target universal-apple-darwin

APP_PATH="$REPO_ROOT/src-tauri/target/universal-apple-darwin/release/bundle/macos/Hunting Map Generator.app"

if [[ ! -d "$APP_PATH" ]]; then
  echo "ERROR: Expected .app not found at: $APP_PATH" >&2
  exit 1
fi

echo "==> Step 2: Sign, notarize, and package as DMG"
bash "$SCRIPT_DIR/sign-and-notarize.sh" "$APP_PATH"

OUTPUT_DIR="${OUTPUT_DIR:-$HOME/Desktop}"
echo ""
echo "==> Release build complete."
echo "    DMG is at: $OUTPUT_DIR/Hunting Map Generator.dmg"
