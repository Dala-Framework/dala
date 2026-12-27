#!/usr/bin/env bash
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
OUT="${TMPDIR:-/tmp}/dala_java_harness"
rm -rf "$OUT"
mkdir -p "$OUT"
javac -d "$OUT" \
  "$ROOT/android/src/main/java/com/example/dala/DalaProtocol.java" \
  "$ROOT/android/src/main/java/com/example/dala/DalaBinaryProtocol.java" \
  "$ROOT/android/src/test/java/com/example/dala/DalaBinaryProtocolHarness.java"
java -cp "$OUT" com.example.dala.DalaBinaryProtocolHarness "$ROOT/priv/protocol/vectors"
