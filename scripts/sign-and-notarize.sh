#!/usr/bin/env bash
#
# Signs a macOS .app with a Developer ID certificate (hardened runtime),
# notarizes it, staples the ticket, and packages it as a signed, notarized
# DMG. Used for both the Tauri and the Swift build.
#
#   scripts/sign-and-notarize.sh <path/to/App.app> <path/to/output.dmg> [entitlements.plist]
#
# Signing identity: $APPLE_SIGNING_IDENTITY, or else the one
# "Developer ID Application" certificate in the keychain.
#
# Notarization credentials, in order of preference:
#   1. $NOTARY_PROFILE — a keychain profile made once with
#        xcrun notarytool store-credentials <name> --apple-id <id> --team-id <team>
#      (it prompts for the app-specific password and keeps it in the keychain)
#   2. $APPLE_ID + $APPLE_TEAM_ID + $APPLE_APP_SPECIFIC_PASSWORD
set -euo pipefail

[[ $# -ge 2 ]] || { echo "usage: $0 <App.app> <output.dmg> [entitlements.plist]" >&2; exit 2; }
APP_PATH="${1%/}"
DMG_PATH="$2"
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ENTITLEMENTS="${3:-$SCRIPT_DIR/../src-tauri/entitlements.plist}"
VOLNAME="Hunting Map Generator"

[[ -d "$APP_PATH" ]] || { echo "ERROR: not an app bundle: $APP_PATH" >&2; exit 1; }
[[ -f "$ENTITLEMENTS" ]] || { echo "ERROR: entitlements not found: $ENTITLEMENTS" >&2; exit 1; }

if [[ -z "${APPLE_SIGNING_IDENTITY:-}" ]]; then
  ids=$(security find-identity -v -p codesigning | grep -o '"Developer ID Application: [^"]*"' | tr -d '"' | sort -u || true)
  if [[ $(printf '%s\n' "$ids" | grep -c . || true) -ne 1 ]]; then
    echo "ERROR: set APPLE_SIGNING_IDENTITY — found these Developer ID identities:" >&2
    printf '  %s\n' "$ids" >&2
    exit 1
  fi
  APPLE_SIGNING_IDENTITY="$ids"
fi

if [[ -n "${NOTARY_PROFILE:-}" ]]; then
  NOTARY_AUTH=(--keychain-profile "$NOTARY_PROFILE")
elif [[ -n "${APPLE_ID:-}" && -n "${APPLE_TEAM_ID:-}" && -n "${APPLE_APP_SPECIFIC_PASSWORD:-}" ]]; then
  NOTARY_AUTH=(--apple-id "$APPLE_ID" --team-id "$APPLE_TEAM_ID" --password "$APPLE_APP_SPECIFIC_PASSWORD")
else
  echo "ERROR: set NOTARY_PROFILE (recommended) or APPLE_ID, APPLE_TEAM_ID and" >&2
  echo "       APPLE_APP_SPECIFIC_PASSWORD. See .env.signing.example." >&2
  exit 1
fi

notarize() {
  local out
  out=$(xcrun notarytool submit "$1" "${NOTARY_AUTH[@]}" --wait 2>&1) || true
  echo "$out"
  if ! grep -q 'status: Accepted' <<<"$out"; then
    local id
    id=$(grep -m1 -oE 'id: [0-9a-f-]{36}' <<<"$out" | cut -d' ' -f2 || true)
    [[ -n "$id" ]] && xcrun notarytool log "$id" "${NOTARY_AUTH[@]}" || true
    echo "ERROR: notarization of $1 was not accepted" >&2
    exit 1
  fi
}

sign() {
  codesign --force --timestamp --options runtime --sign "$APPLE_SIGNING_IDENTITY" "$@"
}

echo "==> Signing as: $APPLE_SIGNING_IDENTITY"
echo "==> App        : $APP_PATH"

# Nested code first (inside-out); then the app itself with its entitlements.
while IFS= read -r -d '' f; do
  sign "$f"
done < <(find "$APP_PATH/Contents" \( -name '*.dylib' -o -name '*.so' -o -name '*.framework' -o -name '*.xpc' \) -prune -print0)
sign --entitlements "$ENTITLEMENTS" "$APP_PATH"
codesign --verify --strict --deep --verbose=2 "$APP_PATH"

echo "==> Notarizing the app (usually a few minutes)"
ZIP="$(mktemp -d)/app.zip"
ditto -c -k --keepParent "$APP_PATH" "$ZIP"
notarize "$ZIP"
xcrun stapler staple "$APP_PATH"

echo "==> Building the DMG"
STAGE="$(mktemp -d)"
ditto "$APP_PATH" "$STAGE/$(basename "$APP_PATH")"
ln -s /Applications "$STAGE/Applications"
mkdir -p "$(dirname "$DMG_PATH")"
rm -f "$DMG_PATH"
hdiutil create -volname "$VOLNAME" -srcfolder "$STAGE" -ov -format UDZO "$DMG_PATH" >/dev/null
rm -rf "$STAGE"
codesign --force --timestamp --sign "$APPLE_SIGNING_IDENTITY" "$DMG_PATH"

echo "==> Notarizing the DMG"
notarize "$DMG_PATH"
xcrun stapler staple "$DMG_PATH"

echo "==> Gatekeeper check"
spctl --assess --type execute --verbose=2 "$APP_PATH"
spctl --assess --type open --context context:primary-signature --verbose=2 "$DMG_PATH"

echo ""
echo "==> Signed, notarized DMG: $DMG_PATH"
