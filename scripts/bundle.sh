#!/usr/bin/env bash
# Assemble dist/Kore.app from the SwiftPM release binary (run on macOS). Ad-hoc signed.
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
# Local builds are ad-hoc signed. Release builds are signed by scripts/release/sign-and-notarize.sh.
codesign -s - --force --deep "$app"
echo "Built $app"
