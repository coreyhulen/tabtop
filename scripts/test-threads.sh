#!/bin/bash
# SPDX-License-Identifier: MIT
set -euo pipefail
cd "$(dirname "$0")/.."

work=(--scratch-path .build/tsan --sanitize thread)
swift build "${work[@]}" --build-tests
folder="$(swift build "${work[@]}" --show-bin-path)"
xctest="$(xcrun --find xctest)"
library="$(xcrun clang -print-resource-dir)/lib/darwin/libclang_rt.tsan_osx_dynamic.dylib"
SKIP_SPEED_TESTS=1 DYLD_INSERT_LIBRARIES="$library" "$xctest" "$folder/tabtopPackageTests.xctest"
echo "No threads got in each other's way. The drawing speed test was left out, because this check slows everything down."
