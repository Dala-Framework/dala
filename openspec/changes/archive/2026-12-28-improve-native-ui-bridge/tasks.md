# Tasks

## 1. Protocol v5 schema and generated constants

- [x] 1.1 Add `priv/protocol/v5.json` defining the 20-byte header with `render_gen`, per-node `event_bindings` section, `update_events` opcode (10), and the canonical `event_kinds` table; verify `mix dala.protocol.gen` regenerates Elixir/Rust/ObjC/Java constants with no manual diffs and the protocol parity test passes.
- [x] 1.2 Implement v5 encoding/decoding in `lib/dala/ui/renderer/{encoder,decoder,protocol}.ex` for event bindings, event kinds, render generation, `update_events`, and explicit v4 rejection; verify `mix test test/dala/ui/renderer test/dala/protocol` covers round-trip, truncation, stale generation, and malformed frames.
- [x] 1.3 Implement v5 decoder/applier and retained-tree bindings/generation in `native/dala_nif/src/{protocol,tree,lib}.rs`; verify `cargo test -p dala_nif` covers full tree, patch ops, all event kinds, and bounds/transactional edge cases.
- [x] 1.4 Replace/add v5 golden vectors in `priv/protocol/vectors/` and update the Rust, Objective-C (`ios/tests`), and JVM (`android/tests`) harnesses; verify every harness script exits successfully and all four implementations decode identical tree/registration/generation results.
- [x] 1.5 Update `guides/binary_protocol.md` for v5 header, event bindings, `update_events`, event kinds, generation rules, and v4 rejection; verify the documented wire fields match `priv/protocol/v5.json` and the generated constants.

## 2. Rust NIF event transport, render ordering, and FFI ownership

- [x] 2.1 Replace the `TAP_HANDLES` handle vector and `OwnedEnv`/`SavedTerm` per-handler storage in `native/dala_nif/src/common.rs` with generation tracking plus dispatcher-pid-only event transport; verify `cargo test -p dala_nif` covers callback payload construction, invalid/stale event drops, and concurrent dispatch without panics.
- [x] 2.2 Implement the typed C ABI event senders (`void`, `string`, `bool`, `double`, `json`) and `component_event` in `native/dala_nif/src/ffi.rs` with safe JSON-to-term decoding and no runtime atom creation; verify FFI unit/host tests cover typed payloads, malformed JSON/UTF-8, and unknown handles.
- [x] 2.3 Replace `register_tap/1`, `clear_taps/0`, `set_taps/1` with dispatcher/render-generation NIF declarations in `lib/dala/platform/native.ex`, `test/support/native_stub.ex`, and test mocks; verify `mix test test/dala/nif_bridge_contract_test.exs test/dala/platform_native_coverage_test.exs` passes with the new declarations.
- [x] 2.4 Add a `RENDER_LOCK` serializing full-tree/patch NIF calls end to end and enforce generation monotonicity/transactional tree commit without holding locks across platform calls or callback sends; verify Rust concurrency/ordering tests and a fallback test for failed platform apply pass.
- [x] 2.5 Remove duplicate/no-op `dala_send_*`/`dala_deliver_*` stubs from `native/dala_beam/src/header.rs` and any duplicate declarations in `android/jni/rust`, and centralize the C ABI declarations used by iOS/Android; verify the extended `nif_bridge_contract_test` fails on injected duplicate/no-op symbols and passes on the real tree, and `cargo build --workspace` succeeds.
- [x] 2.6 Update `guides/render_engine.md` (or the relevant NIF/bridge guide) to describe dispatcher-only event transport, generation checks, typed senders, and single symbol ownership; verify examples and symbol names match the implementation.

## 3. Elixir event registry, canonical delivery, and legacy shim

- [x] 3.1 Implement `Dala.Ui.EventRegistry` (per-render registry, monotonic non-reusable `reg_id` allocation, `Address`/`Target` resolution, removal on render replacement/teardown); verify unit tests cover target forms, unique IDs across renders, stale/missing ID drop, and screen termination cleanup.
- [x] 3.2 Wire the registry and render generation through `Dala.Ui.Renderer`/`Dala.Screen.Screen` so full trees and patch frames carry event bindings and register/diff them for inserted, replaced, changed, and removed nodes without per-handler NIF calls; verify renderer/render-pipeline tests cover full-tree and patch registration updates.
- [x] 3.3 Route `{:dala_native_event, reg_id, kind, payload}` through the screen to canonical `{:dala_event, %Address{}, event, payload}` delivery and default screens/components to `handle_event/4` (with clear unhandled error); verify screen/component tests cover canonical tap/change/gesture/scroll/compose/select payloads and staleness.
- [x] 3.4 Add the opt-in `event_delivery: :legacy` shim translating canonical envelopes to legacy `handle_event/3` shapes (tap/change/list select/focus/blur/submit/select/compose/scroll/gestures) with single delivery; verify tests prove no double delivery and each translated shape matches `guides/events.md`.
- [x] 3.5 Harden `Dala.Ui.NativeView.Server` and component handle lifecycle: safe payload decoding (`Jason.decode`, no atom creation), monotonic component handles, malformed/unmounted event handling, and cleanup; verify component tests cover valid/malformed payloads, unknown events, unmount races, and handle release.
- [x] 3.6 Update `Dala.Test` tap/change helpers, existing screens/tests/examples, and `guides/events.md`, `guides/event_model.md`, `guides/event_audit.md` to the canonical `handle_event/4` + legacy shim reality; verify the docs' examples compile/run in tests and `mix test` for event/screen suites passes.

