# Proposal

## Why

The UI render path depends on a hand-maintained binary protocol and NIF boundary duplicated across Elixir, Rust, and the native iOS/Android bridges. Those copies have drifted into incompatible states: Elixir encodes 58 node kinds and property tags 1–29 while Rust decodes 47 kinds and a conflicting tag table; Rust full-tree decoding expects a `layout_hash` the encoder never writes and drops every child node; patch frames disagree on whether frame markers count toward `patch_count`; `apply_patches` never reaches the native UI and Android's binary entry point only logs. At the same time, `Dala.Platform.Native` declares 116 NIFs while the crate exports 44, so most bridge calls raise `:nif_not_loaded` on device, and the Rust edge-case tests are committed but never compiled or run. Rendering and device APIs are silently failing instead of failing loudly.

## What Changes

- Establish a single canonical, versioned binary protocol definition (v4) shared by Elixir, Rust, and native decoders: headers, opcodes, node-kind IDs, property tags/types, layout hashes, and patch frame semantics. Generate or cross-check constants from that definition and update the protocol/render guides to match it.
- **BREAKING**: replace the inconsistent v3 wire format with v4. Node records carry `layout_hash` consistently, property encoding is self-delimiting so unknown tags can be skipped, frame op counts describe actual opcodes, and decoders reject malformed/truncated input with structured errors instead of panicking or silently desynchronizing. Runtime and native bridges must be rebuilt together; Elixir public render APIs keep their current signatures.
- Fix encoder defects in `Dala.Ui.Renderer.Encoder`: correct full-tree `node_count` and tap-handle accumulation in the tapped encoding path, align field masks with the canonical property table, and make patch ops carry enough node data for inserted/replaced subtrees.
- Fix the render dispatch path: initial render emits a full tree, patches are applied transactionally to both the retained Rust tree and the platform UI, and platforms without patch application fall back to a full render.
- Reconcile the NIF bridge: restore missing NIF exports declared by Elixir, fix the `wakelock_enabled?` name mismatch, route CoreML/ONNX NIFs to the module callers actually use, replace the unsafe `static mut Env` callback cache, annotate blocking NIFs with the appropriate scheduler, and standardize fallible protocol NIF results.
- Remove committed `lib.rs.bak`, `lib.rs.orig`, and `lib.rs.rej` artifacts; wire Rust edge tests into `cargo test`; add cross-language golden-vector tests, native decoder tests, and an Elixir-declaration ↔ Rust-export parity test.

## Capabilities

### New Capabilities

- `nif-bridge`: contract between Elixir NIF modules and the Rust crate — declaration/export parity, safe shared state and callback delivery, scheduler and error conventions, and build/test hygiene.
- `ui-binary-protocol`: canonical versioned wire format for full trees and patch frames — node-kind and property encoding, framing, cross-language decode parity, malformed-input handling, and platform application/fallback.

### Modified Capabilities

None.

## Impact

- Elixir: `lib/dala/ui/renderer.ex`, `lib/dala/ui/renderer/encoder.ex`, `lib/dala/ui/diff.ex`, `lib/dala/screen/screen.ex`, `lib/dala/platform/native.ex`, `lib/dala/native.ex`, `lib/dala/ml/{core_ml,onnx}.ex`.
- Rust: `native/dala_nif/src/{lib,protocol,tree,common,ios,android}.rs`; new canonical protocol definition/generation and parity tests; removal of `.bak`/`.orig`/`.rej` files.
- Native bridges: `ios/DalaNode.m`, `ios/DalaViewModel.swift`, `android/src/main/java/com/example/dala/DalaBridge.java` (and any Kotlin/Java decoder) updated for v4 and patch application.
- Documentation: `guides/binary_protocol.md`, `guides/render_engine.md`, and `AGENTS.md` binary-protocol notes.
- Tests and tooling: `test/dala/ui/renderer_encoder_test.exs`, `test/dala/renderer_test.exs`, Rust protocol/edge tests, native decoder tests, and a Cargo test invocation in project validation.
