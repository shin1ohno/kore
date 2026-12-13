#!/usr/bin/env bash
# Assemble dist/Kore.app from the SwiftPM release binary (run on macOS).
# Signed with your Apple Development certificate if the Mac has one, so that the permissions
# granted to the app survive rebuilds; ad-hoc otherwise, or with KORE_DEV_IDENTITY=-.
# The certificate's key needs an unlocked keychain: run this in the Mac's Terminal, not over ssh.
# A provisioning profile at $KORE_PROFILE (default ~/.config/kore/Kore.provisionprofile) is
# embedded with the entitlements it grants; see docs/pcc-entitlement.md.
set -euo pipefail
root="$(cd "$(dirname "$0")/.." && pwd)"
cd "$root"
swift build -c release
bin="$(swift build -c release --show-bin-path)/Kore"
# Assembled aside and moved into place only once signed, so a failure leaves the old app alone.
app="$root/dist/staging/Kore.app"
rm -rf "$root/dist/staging"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp "$bin" "$app/Contents/MacOS/Kore"
cat > "$app/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleIdentifier</key><string>be.ohno.kore</string>
  <key>CFBundleName</key><string>Kore</string>
  <key>CFBundleDisplayName</key><string>Kore</string>
  <key>CFBundleExecutable</key><string>Kore</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>${KORE_VERSION:-0.1.0}</string>
  <key>CFBundleVersion</key><string>${KORE_BUILD:-1}</string>
  <key>LSMinimumSystemVersion</key><string>14.0</string>
  <key>LSUIElement</key><true/>
  <key>NSScreenCaptureUsageDescription</key>
  <string>Kore captures the screen element you point at so Claude can answer questions about it.</string>
  <key>NSCalendarsFullAccessUsageDescription</key>
  <string>Kore reads your calendar and adds events when you ask it to.</string>
  <key>NSRemindersFullAccessUsageDescription</key>
  <string>Kore adds reminders when you ask it to.</string>
  <key>NSAccessibilityUsageDescription</key>
  <string>Kore reads the accessibility element under your cursor to show what will be sent.</string>
</dict>
</plist>
PLIST
# Release builds are signed again by scripts/release/sign-and-notarize.sh.
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
identity="${KORE_DEV_IDENTITY:-$(security find-identity -v -p codesigning |
  awk '/Apple Development/ && !/REVOKED/ && !found { print $2; found = 1 }')}"
identity="${identity:--}"
profile="${KORE_PROFILE:-$HOME/.config/kore/Kore.provisionprofile}"
entitlements=()
if [ -f "$profile" ]; then
  security cms -D -i "$profile" >"$work/profile.plist"
  # The entitlements the profile grants are exactly the ones the app claims.
  plutil -extract Entitlements xml1 -o "$work/entitlements.plist" "$work/profile.plist"
  grep -q 'com.apple.developer.private-cloud-compute' "$work/entitlements.plist" ||
    echo "warning: $profile does not grant Private Cloud Compute" >&2
  cp "$profile" "$app/Contents/embedded.provisionprofile"
  entitlements=(--entitlements "$work/entitlements.plist")
fi
if ! codesign --force -s "$identity" ${entitlements[@]+"${entitlements[@]}"} "$app"; then
  echo "signing failed. Over ssh the certificate's key is locked: run this in the Mac's Terminal," >&2
  echo "or use KORE_DEV_IDENTITY=- for an ad-hoc build (the app will ask for its permissions again)." >&2
  exit 1
fi
rm -rf "$root/dist/Kore.app"
mv "$app" "$root/dist/Kore.app"
rmdir "$root/dist/staging"
echo "Built $root/dist/Kore.app (signed: $([ "$identity" = - ] && echo ad-hoc || echo Apple Development))"
