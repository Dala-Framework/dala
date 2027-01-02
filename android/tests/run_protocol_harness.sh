#!/usr/bin/env bash
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
OUT="${TMPDIR:-/tmp}/dala_java_harness"
rm -rf "$OUT"
mkdir -p "$OUT"
javac -Xlint:all -Werror -d "$OUT" \
  "$ROOT/android/src/main/java/com/example/dala/DalaProtocol.java" \
  "$ROOT/android/src/main/java/com/example/dala/DalaBinaryProtocol.java" \
  "$ROOT/android/src/main/java/com/example/dala/DalaUiPipeline.java" \
  "$ROOT/android/src/main/java/com/example/dala/DalaComposeModel.java" \
  "$ROOT/android/src/main/java/com/example/dala/DalaBleState.java" \
  "$ROOT/android/src/main/java/com/example/dala/DalaWifiState.java" \
  "$ROOT/android/src/main/java/com/example/dala/DalaMotionState.java" \
  "$ROOT/android/src/main/java/com/example/dala/DalaNfcParser.java" \
  "$ROOT/android/src/test/java/com/example/dala/DalaBinaryProtocolHarness.java" \
  "$ROOT/android/src/test/java/com/example/dala/DalaUiPipelineHarness.java" \
  "$ROOT/android/src/test/java/com/example/dala/DalaComposeModelHarness.java" \
  "$ROOT/android/src/test/java/com/example/dala/DalaBleStateHarness.java" \
  "$ROOT/android/src/test/java/com/example/dala/DalaWifiStateHarness.java" \
  "$ROOT/android/src/test/java/com/example/dala/DalaMotionStateHarness.java" \
  "$ROOT/android/src/test/java/com/example/dala/DalaNfcParserHarness.java"
java -cp "$OUT" com.example.dala.DalaBinaryProtocolHarness "$ROOT/priv/protocol/vectors"
java -cp "$OUT" com.example.dala.DalaUiPipelineHarness "$ROOT/priv/protocol/vectors"
java -cp "$OUT" com.example.dala.DalaComposeModelHarness
java -cp "$OUT" com.example.dala.DalaBleStateHarness
java -cp "$OUT" com.example.dala.DalaWifiStateHarness
java -cp "$OUT" com.example.dala.DalaMotionStateHarness
java -cp "$OUT" com.example.dala.DalaNfcParserHarness
