# Render Engine Deep Dive

Use this guide for the runtime render flow (how `Dala.Ui.Renderer` prepares, encodes, and sends UI updates).

**Role in the docs:** runtime flow overview. For field-by-field wire format, see [binary_protocol.md](binary_protocol.md). For an end-to-end implementation walkthrough, see [ui_render_pipeline.md](ui_render_pipeline.md).

## Overview

Dala's render engine transfers UI trees and incremental updates from Elixir (BEAM) to native platforms (iOS/Android) using **binary protocol v5**. The wire format is defined once in `priv/protocol/v5.json`; see [Binary Protocol](binary_protocol.md) for the full field-by-field specification.

All protocol versions and native bridges must be built together. Old v4 payloads are rejected with an explicit unsupported-version error; native apps must be rebuilt after upgrading (`mix dala.deploy --native`).

## Architecture

```
Elixir (Dala.Ui.EventRegistry + Dala.Ui.Renderer)
    ↓ 1. Build tree (Dala.Node structs)
    ↓ 2. Allocate monotonic render generation + reg_ids; resolve event targets
    ↓ 3. Encode v5 binary (encode_tree/2 or encode_frame/2; per-node event bindings)
    ↓ 4. Call NIF set_root_binary/1 or apply_patches/1 (single serialized render lock)
    ↓
Rust NIF (dala_nif)
    ↓ 5. Zero-copy binary access (Rustler Binary<'a>)
    ↓ 6. Bounds-checked, generation-checked, transactional v5 decode/applier
    ↓ 7. Hand binary to native bridge without holding the tree lock
    ↓
Native Bridge (Objective-C/Swift / Java/Compose)
    ↓ 8. Decode v5 / apply patches / maintain retained tree + event bindings
    ↓ 9. Update UI tree on main thread with lossless coalescing
    ↓
SwiftUI / Jetpack Compose
    ↓ 10. Render to screen; typed FFI senders deliver {:dala_native_event, reg_id, kind, payload}
```

## Render Dispatch

`Dala.Ui.Renderer` sends a full tree for the first render and incremental patches afterward.

### `render/4` — Full Tree

```elixir
def render(tree, platform, nif \\ Dala.Platform.Native, transition \\ :none) do
  # Event props are prepared into per-node event bindings with monotonic reg_ids.
  nif.set_transition(transition)
  nif.set_event_dispatcher(self())
  node = to_node(tree, "root")
  binary = Encoder.encode_tree(node, generation)
  nif.set_root_binary(binary)
end
```

`render_fast/4` uses the same encoding path and event binding behavior. There are no per-handler NIF calls and no `clear_taps` step: registrations are generation-scoped and replaced atomically by each frame.

### `render_patches/5` — Incremental Updates with Fallback

```elixir
def render_patches(old_tree, new_tree, platform, nif \\ Dala.Platform.Native, transition \\ :none) do
  if old_tree == nil do
    # Initial/empty retained tree: always send a full tree.
    case render(new_tree, platform, nif, transition) do
      {:ok, :binary_tree} -> {:ok, []}
      {:error, reason} -> {:error, reason}
    end
  else
    patches = Dala.Ui.Diff.diff(old_tree, new_tree)

    if patches == [] do
      {:ok, []}
    else
      nif.set_transition(transition)
      binary = Encoder.encode_frame(patches, generation)

      case nif.apply_patches(binary) do
        :ok -> {:ok, patches}
        {:error, reason} ->
          # Platform rejected the frame: full-tree fallback at the same generation.
          log_warning("apply_patches failed: #{inspect(reason)}")
          case render(new_tree, platform, nif, transition, generation) do
            {:ok, :binary_tree} -> {:ok, patches}
            {:error, full_reason} -> {:error, {:patch_failed, reason, full_reason}}
          end
      end
    end
  end
end
```

Key rules:

