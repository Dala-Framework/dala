# Render Engine Deep Dive

Use this guide for the runtime render flow (how `Dala.Ui.Renderer` prepares, encodes, and sends UI updates).

**Role in the docs:** runtime flow overview. For field-by-field wire format, see [binary_protocol.md](binary_protocol.md). For an end-to-end implementation walkthrough, see [ui_render_pipeline.md](ui_render_pipeline.md).

## Overview

Dala's render engine transfers UI trees and incremental updates from Elixir (BEAM) to native platforms (iOS/Android) using **binary protocol v4**. The wire format is defined once in `priv/protocol/v4.json`; see [Binary Protocol](binary_protocol.md) for the full field-by-field specification.

All protocol versions and native bridges must be built together. Old v3 payloads are rejected with an explicit unsupported-version error; native apps must be rebuilt after upgrading (`mix dala.deploy --native`).

## Architecture

```
Elixir (Dala.Ui.Renderer)
    ↓ 1. Build tree (Dala.Node structs)
    ↓ 2. Register tap handles / resolve props
    ↓ 3. Encode v4 binary (encode_tree_with_taps/4 or encode_frame/1)
    ↓ 4. Call NIF set_root_binary/1 or apply_patches/1
    ↓
Rust NIF (dala_nif)
    ↓ 5. Zero-copy binary access (Rustler Binary<'a>)
    ↓ 6. Bounds-checked, transactional v4 decode/applier
    ↓ 7. Hand binary to native bridge outside the tree lock
    ↓
Native Bridge (Objective-C/Swift / Java)
    ↓ 8. Decode v4 / apply patches (or report not-supported)
    ↓ 9. Update UI tree
    ↓
SwiftUI / Jetpack Compose
    ↓ 10. Render to screen
```

## Render Dispatch

`Dala.Ui.Renderer` sends a full tree for the first render and incremental patches afterward.

### `render/4` — Full Tree

```elixir
def render(tree, platform, nif \\ Dala.Platform.Native, transition \\ :none) do
  nif.clear_taps()
  nif.set_transition(transition)
  node = to_node(tree, "root")
  {binary, _taps} = Encoder.encode_tree_with_taps(node, nif, platform, %{})
  nif.set_root_binary(binary)
end
```

`render_fast/4` uses the same encoding path and tap behavior.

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
      binary = Encoder.encode_frame(patches)

      case nif.apply_patches(binary) do
        :ok -> {:ok, patches}
        {:error, reason} ->
          # Platform lacks patch support or rejected the frame: full-tree fallback.
          log_warning("apply_patches failed: #{inspect(reason)}")
          case render(new_tree, platform, nif, transition) do
            {:ok, :binary_tree} -> {:ok, patches}
            {:error, full_reason} -> {:error, {:patch_failed, reason, full_reason}}
          end
      end
    end
  end
end
```

Key rules:

- First render (`old_tree == nil`) never emits a rootless patch; it sends a full v4 tree.
- `apply_patches/1` returns `:ok` or `{:error, reason}`. `{:error, :not_supported}` (for example on Android until Compose patch integration lands) or any other error triggers a full-tree render fallback.
- If the fallback full-tree render also fails, the error propagates as `{:error, {:patch_failed, patch_reason, full_reason}}`.
- `Dala.Screen` updates `last_tree` only from the rendered tree; tap handles are registered during encoding.
- `Dala.Socket` can carry a `:nif` override for tests; production uses `Dala.Platform.Native`.

### Rust NIF Path

- `set_root_binary/1` decodes and validates the full tree first (`decode_full_tree/1`), calls `platform_set_root_binary/1`, and commits the retained tree only on success. On malformed input it returns `{:error, reason}`.
- `apply_patches/1` snapshots the retained tree, stages the decoded/validated patched tree (`decode_and_apply/2`), calls `platform_apply_patches/1` **without holding the tree lock**, and commits only after native success. Failed frames leave the previous tree intact.
- Both NIFs run on dirty CPU schedulers (`schedule = "DirtyCpu"`).
- The Rust retained `Tree` stores all 58 node kinds and the full canonical property set (tags 1–29) plus canonical layout hashes.

### Native Platforms

- **iOS**: `DalaBinaryProtocol.{h,m}` is a pure Foundation v4 decoder/applier (no UIKit dependency). `DalaNode` converts decoded protocol nodes to its SwiftUI node model, and `DalaViewModel` exposes:
  - `setRootFromBinary(_:transition:) -> Bool`
  - `applyPatches(_:) -> Bool`
  The Rust const bridge forwards `setRootFromBinary` and `applyPatches` results; failures trigger the renderer's full-tree fallback.
- **Android**: `DalaBinaryProtocol.java` decodes/validates v4 full trees. `DalaBridge.setRootFromBinary(byte[], String) -> boolean` returns validation success. `applyPatches` is not supported yet and reports failure so the renderer falls back to a full tree (Compose rendering integration is tracked separately).

The tree lock in Rust is never held while native/platform code runs, so callbacks that re-enter the bridge cannot deadlock.

## Binary Protocol v4 — Quick Reference

For complete details and tables see [Binary Protocol](binary_protocol.md).

| Element | Size | Description |
|---------|------|-------------|
| Magic | 2 bytes | `0xDA, 0xA1` |
| Version | 2 bytes | `4` (little-endian) |
| Flags | 2 bytes | `0` |
| Message type | 1 byte | `1` full tree, `2` patch frame |
| Reserved | 1 byte | `0` |
| Count | 4 bytes | node count or op count |
| Node ID | 8 bytes | u64 stable SHA-256-derived ID |
| Node kind | 1 byte | Canonical catalog kind ID (0–57) |
| Layout hash | 8 bytes | Canonical FNV-1a u64 |
| Properties | variable | `[u16 count]` then `[u8 tag][u16 len][payload]` TLV entries |
| Children | variable | `[u32 count][u64 child_id × count]` then child node records preorder |

Patch frames carry exactly `op_count` opcodes (0x01–0x09) with no begin/end markers. `PATCH_NODE` uses a 64-bit field mask with bit `tag - 1`. Unknown property tags are skipped by TLV length. See the protocol guide for the property/opcode tables and limits.

## Performance Considerations

### Zero-Copy at BEAM↔Rust Boundary

```
Elixir BEAM (off-heap binary) → Rustler Binary<'a> → &[u8]
```

Rustler's `Binary<'a>` references BEAM off-heap binaries directly.

### Skip Unchanged Renders

`Dala.Screen` skips rendering when assigns are unchanged and no navigation transition occurred.

### Native-side Throttling (iOS)

`DalaViewModel.setRoot` throttles rapid non-navigation updates (< 16ms) to avoid overwhelming SwiftUI. `applyPatches` applies to the retained tree and bumps `rootVersion` on the main thread.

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
4. Regenerate constants after editing `priv/protocol/v4.json`:
   ```bash
   mix dala.protocol.gen
   ```

## Summary

- **Full tree** via `Dala.Ui.Renderer.encode_tree/1` (v4, magic/version/msg_type/count header, TLV props, full node records).
- **Incremental patches** via `encode_frame/1` (v4, exact op count, 64-bit masks, transactional apply).
- **Full-tree-first dispatch with guaranteed fallback** when a platform cannot apply patches.
- **Single canonical schema + generated constants + shared vectors** keep Elixir, Rust, iOS, and Android in lockstep.
