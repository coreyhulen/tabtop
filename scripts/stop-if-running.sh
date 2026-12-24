#!/bin/bash
# SPDX-License-Identifier: MIT
set -euo pipefail

executable="$1/Contents/MacOS/Tabtop"
[ -e "$executable" ] || exit 0
full="$(cd "$(dirname "$executable")" && pwd -P)/Tabtop"
running="$(lsof -t -- "$full" 2>/dev/null || true)"
for pid in $(pgrep -x Tabtop || true); do
    if [ "$(ps -o comm= -p "$pid")" = "$full" ]; then running="$pid"; fi
done
if [ -n "$running" ]; then
    echo "$1 is running. Quit it from its menu bar icon first, so that your windows go back." >&2
    exit 1
fi