- First render (`old_tree == nil`) never emits a rootless patch; it sends a full v5 tree with its generation and event bindings.
- Event handler changes are diffed into `{:update_events, id, bindings}` patches; `Dala.Ui.EventRegistry` replaces its per-render registry atomically, so old `reg_id`s are stale and dropped.
- `apply_patches/1` returns `:ok` or `{:error, reason}`. Any patch error triggers a full-tree render fallback.
- If the fallback full-tree render also fails, the error propagates as `{:error, {:patch_failed, patch_reason, full_reason}}`.
- `Dala.Screen` stores `last_tree`, the event registry, and the render generation on the socket; event callbacks resolve `reg_id` against the current registry only.
- `Dala.Socket` can carry a `:nif` override for tests; production uses `Dala.Platform.Native`.

### Rust NIF Path

- `set_root_binary/1` decodes and validates the full tree first (`decode_full_tree/1`), rejects a `render_gen` that is not greater than the retained tree's generation, calls `platform_set_root_binary/1`, and commits the retained tree + generation only on success. On malformed input it returns `{:error, reason}`.
- `apply_patches/1` snapshots the retained tree, stages the decoded/validated patched tree (`decode_and_apply/2`) with generation monotonicity enforced, calls `platform_apply_patches/1` **without holding the tree lock**, and commits only after native success. Failed/stale frames leave the previous tree intact.
- A dedicated `RENDER_LOCK` serializes render/patch NIF calls end to end; native event callbacks never acquire it, so callback dispatch cannot deadlock with rendering.
- Both NIFs run on dirty CPU schedulers (`schedule = "DirtyCpu"`).
- The Rust retained `Tree` stores all node kinds, canonical props, per-node `event_bindings`, and the current generation.
- UI events are delivered without storing BEAM terms in Rust: the NIF records only a dispatcher pid (`set_event_dispatcher/1`); typed C ABI senders (`dala_ui_event_void/string/bool/double/json`, `dala_ui_component_event`) build `{:dala_native_event, reg_id, kind, payload}` in a fresh `OwnedEnv` and send it to the dispatcher. `native/dala_nif/src/ffi.rs` is the sole authoritative implementation of these symbols.

### Native Platforms

- **iOS**: `DalaBinaryProtocol.{h,m}` is a pure Foundation v5 decoder/applier (no UIKit dependency), including event bindings, `UPDATE_EVENTS`, and generation checks. `DalaNode` converts decoded nodes/bindings to its SwiftUI model, and `DalaViewModel` applies full trees/patches through a lossless, coalescing main-thread pipeline with generation checks.
- **Android**: `DalaBinaryProtocol.java` decodes/validates v5 full trees and applies v5 patches (including `UPDATE_EVENTS` and generation checks) transactionally. The Compose renderer under `android/src/main/java/com/example/dala/` renders catalog components from the retained tree and coalesces updates on the main thread; event bindings call the typed JNI senders.

The tree lock in Rust is never held while native/platform code runs, so callbacks that re-enter the bridge cannot deadlock.

## Binary Protocol v5 — Quick Reference

For complete details and tables see [Binary Protocol](binary_protocol.md).

| Element | Size | Description |
|---------|------|-------------|
| Magic | 2 bytes | `0xDA, 0xA1` |
| Version | 2 bytes | `5` (little-endian) |
| Flags | 2 bytes | `0` |
| Message type | 1 byte | `1` full tree, `2` patch frame |
| Reserved | 1 byte | `0` |
| Render generation | 8 bytes | u64 monotonic render generation |
| Count | 4 bytes | node count or op count |
| Node ID | 8 bytes | u64 stable SHA-256-derived ID |
| Node kind | 1 byte | Canonical catalog kind ID (0–57) |
| Layout hash | 8 bytes | Canonical FNV-1a u64 |
| Properties | variable | `[u16 count]` then `[u8 tag][u16 len][payload]` TLV entries |
| Event bindings | variable | `[u16 count]` then `[u8 event_kind][u64 reg_id]` entries |
| Children | variable | `[u32 count][u64 child_id × count]` then child node records preorder |

Patch frames carry exactly `op_count` opcodes (0x01–0x0A) with no begin/end markers; `UPDATE_EVENTS` replaces a node's bindings. `PATCH_NODE` uses a 64-bit field mask with bit `tag - 1`. Unknown property tags are skipped by TLV length. Stale/equal `render_gen` frames are rejected. See the protocol guide for the property/event/opcode tables and limits.

