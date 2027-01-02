#!/usr/bin/env bash
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
cd "$ROOT"

# Host-runnable Android checks (no device/emulator required).
bash android/tests/run_protocol_harness.sh

# Optional Kotlin/Compose compile check when Gradle is available.
if [ -x "./gradlew" ]; then
  ./gradlew -p android :compileDebugKotlin
elif command -v gradle >/dev/null 2>&1; then
  gradle -p android :compileDebugKotlin
else
  echo "android compose compile check: skipped (gradle/gradlew not available); JVM host harnesses passed"
fi
