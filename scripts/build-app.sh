#!/bin/bash
# SPDX-License-Identifier: MIT
set -euo pipefail
cd "$(dirname "$0")/.."

app="dist/Tabtop.app"
commit="$(git rev-parse --short HEAD 2>/dev/null || echo unknown)"
if [ -n "$(git status --porcelain 2>/dev/null || true)" ]; then commit="$commit with local changes"; fi
swift build -c release --product TabtopApp
swift build -c release --product tabtop

staging="$(mktemp -d)/Tabtop.app"
mkdir -p "$staging/Contents/MacOS" "$staging/Contents/Helpers"
cp .build/release/TabtopApp "$staging/Contents/MacOS/Tabtop"
cp .build/release/tabtop "$staging/Contents/Helpers/tabtop"
cat > "$staging/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleExecutable</key><string>Tabtop</string>
    <key>CFBundleIdentifier</key><string>com.coreyhulen.tabtop</string>
    <key>CFBundleName</key><string>Tabtop</string>
    <key>CFBundlePackageType</key><string>APPL</string>
    <key>CFBundleShortVersionString</key><string>0.3</string>
    <key>CFBundleVersion</key><string>3</string>
    <key>NSHumanReadableCopyright</key><string>Copyright © 2026 Corey Hulen. MIT License.</string>
    <key>TabtopCommit</key><string>$commit</string>
    <key>LSMinimumSystemVersion</key><string>14.0</string>
    <key>LSUIElement</key><true/>
    <key>NSHighResolutionCapable</key><true/>
</dict>
</plist>
PLIST

identities="$(security find-identity -v -p codesigning)"
identity="$(grep -m1 '"Developer ID Application:' <<<"$identities" | awk '{print $2}' || true)"
kind="Developer ID"
if [ -z "$identity" ]; then
    identity="$(grep -m1 '"Apple Development:' <<<"$identities" | awk '{print $2}' || true)"
    kind="Apple Development"
fi
if [ -z "$identity" ]; then
    identity="-"
    kind="ad hoc (no Apple certificate found, so macOS may ask for Accessibility again after every rebuild)"
fi
codesign --force --timestamp=none --identifier com.coreyhulen.tabtop.command --sign "$identity" "$staging/Contents/Helpers/tabtop"
codesign --force --timestamp=none --sign "$identity" "$staging"
codesign --verify --strict "$staging"

mkdir -p dist
rm -rf "$app"
mv "$staging" "$app"
echo "Signed with: $kind"
echo "Built: $PWD/$app"
