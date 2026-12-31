#!/bin/bash
# SPDX-License-Identifier: MIT
set -euo pipefail
cd "$(dirname "$0")/.."

app="${APP:-dist/Tabtop.app}"
version="${VERSION:-$(git describe --tags --abbrev=0 --match 'v[0-9]*' 2>/dev/null || echo v0.0.0)}"
version="${version#v}"
build="$(git rev-list --count HEAD 2>/dev/null || echo 1)"
config="${CONFIG:-release}"
sign="${SIGN:-auto}"
case "${1:-}" in
    "") make_way=(scripts/stop-if-running.sh "$app"); "${make_way[@]}" ;;
    --quit-running) make_way=(scripts/quit-running.sh Tabtop) ;;
    *) echo "The only option is --quit-running, not \"$1\"." >&2; exit 2 ;;
esac
commit="$(git rev-parse --short HEAD 2>/dev/null || echo unknown)"
if [ -n "$(git status --porcelain 2>/dev/null || true)" ]; then commit="$commit with local changes"; fi
scripts/swift-build.sh "$config" --product TabtopApp
scripts/swift-build.sh "$config" --product tabtop
binaries="$(scripts/swift-build.sh "$config" --show-bin-path)"

staging="$(mktemp -d)/Tabtop.app"
mkdir -p "$staging/Contents/MacOS" "$staging/Contents/Helpers" "$staging/Contents/Resources"
cp "$binaries/TabtopApp" "$staging/Contents/MacOS/Tabtop"
cp "$binaries/tabtop" "$staging/Contents/Helpers/tabtop"
cp assets/Tabtop.icns "$staging/Contents/Resources/Tabtop.icns"
cat > "$staging/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleExecutable</key><string>Tabtop</string>
    <key>CFBundleIconFile</key><string>Tabtop</string>
    <key>CFBundleIdentifier</key><string>com.coreyhulen.tabtop</string>
    <key>CFBundleName</key><string>Tabtop</string>
    <key>CFBundlePackageType</key><string>APPL</string>
    <key>CFBundleShortVersionString</key><string>$version</string>
    <key>CFBundleVersion</key><string>$build</string>
    <key>NSAppleEventsUsageDescription</key><string>Tabtop reads which pages each Chrome window has and opens them again after a restart. You turned this on in Settings.</string>
    <key>NSHumanReadableCopyright</key><string>Copyright © 2026 Corey Hulen. MIT License.</string>
    <key>TabtopCommit</key><string>$commit</string>
    <key>LSMinimumSystemVersion</key><string>14.0</string>
    <key>LSUIElement</key><true/>
    <key>NSHighResolutionCapable</key><true/>
</dict>
</plist>
PLIST

case "$sign" in
    auto)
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
        ;;
    adhoc)
        identity="-"
        kind="ad hoc (macOS may ask for Accessibility again after every rebuild)"
        ;;
    *)
        identity="$sign"
        kind="$sign"
        ;;
esac
if [ -n "${NOTARIZE:-}" ]; then flags=(--options runtime --timestamp); else flags=(--timestamp=none); fi
codesign --force "${flags[@]}" --identifier com.coreyhulen.tabtop.command --sign "$identity" "$staging/Contents/Helpers/tabtop"
codesign --force "${flags[@]}" --entitlements scripts/Tabtop.entitlements --sign "$identity" "$staging"
codesign --verify --strict "$staging"

"${make_way[@]}"
mkdir -p "$(dirname "$app")"
rm -rf "$app"
mv "$staging" "$app"
echo "Signed with: $kind"
echo "Built: $PWD/$app"
