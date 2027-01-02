#!/usr/bin/env bash
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"

echo "== Elixir protocol tests =="
mix test test/dala/protocol test/dala/ui/renderer_scalar_test.exs test/dala/ui/renderer_encoder_test.exs

echo "== Rust protocol/callback tests (warnings denied) =="
(cd native/dala_nif && RUSTFLAGS="-D warnings" cargo test --lib)

echo "== Rust launcher tests (warnings denied) =="
(cd native/dala_beam && RUSTFLAGS="-D warnings" cargo test)

echo "== Android JVM host harnesses (javac -Xlint:all -Werror) =="
bash android/tests/run_protocol_harness.sh

echo "== iOS host harnesses =="
bash ios/tests/run_protocol_harness.sh
bash ios/tests/run_node_harness.sh
bash ios/tests/run_ble_state_harness.sh
bash ios/tests/run_motion_state_harness.sh
bash ios/tests/run_nfc_payload_harness.sh
bash ios/tests/run_swift_typecheck.sh

echo "host verification: all passed"
