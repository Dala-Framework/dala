#!/usr/bin/env bash
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
OUT="${TMPDIR:-/tmp}/dala_ios_motion_state_harness"
mkdir -p "$OUT"
clang -fobjc-arc -fmodules -framework Foundation -I "$ROOT/ios" "$ROOT/ios/DalaMotionStateHelper.m" "$ROOT/ios/tests/dala_motion_state_harness.m" -o "$OUT/harness"
(cd "$ROOT" && "$OUT/harness")
