# Tasks

## 1. Canonical protocol schema and generated constants

- [x] 1.1 Create `priv/protocol/v4.json` defining magic, version 4, message types, opcodes, the 58 stable node-kind IDs with append-only rules, property tags 1–29 with payload types/encodings, field-mask bit rules, node-ID and FNV-1a layout-hash recipes, and size limits; verify a schema test asserts every `Dala.Ui.Component` entry has exactly one kind ID, tags are unique, and all references resolve
- [x] 1.2 Implement the `mix dala.protocol.gen` task that generates `lib/dala/ui/renderer/protocol.ex`, `native/dala_nif/src/protocol_generated.rs`, `ios/DalaProtocol.h`, and `android/src/main/java/com/example/dala/DalaProtocol.java`; verify running the task twice produces identical files and generated files are checked in
- [x] 1.3 Add a test that regenerates constants and fails when checked-in generated files are stale; verify the test passes and fails when a generated file is manually edited
- [x] 1.4 Add shared golden vectors in `priv/protocol/vectors/` (binary payload plus expected JSON) covering deep/wide trees, all 58 kinds, every property tag/type, all patch opcodes, and malformed inputs; verify an Elixir test validates vectors against the schema and expected data
- [x] 1.5 Rewrite `guides/binary_protocol.md` from the schema (v4 headers, node records, TLV properties, opcodes, masks, version rejection) and remove contradictory v3 tables; verify the guide's field sizes and opcode tables match generated constants and examples decode with the Elixir decoder

## 2. Elixir encoder, decoder, diff, and dispatch

- [x] 2.1 Rewrite `Dala.Ui.Renderer.Encoder` for v4 headers, node records with `layout_hash`, TLV properties, and canonical node kinds; fix `encode_tree_with_taps` recursive `node_count` and tap-handle accumulation; verify updated `test/dala/ui/renderer_encoder_test.exs` includes deep-tree count and multi-branch tap assertions
- [x] 2.2 Update encoder helpers (`encode_set_text`, `encode_patch_node`, `encode_set_style`, `encode_event`, `encode_register_string`) and `Dala.Ui.Diff` field masks to use the canonical u64 tag-bit mapping with full `update_props` fallback when a changed prop has no tag; verify `test/dala/diff_test.exs` and `test/dala/renderer_test.exs` cover extended props and masks
- [x] 2.3 Implement internal `Dala.Ui.Renderer.Decoder` v4 (full tree and patch opcodes, bounds-checked errors) as reference oracle; verify `mix test` decodes every golden vector and rejects truncated, unknown-opcode, and wrong-version fixtures without raising
- [x] 2.4 Update `Dala.Node.compute_layout_hash/1` to the canonical FNV-1a recipe; verify `test/dala/node_test.exs` and golden-vector hash assertions match Rust-computed hashes
- [x] 2.5 Fix `Dala.Ui.Renderer.render_patches/5`: initial/empty-tree render routes to full tree, `apply_patches` result is matched (`:ok` / `{:error, reason}`), and `:not_supported` or patch errors trigger a full-tree fallback while full-render errors propagate; verify `test/dala/renderer_test.exs` has mock-NIF cases for first render, patch success, not_supported, patch error, and fallback failure
- [x] 2.6 Align `Dala.Screen` render cycle and `render_fast/4` with the same encoding path and tap behavior; verify screen tests assert `set_root_binary` is called on first frame and `apply_patches` on subsequent frames

## 3. Rust decoder, tree model, and protocol NIFs

- [x] 3.1 Replace hard-coded protocol tables in `native/dala_nif/src/protocol.rs` with generated `protocol_generated.rs`; expand `tree::NodeKind` to all 58 kinds and `tree::Props` to the full canonical prop set; verify `cargo test` compiles and vector tests cover every kind and tag
- [x] 3.2 Implement a bounds-checked `Reader` returning `Result<_, ProtocolError>` and migrate all primitive/string/count reads; validate node/op counts, prop counts, lengths, child IDs, and trailing bytes; verify malformed/truncated tests cover each field and return errors without panics
- [x] 3.3 Rewrite full-tree decoding to recursively register all nodes with parent/child links and preserve kinds, props, and `layout_hash`; verify golden vectors and deep/wide tree tests pass under `cargo test`
- [x] 3.4 Rewrite patch-frame decoding for all v4 opcodes (`CREATE_NODE` subtree, `REMOVE`, `UPDATE`, `PATCH_NODE` u64 mask + TLV validation, `SET_TEXT`, `SET_STYLE`, `REGISTER_STRING`, `EVENT`, `REPLACE_NODE`) with exact `op_count` and no frame markers; verify per-opcode tests and patch vectors pass
- [x] 3.5 Make decoding/application transactional via a staged tree committed only after validation and platform success, and update Rust layout-hash computation to the canonical FNV-1a recipe; verify a failed mid-frame test leaves the previous tree intact and Rust hashes equal Elixir vector hashes
- [x] 3.6 Update `set_root_binary` and `apply_patches` NIFs for DirtyCpu scheduling, staged decode, platform dispatch outside the tree lock, and `{:error, reason}` failures; add `platform_apply_patches` with result propagation through `ios.rs`/`android.rs`; verify concurrent/reentrant lock tests pass in `cargo test`
- [x] 3.7 Compile `protocol_edge_tests.rs` as a real test module, convert stale v3 assertions to v4 expectations, and ensure it runs in `cargo test`; verify `cargo test --manifest-path native/dala_nif/Cargo.toml` lists and passes the edge tests

