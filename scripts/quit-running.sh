#!/bin/bash
# SPDX-License-Identifier: MIT
set -euo pipefail

name="${1:?Name the program to quit}"
patience="${2:-40}"

running() {
    local pid
    for pid in $(pgrep -x -U "$(id -u)" "$name" || true); do
        case "$(ps -o comm= -p "$pid" || true)" in *.app/Contents/MacOS/"$name") echo "$pid" ;; esac
    done
}

is_open() { kill -0 "$1" 2>/dev/null || [ -n "$(lsappinfo find pid="$1" 2>/dev/null || true)" ]; }

wait_until_closed() {
    local pid="$1" end=$((SECONDS + $2))
    while is_open "$pid"; do
        [ "$SECONDS" -lt "$end" ] || return 1
        sleep 0.1
    done
}

for pid in $(running); do
    echo "Quitting $(ps -o comm= -p "$pid" || echo "$name")"
    kill -TERM "$pid" 2>/dev/null || true
    if ! wait_until_closed "$pid" "$patience" && kill -KILL "$pid" 2>/dev/null; then
        echo "$name did not quit within $patience seconds, so it was forced to. Some windows may not be back in place until it opens again." >&2
        wait_until_closed "$pid" 5 || true
    fi
    if kill -0 "$pid" 2>/dev/null; then
        echo "$name is still running, so nothing was replaced." >&2
        exit 1
    fi
done
