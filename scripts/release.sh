#!/bin/bash
# SPDX-License-Identifier: MIT
set -euo pipefail
cd "$(dirname "$0")/.."

repo=coreyhulen/tabtop
team=285A9XA3DF
profile="${NOTARY:-tabtop}"
version="$(cat VERSION)"
tag="v$version"
missing=0

need() { echo "- $1" >&2; missing=1; }

identity="$(security find-identity -v -p codesigning | grep -m1 "\"Developer ID Application: .*($team)\"" | awk '{print $2}' || true)"
[[ "$version" =~ ^[0-9]+(\.[0-9]+){1,2}$ ]] || need "VERSION holds \"$version\". Write a number such as 0.4."
[ -n "$identity" ] || need "There is no Developer ID Application certificate for team $team. Make one in Xcode > Settings > Accounts > Manage Certificates."
xcrun notarytool history --keychain-profile "$profile" >/dev/null 2>&1 ||
    need "Apple's notary service cannot be reached with the saved sign-in \"$profile\". To save it, run: xcrun notarytool store-credentials $profile --team-id $team"
[ "$(git branch --show-current)" = main ] || need "This is not the main branch."
[ -z "$(git status --porcelain)" ] || need "There are changes that are not committed."
if ! gh auth status >/dev/null 2>&1; then
    need "The GitHub command is not signed in. Run: gh auth login"
elif gh release view "$tag" -R "$repo" >/dev/null 2>&1; then
    need "$tag is already on GitHub. Put a new number in VERSION."
fi
git fetch --quiet origin main || need "GitHub could not be reached."
[ "$(git rev-parse HEAD)" = "$(git rev-parse origin/main)" ] || need "main here and on GitHub differ. Push or pull first."
if [ "$missing" = 1 ]; then
    echo "Nothing was built. Fix these first." >&2
    exit 1
fi

make check
app=.build/github/Tabtop.app
zip=.build/github/Tabtop.zip
APP="$app" CONFIG=release ARCH=universal SIGN="$identity" NOTARIZE=1 scripts/build-app.sh
ditto -c -k --keepParent "$app" "$zip"
xcrun notarytool submit "$zip" --keychain-profile "$profile" --wait
xcrun stapler staple "$app"
spctl --assess --type execute --verbose "$app"
rm "$zip"
ditto -c -k --keepParent "$app" "$zip"
gh release create "$tag" "$zip" -R "$repo" --draft --target "$(git rev-parse HEAD)" --title "Tabtop $version" --generate-notes
echo "This is a draft that only you can see. To let everyone install it, run:"
echo "gh release edit $tag -R $repo --draft=false --latest"
