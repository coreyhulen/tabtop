#!/bin/bash
# SPDX-License-Identifier: MIT
set -euo pipefail
cd "$(dirname "$0")/.."

folder="${DEST:-/Applications}"
case "$folder" in "~" | "~/"*) folder="$HOME${folder#\~}" ;; esac
[ "$folder" = / ] || folder="${folder%/}"
app="$folder/Tabtop.app"

fail() { echo "$1" >&2; exit 1; }

check() {
    [ -d "$folder" ] || fail "There is no folder $folder."
    [ -w "$folder" ] || fail "You cannot write to $folder. Pick another folder, such as DEST=~/Applications."
    if [ -e "$app" ] || [ -L "$app" ]; then
        id="$(plutil -extract CFBundleIdentifier raw -o - "$app/Contents/Info.plist" 2>/dev/null || true)"
        [ "$id" = com.coreyhulen.tabtop ] || fail "$app is something else, so it was left alone."
    fi
    scripts/stop-if-running.sh "$app"
}

check
case "$1" in
    check) ;;
    install)
        staging="$(mktemp -d "$folder/.tabtop.XXXXXX")"
        trap 'rm -rf "$staging"' EXIT
        ditto dist/Tabtop.app "$staging/Tabtop.app"
        codesign --verify --strict "$staging/Tabtop.app"
        rm -rf "$app"
        mv "$staging/Tabtop.app" "$app"
        echo "Installed: $app"
        echo "If you used Tabtop from another folder before:"
        echo "- macOS may ask for the Accessibility permission again."
        echo "- Do the steps in Settings > AI again for each AI app, because they hold the old place."
        echo "- Press Install Command again in Settings > General, and turn Open Tabtop at login off and on."
        ;;
    uninstall)
        if [ -d "$app" ]; then
            rm -rf "$app"
            echo "Removed: $app"
        else
            echo "There is no Tabtop in $folder."
        fi
        echo "Your saved tabs and settings are still in ~/Library/Application Support/Tabtop."
        echo "README.md lists what else you may want to remove."
        ;;
    *) fail "Use check, install or uninstall." ;;
esac