## 4. iOS native bridge (v5 bindings, lossless updates)

- [x] 4.1 Update Objective-C/Swift constants and decoding (`ios/DalaProtocol.h`, `ios/DalaBinaryProtocol.m`, `ios/DalaNode.m`) for v5 event bindings, all event kinds, generation, and patch `update_events`; verify the iOS host protocol harness passes v5 vectors and edge cases.
- [x] 4.2 Wire every supported event binding in `DalaNode.m`/`DalaRootView.swift` to the typed FFI senders (`void`/`string`/`bool`/`double`/`json`) and release callbacks on node replacement/removal; verify host build compiles and a protocol/binding harness covers event kind mapping.
- [x] 4.3 Replace `DalaViewModel`'s 16 ms drop throttle with a generation-checked, ordered, coalescing main-thread apply pipeline (decode/validate off-main, apply pending frames in order, skip stale generations, no `DispatchQueue.main.sync` from NIF threads); verify iOS build/tests cover rapid-update convergence, stale rejection, and patch-failure fallback.
- [x] 4.4 Update iOS bridging-header/FFI declarations and `ios/tests/run_protocol_harness.sh` for v5; verify harness runs clean and no removed symbol is referenced by iOS sources.

## 5. Android Compose renderer, v5 patches, and event wiring

- [x] 5.1 Configure the Android library module for Kotlin + Jetpack Compose (Compose BOM/Material3) in `android/src/main/build.gradle`; verify the module configuration/build compiles with the available Android toolchain (or document and run the project's Android build task once SDK is available).
- [x] 5.2 Implement v5 full-tree decode, patch application (all ops incl. `update_events`), retained tree/bindings, and generation checks in `android/src/main/java/com/example/dala/DalaBinaryProtocol.java` and `DalaBridge.java` (remove "not supported" fallback); verify `android/tests/run_protocol_harness.sh` covers v5 vectors, patch application, stale/truncated frames, and transactional failure.
- [x] 5.3 Add the Compose renderer sources under `android/src/main/java/com/example/dala/` rendering every catalog component kind from the retained v5 tree and applying full-tree/patch updates through a coalescing main-thread state pipeline; verify host/JVM model tests cover tree-to-state mapping and Compose build compiles.
- [x] 5.4 Wire Compose component interactions (tap/change/focus/blur/submit/select/compose/gestures/scroll) to the typed JNI event senders and component event handles, with cleanup on node removal; verify binding tests/harness cover each event kind and JNI declarations match the Rust ABI.
- [x] 5.5 Update Android entry-point/protocol docs (if present in this repo) and `android/tests` harness instructions for v5; verify documented harness command runs successfully.

## 6. Cross-platform integration and device verification

- [x] 6.1 Run full host verification: `mix format --check-formatted`, `mix credo --strict`, `mix test`, `cargo test --workspace`, and both protocol harness scripts; verify all pass and record any environment-skips explicitly.
- [x] 6.2 Update `CHANGELOG.md` and `AGENTS.md` rule #11 (protocol v5, 20-byte header, event bindings, canonical event handling, typed FFI senders, Android Compose renderer); verify references match the implemented code and generated protocol.
- [x] 6.3 Verify on iOS simulator/device and Android emulator/device: initial full render, incremental patches, rapid render convergence, stale-generation rejection, tap/change/select/gesture/scroll/compose events, native_view component event, and unmount teardown race; record commands and observed results in `docs/device_verification_runs/` and verify the checklist is complete.

## Workflow follow-up

- Archive this change once review requirements are satisfied and verification results are recorded.
- Propagate protocol v5 and canonical `handle_event/4` (or legacy opt-in) guidance to generated app templates in `dala_new` and any deploy/native-build assumptions in `dala_dev`.
