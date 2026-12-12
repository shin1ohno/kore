#!/usr/bin/env bash
# Assemble dist/Kore.app from the SwiftPM release binary (run on macOS).
# Signed ad-hoc, or with your Apple Development certificate when a provisioning profile is at
# $KORE_PROFILE (default ~/.config/kore/Kore.provisionprofile); see docs/pcc-entitlement.md.
set -euo pipefail
root="$(cd "$(dirname "$0")/.." && pwd)"
cd "$root"
swift build -c release
bin="$(swift build -c release --show-bin-path)/Kore"
app="$root/dist/Kore.app"
rm -rf "$app"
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
  <key>NSAccessibilityUsageDescription</key>
  <string>Kore reads the accessibility element under your cursor to show what will be sent.</string>
</dict>
</plist>
PLIST
# Release builds are signed again by scripts/release/sign-and-notarize.sh.
profile="${KORE_PROFILE:-$HOME/.config/kore/Kore.provisionprofile}"
if [ -f "$profile" ]; then
  work="$(mktemp -d)"
  trap 'rm -rf "$work"' EXIT
  security cms -D -i "$profile" >"$work/profile.plist"
  # The entitlements the profile grants are exactly the ones the app claims.
  plutil -extract Entitlements xml1 -o "$work/entitlements.plist" "$work/profile.plist"
  grep -q 'com.apple.developer.private-cloud-compute' "$work/entitlements.plist" ||
    echo "warning: $profile does not grant Private Cloud Compute" >&2
  identity="${KORE_DEV_IDENTITY:-$(security find-identity -v -p codesigning |
    awk '/Apple Development/ && !/REVOKED/ { print $2; exit }')}"
  [ -n "$identity" ] || { echo "no Apple Development identity for $profile" >&2; exit 1; }
  cp "$profile" "$app/Contents/embedded.provisionprofile"
  codesign --force -s "$identity" --entitlements "$work/entitlements.plist" "$app"
else
  codesign -s - --force --deep "$app"
fi
echo "Built $app"
