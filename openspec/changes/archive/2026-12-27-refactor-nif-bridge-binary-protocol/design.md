# Design

## Context

The current render pipeline has three independent implementations of one format: `Dala.Ui.Renderer.Encoder` (Elixir), `native/dala_nif/src/{protocol,tree}.rs` (Rust), and `ios/DalaNode.m` (Objective-C); Android's `DalaBridge.setRootFromBinary` is a logging stub. They disagree on node-kind numbering, whether full-tree nodes carry `layout_hash`, property tag meanings, and patch frame counting. `apply_patches` updates only the Rust retained tree and never reaches native UI. On the NIF side, `lib/dala/platform/native.ex` declares 116 functions while `lib.rs` exports 44; the missing implementations still exist in committed `lib.rs.bak`/`.orig` files, and `protocol_edge_tests.rs` is never compiled. A `static mut Env<'static>` cache and unwinding-prone unchecked indexing add safety hazards.

The constraint that shapes the approach: runtime and native bridge code ship together in a built app, so a coordinated wire-format break is acceptable when the version is explicit and old inputs fail loudly. Elixir render APIs are used by screens and tests, so their signatures and success return shapes should remain stable.

## Goals / Non-Goals

**Goals:**

- One authoritative protocol definition (headers, opcodes, node kinds, property tags, field masks) that generates constants for every language and is validated by shared golden vectors.
- A v4 wire format that is self-consistent, self-delimiting for properties, bounds-checked, and applied transactionally.
- End-to-end render dispatch that sends a full tree on initial render, applies patches on both retained tree and native UI, and falls back to full-tree rendering when patching is unavailable or fails.
- A NIF bridge whose Elixir declarations and Rust exports are verified in tests, whose callback/state path has no stale-term pointers, and whose blocking work does not stall BEAM schedulers.
- Rust edge tests compiled and run, and temporary patch artifacts removed.

**Non-Goals:**

- Building the Android Jetpack Compose renderer integration (currently tracked separately); Android gains a tested protocol decoder and capability reporting, not a UI renderer.
- Redesigning the public `Dala.Renderer` / `Dala.Ui.Renderer` call signatures or the `Dala.Node` authoring API.
- Adding new component kinds or changing the UI component catalog.
- Reworking unrelated `dala_gpu` or `dala_onnx` crates.

## Decisions

### Canonical protocol schema with generated constants and shared vectors
Use a language-neutral JSON schema at `priv/protocol/v4.json` for magic, version, message types, opcodes, node-kind IDs, property tags/types, field-mask mapping, and hashing rules. A `mix dala.protocol.gen` task generates:
- `lib/dala/ui/renderer/protocol.ex` (Elixir constants/lookup tables),
- `native/dala_nif/src/protocol_generated.rs` (Rust constants and tag-to-type table),
- `ios/DalaProtocol.h` (Objective-C constants),
- `android/src/main/java/com/example/dala/DalaProtocol.java` (Java constants).

Generated files are checked in; a test runs generation and fails if files are stale. Golden-vector fixtures in `priv/protocol/vectors/` (binary payloads plus expected JSON) are consumed by Elixir, Rust, and host-run native decoder tests.

Node-kind IDs preserve the existing catalog-derived alphabetical IDs 0–57 (matching Elixir and iOS today) and are append-only; new catalog components get new appended IDs. A parity test ensures every `Dala.Ui.Component` entry has exactly one stable kind ID.

Alternative considered: keeping hand-written tables plus parity assertions. Rejected because four copies already drifted; generation removes the chance of silent renumbering.

### Wire format v4
Header (little-endian everywhere):
```
[magic u16 = 0xDAA1][version u16 = 4][flags u16][msg_type u8][reserved u8][count u32]
```
`msg_type` is `1` for full tree (`count = node_count`) and `2` for patch frame (`count = op_count`).

Node record, emitted preorder (parent then child records):
```
[u64 id][u8 kind][u64 layout_hash][u16 prop_count][props...]
[u32 child_count][u64 child_id × child_count][child records...]
```
Each property is TLV: `[u8 tag][u16 byte_len][payload bytes]`. The schema defines payload encoding per tag (UTF-8 string, little-endian f32/i32/u64, bool byte, enum byte, JSON UTF-8 arrays); unknown tags are skipped by length. Existing tags 1–29 keep their current meanings; later additions append. The legacy v3 "interned string" tags 13–16 are dropped and string interning moves to reserved tag range `0x80+` and opcode `0x05` (optional, unused by the encoder initially).

Patch frame opcodes (no `FRAME_BEGIN`/`FRAME_END` markers; `op_count` counts exactly the opcodes present):
- `0x01 CREATE_NODE [u64 parent][u32 index][node record with subtree]`
- `0x02 REMOVE [u64 id]`
- `0x03 UPDATE [u64 id][u16 prop_count][props...]` (replace all props)
- `0x04 PATCH_NODE [u64 id][u64 field_mask][u16 prop_count][props...]` where mask bit `tag-1` must equal the set of tags present
- `0x05 REGISTER_STRING [u16 id][u16 len][bytes]`
- `0x06 SET_TEXT [u64 id][u16 len][bytes]`
- `0x07 SET_STYLE [u64 id][u16 prop_count][props...]` (merge present props)
- `0x08 EVENT` (existing event envelope, not part of render tree updates)
- `0x09 REPLACE_NODE [u64 id][node record with subtree]` (replace in place, preserving parent/index)

`layout_hash` is defined by one canonical 64-bit FNV-1a recipe over kind + layout-relevant props + child count, specified in the schema and implemented identically in Elixir and Rust (and native if it recomputes). Golden vectors pin the exact values. Node IDs remain SHA-256 first 8 bytes of the UTF-8 id string, as today.

Rust's retained-tree model is expanded to cover all 58 `NodeKind` variants and the full canonical property set (typed fields for known tags; unknown tags are skipped rather than stored), so Rust-decoded vectors can be compared against the expected JSON. Elixir gets an internal v4 reference decoder used by tests and vector generation.

Alternative considered: keeping v3 and only patching mismatched sides. Rejected because the conflicting tag table, missing layout hash, and ambiguous frame count require wire changes; a new version makes mismatches explicit instead of silently misdecoding old payloads.

### Bounds-checked transactional decoding
Replace the ad-hoc `read_*` helpers with a `Reader` that returns `Result` on every read and validates counts/lengths against remaining bytes (including child count, prop count, string lengths, node/op count, and duplicate child IDs where relevant). Decode full trees and patch frames into a staged tree (clone/rebuild) and only replace `TREE` after the whole payload validates; `apply_patches` additionally calls the platform bridge before committing the staged tree. Malformed input returns `{:error, reason}` to Elixir, never a panic or partial mutation. Native decoders mirror these checks.

### Render dispatch: full tree first, patches with fallback
- `render_patches(nil, new_tree, ...)` (no retained tree) routes through the full-tree `render/4` path instead of emitting a rootless replace patch.
- Patch path encodes the frame and calls `apply_patches`; success remains `:ok`; failure returns `{:error, reason}` (never bare `:error`). The renderer checks the result, not `function_exported?/3` (which was always true because the stub exists).
- On `{:error, :not_supported}` or another patch-apply failure, the renderer logs and performs a full-tree render; if that also fails, the error propagates. The retained `last_tree` in `Dala.Screen` is updated from the tree actually rendered.
- Rust `apply_patches` stages the decoded tree, calls `platform_apply_patches(bytes)` outside the tree lock, and commits only on platform success; `set_root_binary` decodes/validates before handing bytes to the platform and returns errors instead of silently ignoring them.
- Native platform entry points report success/failure: iOS `setRootFromBinary`/`applyPatches` return `BOOL`/error; Android `DalaBridge` methods return success; Android returns `not_supported` for patch application (no Compose integration), triggering the full-tree fallback path.
- Fix `encode_tree_with_taps` so declared `node_count` tracks total nodes recursively and tap handles accumulate across all branches; `render/4` and `render_fast/4` use the same encoding path and tap behavior.

### NIF bridge restoration and modularization
Recover the lost NIF wrappers from `lib.rs.orig`/`lib.rs.bak` (tracked in git history) and split `lib.rs` into domain modules (render/protocol, device, permissions, media, storage, platform, ML) while keeping one Rustler module `Elixir.Dala.Platform.Native`. Wrappers that never existed must either delegate to existing `ios.rs`/`android.rs`/`common.rs` platform functions or be explicitly listed as platform fallbacks returning `:not_supported`/documented defaults. `wakelock_enabled` exports under the Elixir name `wakelock_enabled?` via Rustler's NIF name attribute (public Elixir API unchanged). CoreML/ONNX NIFs stay in the single crate module; `Dala.Native` becomes an explicit facade that calls `Dala.Platform.Native` when loaded and preserves its documented `:not_supported` fallbacks otherwise, so `Dala.ML.CoreML`/`Dala.ML.ONNX` reach the Rust implementations on device.

Add `test/dala/nif_bridge_contract_test.exs` that extracts Elixir declarations (names and arities) and Rust `#[rustler::nif]` exports (handling `name = "..."`, `Env` parameters, and `cfg`-gated functions), and fails on any undeclared/unexported mismatch except entries in an explicit platform-fallback allowlist. A companion test rejects `.bak`, `.orig`, `.rej` files.

