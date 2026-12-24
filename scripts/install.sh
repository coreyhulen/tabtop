#!/bin/bash
# SPDX-License-Identifier: MIT
set -euo pipefail

fail() { echo "$1" >&2; exit 1; }

stop_if_running() {
    local executable="$app/Contents/MacOS/Tabtop" full pid
    [ -e "$executable" ] || return 0
    full="$(cd "$(dirname "$executable")" && pwd -P)/Tabtop"
    for pid in $(pgrep -x Tabtop || true) $(lsof -t -- "$full" 2>/dev/null || true); do
        if [ "$(ps -o comm= -p "$pid")" = "$full" ]; then
            fail "$app is running. Quit it from its menu bar icon first, so that your windows go back."
        fi
    done
}

check() {
    [ -d "$folder" ] || fail "There is no folder $folder."
    [ -w "$folder" ] || fail "You cannot write to $folder. Pick another folder with DEST."
    if [ -e "$app" ] || [ -L "$app" ]; then
        local id
        id="$(plutil -extract CFBundleIdentifier raw -o - "$app/Contents/Info.plist" 2>/dev/null || true)"
        [ "$id" = com.coreyhulen.tabtop ] || fail "$app is something else, so it was left alone."
    fi
    stop_if_running
}

download() {
    local major
    major="$(sw_vers -productVersion | cut -d. -f1)"
    [ "$major" -ge 14 ] || fail "Tabtop needs macOS 14 or later."
    echo "Downloading Tabtop..."
    curl -fsSL --proto '=https' -o "$staging/Tabtop.zip" https://github.com/coreyhulen/tabtop/releases/latest/download/Tabtop.zip ||
        fail "Could not download Tabtop. See https://github.com/coreyhulen/tabtop/releases."
    ditto -x -k "$staging/Tabtop.zip" "$staging"
    codesign --verify --strict -R='identifier "com.coreyhulen.tabtop" and anchor apple generic and certificate leaf[field.1.2.840.113635.100.6.1.13] and certificate leaf[subject.OU] = "285A9XA3DF"' "$staging/Tabtop.app" ||
        fail "The download is not signed by the maker of Tabtop, so it was not installed."
}

install() {
    local from="${1:-}"
    staging="$(mktemp -d "$folder/.tabtop.XXXXXX")"
    trap 'rm -rf "$staging"' EXIT
    if [ -n "$from" ]; then
        ditto "$from" "$staging/Tabtop.app"
        codesign --verify --strict "$staging/Tabtop.app"
    else
        download
    fi
    check
    rm -rf "$app"
    mv "$staging/Tabtop.app" "$app"
    echo "Installed: $app"
    echo "Open it with: open \"$app\""
    echo "If you used Tabtop from another folder before:"
    echo "- macOS may ask for the Accessibility permission again."
    echo "- Do the steps in Settings > AI again for each AI app, because they hold the old place."
    echo "- If you installed the tabtop command, Settings > General says how to make it use this copy. There, also turn Open Tabtop at login off and on."
}

remove_links() {
    local place
    while IFS= read -r place; do
        if [ "$(readlink "$place/tabtop" 2>/dev/null || true)" = "$app/Contents/Helpers/tabtop" ]; then
            if rm "$place/tabtop" 2>/dev/null; then echo "Removed: $place/tabtop"; else echo "Could not remove $place/tabtop. Delete it yourself."; fi
        fi
    done < <(printf '%s\n' "$HOME/.local/bin" "$HOME/bin" /opt/homebrew/bin /usr/local/bin "$PATH" | tr ':' '\n' | sort -u)
}

uninstall() {
    if [ -d "$app" ]; then
        remove_links
        rm -rf "$app"
        echo "Removed: $app"
    else
        echo "There is no Tabtop in $folder."
    fi
    echo "Your saved tabs and settings are still in ~/Library/Application Support/Tabtop. Delete that folder if you do not want them."
    echo "Tabtop may still be listed in System Settings > Privacy & Security > Accessibility, and in AI apps you connected."
}

main() {
    folder="${DEST:-}"
    if [ -z "$folder" ]; then
        folder=/Applications
        if [ ! -w "$folder" ] || { [ "${1:-install}" = uninstall ] && [ ! -d "$folder/Tabtop.app" ] && [ -d "$HOME/Applications/Tabtop.app" ]; }; then
            folder="$HOME/Applications"
            if [ "${1:-install}" = install ]; then mkdir -p "$folder"; fi
        fi
    fi
    case "$folder" in "~" | "~/"*) folder="$HOME${folder#\~}" ;; esac
    [ "$folder" = / ] || folder="${folder%/}"
    app="$folder/Tabtop.app"
    case "${1:-install}" in
        check) check ;;
        install) check; install "${2:-}" ;;
        uninstall) check; uninstall ;;
        *) fail "Use install or uninstall." ;;
    esac
}

main "$@"
