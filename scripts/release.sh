#!/bin/bash
# SPDX-License-Identifier: MIT
set -euo pipefail
cd "$(dirname "$0")/.."

repo=coreyhulen/tabtop
team=285A9XA3DF
version="${VERSION:-}"
folder=
app=.build/github/Tabtop.app
zip=.build/github/Tabtop.zip
keychain=tabtop-release.keychain-db
full='^v[0-9]+\.[0-9]+\.[0-9]+$'
pre='^v[0-9]+\.[0-9]+\.[0-9]+-[a-z]+\.[0-9]+$'

fail() { echo "$1" >&2; exit 1; }

need_version() { [[ "$version" =~ $full || "$version" =~ $pre ]] || fail "VERSION is a tag such as v0.4.0 or v0.4.0-beta.1."; }

need_secrets() {
    local name missing=0
    for name in "$@"; do
        [ -n "${!name:-}" ] || { echo "The secret $name is missing from the release environment on GitHub." >&2; missing=1; }
    done
    [ "$missing" = 0 ] || exit 1
}

tag() {
    git fetch --quiet --no-tags origin "+refs/heads/main:refs/remotes/origin/main"
    if git ls-remote --exit-code --tags origin "refs/tags/$version" >/dev/null; then fail "$version is already on GitHub. Pick a new version."; fi
    if git rev-parse --quiet --verify "refs/tags/$version" >/dev/null; then fail "$version exists here but not on GitHub. To remove it, run: git tag -d $version"; fi
    git tag -a "$version" -m "$version" origin/main
    git push --quiet origin "refs/tags/$version" || { git tag -d "$version" >/dev/null; fail "The tag could not be pushed, so it was removed here too. Try again."; }
    echo "Tagged $(git rev-parse --short origin/main) as $version. GitHub now tests, builds and publishes it:"
    echo "https://github.com/$repo/actions/workflows/release.yml"
}

ensure() {
    need_version
    git fetch --quiet --no-tags origin "+refs/heads/main:refs/remotes/origin/main" "+refs/tags/$version:refs/tags/$version" || fail "$version is not on GitHub."
    git merge-base --is-ancestor "refs/tags/$version^{commit}" origin/main || fail "$version is not on main. Releases come from main only."
}

signing() {
    need_secrets APPLE_CERT_B64 APPLE_CERT_PASSWORD APPLE_ASC_KEY_ID APPLE_ASC_ISSUER_ID APPLE_ASC_KEY_P8
    [ -n "${CI:-}" ] || fail "This changes the keychain list, so it runs only on GitHub."
    local password
    folder="$(mktemp -d)"
    trap 'rm -rf "$folder"' EXIT
    password="$(uuidgen)"
    security create-keychain -p "$password" "$keychain"
    security set-keychain-settings -lut 21600 "$keychain"
    security unlock-keychain -p "$password" "$keychain"
    security list-keychains -d user -s "$keychain" login.keychain-db
    printf '%s' "$APPLE_CERT_B64" | base64 --decode > "$folder/certificate.p12"
    security import "$folder/certificate.p12" -k "$keychain" -P "$APPLE_CERT_PASSWORD" -T /usr/bin/codesign
    curl -fsSL --proto '=https' -o "$folder/authority.cer" https://www.apple.com/certificateauthority/DeveloperIDG2CA.cer
    security import "$folder/authority.cer" -k "$keychain" || true
    security set-key-partition-list -S apple-tool:,apple: -s -k "$password" "$keychain" >/dev/null
    [ -n "$(identity)" ] || fail "APPLE_CERT_B64 holds no valid Developer ID Application certificate for team $team."
}

identity() { security find-identity -v -p codesigning "$keychain" | grep -m1 "\"Developer ID Application: .*($team)\"" | awk '{print $2}' || true; }

build() {
    need_secrets APPLE_ASC_KEY_ID APPLE_ASC_ISSUER_ID APPLE_ASC_KEY_P8
    local answer
    folder="$(mktemp -d)"
    trap 'rm -rf "$folder"' EXIT
    (umask 077; printf '%s\n' "$APPLE_ASC_KEY_P8" > "$folder/key.p8")
    local apple=(--key "$folder/key.p8" --key-id "$APPLE_ASC_KEY_ID" --issuer "$APPLE_ASC_ISSUER_ID")
    APP="$app" CONFIG=release ARCH=universal SIGN="$(identity)" NOTARIZE=1 scripts/build-app.sh
    ditto -c -k --keepParent "$app" "$zip"
    answer="$(xcrun notarytool submit "$zip" "${apple[@]}" --wait --output-format json)" || true
    echo "$answer"
    if [ "$(plutil -extract status raw -o - - <<<"$answer" || true)" != Accepted ]; then
        xcrun notarytool log "$(plutil -extract id raw -o - - <<<"$answer" || true)" "${apple[@]}" || true
        fail "Apple did not approve this build."
    fi
    xcrun stapler staple "$app"
    spctl --assess --type execute --verbose "$app"
    rm "$zip"
    ditto -c -k --keepParent "$app" "$zip"
}

publish() {
    local flags=(--verify-tag --title "$version" --generate-notes) before
    if [[ "$version" =~ $pre ]]; then
        flags+=(--prerelease)
    elif before="$(git describe --tags --abbrev=0 --match 'v[0-9]*' --exclude '*-*' "$version^" 2>/dev/null)"; then
        flags+=(--notes-start-tag "$before")
    fi
    gh release create "$version" "$zip" -R "$repo" "${flags[@]}"
}

case "${1:-}" in
    release) [[ "$version" =~ $full ]] || fail "VERSION is a tag such as v0.4.0. For a pre-release, use make release-pre."; tag ;;
    release-pre) [[ "$version" =~ $pre ]] || fail "VERSION is a tag such as v0.4.0-beta.1. For a release for everyone, use make release."; tag ;;
    ensure) ensure ;;
    signing) signing ;;
    signing-clean) security delete-keychain "$keychain" ;;
    build) need_version; build ;;
    publish) need_version; publish ;;
    *) fail "Use release, release-pre, ensure, signing, signing-clean, build or publish." ;;
esac
