#!/usr/bin/env bash
# Host Objective-C v5 protocol golden-vector + sequencing harness.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
OUT="${TMPDIR:-/tmp}/dala_protocol_harness"
mkdir -p "$OUT"
clang -fobjc-arc -fmodules -framework Foundation \
  -I "$ROOT/ios" \
  "$ROOT/ios/DalaBinaryProtocol.m" \
  "$ROOT/ios/tests/dala_protocol_harness.m" \
  -o "$OUT/harness"
"$OUT/harness" "$ROOT/priv/protocol/vectors"