## Native Renderer Support and Fallbacks

Both native renderers consume the same v5 protocol node tree and typed tag-25 scalar values (`string`/`bool`/`int64`/`float64`).

- **iOS (`ios/DalaNode`, `ios/DalaRootView.swift`)**: authoritative node equality covers rendered props, stable protocol id, event kind/reg-id signature, node kind, and ordered children. Unknown node kinds render a safe fallback (`DalaUnknownNodeView`) instead of crashing. Controlled widgets (text field, toggle, slider, checkbox, radio, dropdown, segmented, pager, date/time picker, search) sync from node props; focused text/search drafts are preserved and unfocused fields sync programmatic values. Disabled controls do not emit interaction events; value changes emit once per user action with typed payloads.
- **Android (`DalaComposeModel.java`, `DalaComposeRenderer.kt`)**: `DalaComposeModel` is the typed prop/options/event/render-spec resolver. Every catalog kind has explicit render metadata: supported kinds render through Compose mappings, camera preview is an explicit fallback (`Camera preview requires platform camera capability.`), and unknown kinds use explicit unsupported fallback UI. Controlled inputs sync from node props (text draft preserved while focused), disabled controls are gated, and user actions emit canonical typed events once with matching values.

Host verification (no device/hardware):

```bash
mix test test/dala/protocol test/dala/ui/renderer_scalar_test.exs test/dala/ui/renderer_encoder_test.exs
bash ios/tests/run_node_harness.sh
bash ios/tests/run_swift_typecheck.sh
bash android/tests/run_protocol_harness.sh
bash android/tests/run_compose_compile_check.sh
```

`run_compose_compile_check.sh` runs the Android JVM harnesses and runs Gradle Kotlin/Compose compile when `gradle`/`gradlew` is available; otherwise it reports the skip.

## Performance Considerations

### Zero-Copy at BEAM↔Rust Boundary

```
Elixir BEAM (off-heap binary) → Rustler Binary<'a> → &[u8]
```

Rustler's `Binary<'a>` references BEAM off-heap binaries directly.

### Skip Unchanged Renders

`Dala.Screen` skips rendering when assigns are unchanged and no navigation transition occurred.

### Native-side Update Coalescing (iOS/Android)

Native layers decode/validate frames off the main thread, reject stale generations, and coalesce pending updates in generation order on the main thread instead of dropping updates inside a fixed throttle window. The final visible UI converges to the latest render.

### Stable Identity

Binary-protocol nodes carry stable node IDs from their Elixir node IDs; SwiftUI lists use stable node identity while `navVersion` alone drives full view teardown on navigation.

## Debugging and Tests

1. Encode a tree and inspect bytes:
   ```elixir
   binary = Dala.Ui.Renderer.encode_tree(node)
   Dala.Ui.Renderer.Decoder.decode_tree(binary)
   ```
2. Decode a patch frame:
   ```elixir
   Dala.Ui.Renderer.Decoder.decode_frame(binary)
   ```
3. Shared golden vectors live in `priv/protocol/vectors/`. Run the harnesses:
   ```bash
   mix test test/dala/protocol
   cargo test --manifest-path native/dala_nif/Cargo.toml --lib
   ./ios/tests/run_protocol_harness.sh
   ./android/tests/run_protocol_harness.sh
   ```
4. Regenerate constants after editing `priv/protocol/v5.json`:
   ```bash
   mix dala.protocol.gen
   ```

## Summary

- **Full tree** via `Dala.Ui.Renderer.encode_tree/2` (v5, magic/version/msg_type/render_gen/count header, TLV props, event bindings, full node records).
- **Incremental patches** via `encode_frame/2` (v5, exact op count, update_events, 64-bit masks, transactional apply).
- **Full-tree-first dispatch with guaranteed fallback** when a platform cannot apply patches.
- **Single canonical schema + generated constants + shared vectors** keep Elixir, Rust, iOS, and Android in lockstep.