### Safe callback state, scheduling, and result contracts
Remove `GLOBAL_ENV`/`ENV_INITIALIZED`/`cache_env` and the `Env<'static>` transmute. Callback registration stores the target BEAM process in an owned, thread-safe form and native threads deliver messages through Rustler's owned-environment send path. Tree/protocol NIFs (`set_root_binary`, `apply_patches`) and other blocking platform calls are annotated `schedule = "DirtyCpu"`, and the retained-tree mutex is never held while calling into native code. Fallible NIFs use `:ok`/`{:ok, value}` success contracts (unchanged where already public) and `{:error, reason}` for failures; `term_or_error` no longer collapses failures to a bare `:error`.

### Native decoder parity and tests
iOS `DalaNode.m`/`DalaViewModel.swift` are updated for v4 headers, node records with `layout_hash`, TLV props, all 58 kinds, and patch ops; decoding returns errors instead of `nil` silently. Android gets a pure `DalaProtocol.java` decoder for the same v4 payloads, wired into `DalaBridge.setRootFromBinary` to validate/decode (Compose rendering remains out of scope). Native parsers are kept free of UI-framework dependencies so host test harnesses can run the shared golden vectors; `protocol_edge_tests.rs` is moved under `#[cfg(test)] #[path = "..."] mod` so `cargo test` compiles and runs it.

