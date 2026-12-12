#!/usr/bin/env bash
# Sign dist/Kore.app with a Developer ID Application identity, build and notarize a DMG.
# Used by .github/workflows/release.yml and runnable by hand on a Mac.
#
# Required env:
#   KORE_SIGN_IDENTITY  e.g. "Developer ID Application: Name (TEAMID)"
#   KORE_KEYCHAIN       keychain holding that identity (optional; default search list)
#   KORE_VERSION        marketing version, used in the DMG name
# Notarization (skipped when KORE_SKIP_NOTARIZE=1, for dry runs):
#   ASC_KEY_FILE        path to the AuthKey .p8
#   ASC_KEY_ID, ASC_ISSUER_ID
set -euo pipefail
root="$(cd "$(dirname "$0")/../.." && pwd)"
app="$root/dist/Kore.app"
dmg="$root/dist/Kore-${KORE_VERSION:?}.dmg"
: "${KORE_SIGN_IDENTITY:?}"
[ -d "$app" ] || { echo "missing $app; run scripts/bundle.sh first" >&2; exit 1; }

keychain_args=()
if [ -n "${KORE_KEYCHAIN:-}" ]; then keychain_args=(--keychain "$KORE_KEYCHAIN"); fi

# No --deep: the bundle holds one executable. Hardened Runtime + secure timestamp are
# notarization requirements.
codesign --force --timestamp --options runtime \
  --entitlements "$root/Kore.entitlements" \
  -s "$KORE_SIGN_IDENTITY" ${keychain_args[@]+"${keychain_args[@]}"} "$app"
codesign --verify --strict --verbose=2 "$app"

stage="$(mktemp -d)"
trap 'rm -rf "$stage"' EXIT
cp -R "$app" "$stage/Kore.app"
ln -s /Applications "$stage/Applications"
rm -f "$dmg"
hdiutil create -volname Kore -srcfolder "$stage" -ov -format UDZO "$dmg"
codesign --force --timestamp -s "$KORE_SIGN_IDENTITY" ${keychain_args[@]+"${keychain_args[@]}"} "$dmg"

if [ "${KORE_SKIP_NOTARIZE:-0}" = 1 ]; then
  echo "KORE_SKIP_NOTARIZE=1: signed $dmg, not notarized"
  exit 0
fi

: "${ASC_KEY_FILE:?}" "${ASC_KEY_ID:?}" "${ASC_ISSUER_ID:?}"
xcrun notarytool submit "$dmg" --key "$ASC_KEY_FILE" --key-id "$ASC_KEY_ID" \
  --issuer "$ASC_ISSUER_ID" --wait
xcrun stapler staple "$dmg"
xcrun stapler validate "$dmg"
shasum -a 256 "$dmg" | tee "$dmg.sha256"
