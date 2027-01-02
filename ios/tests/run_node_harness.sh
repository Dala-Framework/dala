#!/usr/bin/env bash
# Host Objective-C DalaNode typed-decoding / equality harness.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
OUT="${TMPDIR:-/tmp}/dala_node_harness"
mkdir -p "$OUT"
clang -fobjc-arc -fmodules -framework Foundation \
  -I "$ROOT/ios" \
  "$ROOT/ios/DalaBinaryProtocol.m" \
  "$ROOT/ios/DalaNode.m" \
  "$ROOT/ios/tests/dala_node_harness.m" \
  -o "$OUT/harness"
(cd "$ROOT" && "$OUT/harness")
