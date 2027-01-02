# Android protocol + UI pipeline host tests

The Android native protocol/state layer is pure Java so it can be compiled and
run on a host JVM without an emulator or the Android SDK:

```bash
bash android/tests/run_protocol_harness.sh
```

This runs:

1. `DalaBinaryProtocolHarness` — validates every v5 golden vector in
   `priv/protocol/vectors/` (full trees with event bindings and generation,
   patch frames including `update_events`, malformed/stale/truncated frames,
   and patch application from a base tree).
2. `DalaUiPipelineHarness` — verifies the coalescing main-thread render
   pipeline (`DalaUiPipeline`): generation ordering, stale full-tree/patch
   rejection, transactional patch failure, single drain for coalesced bursts,
   and `DalaComposeModel` tree/event mapping used by the Compose renderer.

The Compose renderer sources live under
`android/src/main/java/com/example/dala/` (`DalaComposeRenderer.kt`,
`DalaUiState.kt`) and use protocol v5 retained trees published through
`DalaBridge.setUiListener` / `DalaUiPipeline`. The Android library module is
configured for Kotlin + Jetpack Compose in `android/src/main/build.gradle`.


## Host verification

Run all host-verifiable Android/iOS/Rust/Elixir checks (no device/hardware):

```bash
bash scripts/run_host_verification.sh
```

Android JVM harnesses compile with `javac -Xlint:all -Werror` and are run by `bash android/tests/run_protocol_harness.sh`.
