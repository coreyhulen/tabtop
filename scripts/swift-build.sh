#!/bin/bash
# SPDX-License-Identifier: MIT
set -euo pipefail
cd "$(dirname "$0")/.."

config="$1"
shift
case "$config" in
    debug | release) ;;
    *) echo "CONFIG is debug or release, not \"$config\"." >&2; exit 2 ;;
esac
flags=(-c "$config")
case "${ARCH:-native}" in
    native) ;;
    arm64 | x86_64) flags+=(--arch "$ARCH") ;;
    universal) flags+=(--arch arm64 --arch x86_64) ;;
    *) echo "ARCH is native, arm64, x86_64 or universal, not \"$ARCH\"." >&2; exit 2 ;;
esac
if [ -n "${VERBOSE:-}" ] && [[ " $* " != *" --show-bin-path "* ]]; then flags+=(-v); fi
exec swift build "${flags[@]}" "$@"
