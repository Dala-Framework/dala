# Proposal

## Why

The native Android and iOS layers implement the UI renderers, platform-service bridges (WiFi, Bluetooth, Motion, NFC), and embedded BEAM launchers, but several correctness defects currently fail silently at runtime: typed widget values are dropped by protocol v5, SwiftUI diffing can skip prop changes, Compose renders multiple catalog components as placeholders or no-ops, native platform callbacks are missing or unsafe, and both launchers can construct invalid startup state. Existing host harnesses only exercise narrow protocol parsing, so these defects are not caught before device runs.

## What Changes

- Extend protocol v5 property handling so widget `value` / `selected_value` round-trips strings, booleans, numbers, and other scalar widget values through the Elixir encoder, Rust decoder/retained tree, Android decoder, and iOS node parser, with golden vectors covering typed values and patch masks.
- Correct native UI rendering parity on both platforms: ensure SwiftUI node equality and state updates reflect every encoded prop/child/event change, decode all property payload types, and handle every node kind; replace Compose no-op styles, placeholder widgets, incorrect picker/dropdown/slider/date/time renderings, and incomplete prop/event mappings with working catalog support or explicit documented platform limitations.
- Harden native platform services (WiFi, Bluetooth LE, Motion, NFC) across Android `DalaBridge` and the iOS Objective-C managers: deterministic state and lifecycle, thread-safe callbacks, generation-guarded scan timeouts, GATT status/write/subscription handling, safe JSON/NDEF payloads, combined and interval-accurate motion samples with Unix-ms timestamps, safe stop/cleanup paths, and delivery of every documented `{:wifi, ...}`, `{:bluetooth, ...}`, `{:motion, ...}`, and `{:nfc, ...}` event to Elixir from both platforms.
- Harden embedded BEAM startup on iOS (`dala_beam_ios.rs`) and Android (`android/jni/rust/src/lib.rs`): valid argv/env construction, checked path and bridge initialization inputs, idempotent startup, symlink-safe runtime setup, and surfaced startup diagnostics instead of panics, silent no-ops, or malformed launches.
- Add executable host regression coverage for the affected native logic: JVM tests for `DalaBridge`, `DalaBinaryProtocol`, and Compose model/renderer helpers; Swift/ObjC compile checks with warnings treated as errors plus protocol/manager/node tests; and launcher contract/unit tests. Update the device verification matrix/runbook where native defects require device re-verification.

## Capabilities

### New Capabilities

- `native-platform-services`: cross-platform native bridge contract for WiFi, Bluetooth LE, Motion, and NFC, covering lifecycle/state safety, payload decoding and formatting, documented event shapes, and native-to-BEAM callback delivery on iOS and Android.
- `embedded-beam-runtime-startup`: embedded BEAM launcher/bootstrap contract for iOS and Android, covering argument/environment construction, runtime path resolution and validation, bridge/JNI initialization, idempotent startup, and failure diagnostics.

### Modified Capabilities

- `ui-binary-protocol`: widget value property supports typed scalar values consistently across the canonical protocol definition, Elixir encoder, Rust and native decoders, patch application, and golden vectors.
- `ui-component-platform-support`: native renderers must implement catalog component props, styling, state synchronization, and interactions without silent no-ops or placeholders, with iOS and Android parity or an explicit documented platform limitation.
- `device-feature-verification`: regression coverage must execute native bridge, renderer, platform-manager, and launcher code in host test suites, and native compile checks must fail on warnings that previously masked defects.

## Impact

- `dala` protocol/runtime: `priv/protocol/v5.json`, `priv/protocol/vectors/`, `lib/dala/ui/renderer/{encoder,protocol}.ex`, `native/dala_nif/src/{protocol,protocol_generated,callbacks,android,ios,lib}.rs`, and Rust protocol edge tests.
- Android native layer: `android/src/main/java/com/example/dala/{DalaBridge.java,DalaComposeRenderer.kt,DalaComposeModel.java,DalaBinaryProtocol.java,DalaProtocol.java}` plus JVM host tests under `android/src/test/` and `android/tests/`.
- iOS native layer: `ios/DalaRootView.swift`, `ios/DalaViewModel.swift`, `ios/DalaNode.{h,m}`, `ios/DalaBluetoothManager.*`, `ios/DalaMotionManager.*`, `ios/DalaNFCManager.*`, and host harnesses under `ios/tests/`.
- Embedded launchers: `ios/rust/src/dala_beam_ios.rs` and `android/jni/rust/src/lib.rs` with host-level tests/contract checks.
- Documentation: `guides/binary_protocol.md`, `guides/media_runtime.md` or relevant platform-service guides, and device verification matrix/runbook updates.
- Explicitly excluded: native build-script target/environment selection, OTP runtime tarball publishing, and new catalog component definitions; these remain owned by `improve-native-build-scripts` or other changes.