## 4. Native decoders and documentation

- [x] 4.1 Update `ios/DalaNode.m` for v4 headers, node records with `layout_hash`, TLV props, and all 58 kinds with explicit decode failure reporting; add a host-runnable ObjC decoder harness that consumes golden vectors; verify the harness passes all valid vectors and rejects malformed ones
- [x] 4.2 Implement v4 patch application on iOS in `DalaNode`/`DalaViewModel` (`applyPatches`) and update the Rust iOS bridge to return native success/failure; verify the iOS build path compiles the updated files and the patch vector harness passes
- [x] 4.3 Add `android/src/main/java/com/example/dala/DalaProtocol.java` v4 decoder and wire `DalaBridge.setRootFromBinary` to it with boolean success; implement `applyPatches` returning not-supported so the renderer falls back for now; add a host Java vector harness and verify it passes golden vectors and rejects malformed input
- [x] 4.4 Update `guides/render_engine.md` and `AGENTS.md` rule #11 for v4 encoding, revision of the render dispatch/fallback flow, and the native rebuild requirement; verify tables/snippets match schema and generated constants and no v3-only instructions remain

## 5. NIF bridge restoration, safety, and contract tests

- [x] 5.1 Audit `lib/dala/platform/native.ex` declarations against Rust exports, restore lost wrappers from `lib.rs.orig`/`lib.rs.bak` into domain modules, implement or delegate remaining declarations, and fix the `wakelock_enabled?` NIF export name; verify the contract test reports zero unlisted mismatches
- [x] 5.2 Add `test/dala/nif_bridge_contract_test.exs` checking Elixir names/arities against Rust NIF exports (including `name =`, `Env` parameters, and `cfg`-gated functions) with an explicit platform-fallback allowlist; verify a deliberate rename or deletion fails the test
- [x] 5.3 Remove committed `native/dala_nif/src/lib.rs.bak`, `lib.rs.orig`, and `lib.rs.rej`, and add a repository test rejecting those suffixes; verify the files are absent and the test passes
- [x] 5.4 Route CoreML/ONNX NIFs correctly: declare them on `Dala.Platform.Native`, make `Dala.Native` delegate with documented host fallbacks, and keep `Dala.ML.CoreML`/`Dala.ML.ONNX` return contracts; verify ML tests pass on host and the contract test covers those NIFs
- [x] 5.5 Remove `GLOBAL_ENV`/`ENV_INITIALIZED`/`cache_env` and the `Env<'static>` transmute, replacing native callback delivery with Rustler's owned-environment send path; verify `cargo test` and a grep check find no `static mut` or env transmute
- [x] 5.6 Remove bare `:error` returns from fallible bridge helpers (`term_or_error` and friends), standardize protocol/fallible NIFs on documented success values or `{:error, reason}`, and update Elixir callers/tests for error paths; verify `mix test` and `cargo test` pass malformed-input error tests
- [x] 5.7 Audit and annotate blocking NIFs with dirty schedulers, ensure shared locks are not held across native calls, and run `cargo fmt --manifest-path native/dala_nif/Cargo.toml -- --check` and `cargo clippy --manifest-path native/dala_nif/Cargo.toml -- -D warnings`; verify both pass

## 6. Integration verification and release notes

- [x] 6.1 Update `CHANGELOG.md` and the package version for the breaking v4 protocol change, documenting the native rebuild requirement; verify the entry names the version break, v4 schema, and restored NIFs
- [x] 6.2 Run full validation from a clean checkout: `mix format --check-formatted`, `mix credo --strict`, `mix test`, `cargo fmt -- --check`, `cargo clippy -- -D warnings`, `cargo test` in `native/dala_nif`, generated-file staleness test, and native vector harnesses; verify all pass
- [x] 6.3 Smoke-test the render path on an iOS simulator (first render sends full tree, subsequent update applies patch and state is confirmed via `Dala.Test.inspect/1`) and verify the Android target reports patch unsupported and the renderer takes the full-tree fallback without error

## Workflow follow-up

- Archive the change after the project's review requirements are satisfied.