## Risks / Trade-offs

- **Wire break breaks mixed builds** → version 4 is explicit; decoders reject non-v4 with a version error; release notes/CHANGELOG call out native rebuild requirement (`mix dala.deploy --native`).
- **Four implementations still drift despite generation** → generated constants cover tables; shared golden vectors cover decode behavior; staleness check fails CI when schema/generated files diverge.
- **Restoring 88 NIFs may reintroduce stale code** → restore by domain, audit against existing platform functions, run contract test plus clippy/rustfmt and target builds; anything not really implemented is an explicit fallback, not a silent stub.
- **Transactional clone cost on large trees** → acceptable for render frames (typically small); if profiles show cost, optimize with copy-on-write/undo log later without changing the protocol.
- **Native patch application bugs can desync UI** → Rust stages and validates before platform call; any native failure returns an error and triggers a full-tree render, which is the recovery path.
- **Layout hash algorithm change affects existing hash comparisons** → tests only assert equality/difference semantics; shared vectors pin new values and both implementations update together.

## Migration Plan

1. Land schema, generator, and golden vectors first; regenerate constants and update Elixir/Rust/native decoders in lockstep with tests.
2. Switch render dispatch to full-tree-first with fallback; update `Dala.Screen` first-render expectations and tests.
3. Restore/organize NIF exports, fix `wakelock_enabled?` and ML module routing, remove `.bak`/`.orig`/`.rej`, wire edge tests into `cargo test`.
4. Bump the package version and update `guides/binary_protocol.md`, `guides/render_engine.md`, `AGENTS.md`, and CHANGELOG with the v4 breaking change and native rebuild requirement.
5. Rollback is a normal release revert: apps bundle runtime and native bridge together, so reverting both restores v3 behavior against its own native decoder copy.
