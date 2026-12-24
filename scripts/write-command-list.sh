#!/bin/bash
# SPDX-License-Identifier: MIT
set -euo pipefail
cd "$(dirname "$0")/.."

page=docs/commands.md
for mark in '<!-- commands -->' '<!-- end of commands -->'; do
    [ "$(grep -cxF "$mark" "$page")" = 1 ] || { echo "$page needs one line with $mark" >&2; exit 1; }
done
new="$(mktemp)"
trap 'rm -f "$new"' EXIT
{
    sed '/^<!-- commands -->$/q' "$page"
    .build/work/debug/tabtop reference
    sed -n '/^<!-- end of commands -->$/,$p' "$page"
} > "$new"
cat "$new" > "$page"
echo "Written: $page"
