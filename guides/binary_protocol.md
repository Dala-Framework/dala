# Binary Protocol — Dala UI Render Pipeline (v5)

Use this guide as the wire-format specification for Dala's render pipeline.

**Role in the docs:** source of truth for bytes/fields/opcodes. For runtime render flow, see [render_engine.md](render_engine.md). For an implementation walkthrough, see [ui_render_pipeline.md](ui_render_pipeline.md).

## Overview

Dala's render pipeline serializes UI trees and incremental patches into a compact binary wire format and sends them from the Elixir BEAM to the Rust NIF and native SwiftUI/Compose bridges.

The canonical definition is **`priv/protocol/v5.json`**. Constants and tables for Elixir, Rust, Objective-C, and Java are generated from it with:

```bash
mix dala.protocol.gen
```

Generated files (checked in, verified by `test/dala/protocol/generator_test.exs`):

- `lib/dala/ui/renderer/protocol.ex`
- `native/dala_nif/src/protocol_generated.rs`
- `ios/DalaProtocol.h`
- `android/src/main/java/com/example/dala/DalaProtocol.java`

Shared golden vectors live in `priv/protocol/vectors/` and are exercised by Elixir, Rust, Objective-C, and host-JVM Java harnesses.

> **Version 5 is the only supported wire format.** v4 payloads are rejected with an explicit unsupported-version error. Runtime and native bridges must be rebuilt together (`mix dala.deploy --native`).

---

## Header (20 bytes, little-endian)

```
[2 bytes magic 0xDA 0xA1][u16 version=5][u16 flags=0][u8 msg_type][u8 reserved=0][u64 render_gen][u32 count]
```

| Field | Size | Description |
|-------|------|-------------|
| magic | 2 bytes | `0xDA, 0xA1` |
| version | 2 bytes | Always `5` |
| flags | 2 bytes | Reserved; must be `0` |
| msg_type | 1 byte | `1` = full tree, `2` = patch frame |
| reserved | 1 byte | Must be `0` |
| render_gen | 8 bytes | Monotonically increasing render generation (must be greater than the retained tree's generation) |
| count | 4 bytes | `node_count` for full trees, `op_count` for patch frames |

Decoders reject invalid magic, version ≠ 5, non-zero flags, wrong message type, stale or equal render generations, count above limits, truncated input, and trailing bytes. A frame with `render_gen <= retained_generation` is rejected without changing retained state.

---

## Full Tree (`msg_type = 1`)

A full-tree payload contains the header followed by one preorder node record. `count` is the total number of node records in the payload.

### Node Record

```
[u64 id][u8 kind][u64 layout_hash][u16 prop_count][props TLV...]
[u16 event_count][event_binding × event_count]
[u32 child_count][u64 child_id × child_count][child node records...]
```

Each event binding is a fixed 9-byte entry:

```
[u8 event_kind][u64 reg_id]
```

Event handler props (`on_tap`, `on_change`, `on_action`, `on_dismiss`) no longer live in the property TLV space; every handler is represented by a binding entry. `reg_id` is a globally monotonic, never-reused registration id allocated by Elixir's `Dala.Ui.EventRegistry`. Address and target resolution stay in BEAM state; the wire carries only `event_kind` and `reg_id`.

Records are emitted preorder: a parent record is followed by its declared child IDs and then the child node records recursively. Decoders verify every child record's ID matches the declared child-ID array and that `count` equals the actual number of nodes.

### Node Kind IDs

Kind IDs are stable and append-only; they match `Dala.Ui.Component.all/0` catalog order (legacy 0–52 plus appended components 53–57). New catalog components receive the next unused ID (max 255).

| ID | Kind | ID | Kind | ID | Kind |
|----|------|----|------|----|------|
| 0 | activity_indicator | 20 | image | 40 | snackbar |
| 1 | app_bar | 21 | list | 41 | spacer |
| 2 | avatar | 22 | list_item | 42 | status_bar |
| 3 | badge | 23 | menu | 43 | stepper |
| 4 | bottom_sheet | 24 | modal | 44 | switch |
| 5 | box | 25 | native_view | 45 | tab_bar |
| 6 | button | 26 | nav_bar | 46 | text |
| 7 | camera_preview | 27 | nav_drawer | 47 | text_field |
| 8 | card | 28 | nav_rail | 48 | time_picker |
| 9 | carousel | 29 | pressable | 49 | toggle |
| 10 | checkbox | 30 | progress_bar | 50 | tooltip |
| 11 | chip | 31 | radio | 51 | video |
| 12 | column | 32 | refresh_control | 52 | webview |
| 13 | date_picker | 33 | row | 53 | dropdown_select |
| 14 | divider | 34 | safe_area | 54 | link |
| 15 | empty_state | 35 | scroll | 55 | pager |
| 16 | fab | 36 | search_bar | 56 | rich_text |
| 17 | grid | 37 | segmented_button | 57 | swipe_actions |
| 18 | icon | 38 | skeleton | | |
| 19 | icon_button | 39 | slider | | |

### Property Encoding (TLV)

Properties are self-delimiting:

```
[u16 prop_count]
  repeat prop_count times:
    [u8 tag][u16 byte_len][payload of byte_len bytes]
```

Unknown tags are skipped using `byte_len` without losing stream alignment. Known tags with duplicate canonical tag numbers are rejected. Property payload sizes are validated exactly for fixed-width types.

| Tag | Name | Type / Payload |
|-----|------|----------------|
| 1 | text | UTF-8 string |
| 2 | title | UTF-8 string |
| 3 | color | UTF-8 string |
| 4 | background | UTF-8 string |
| 6 | width | f32 (4 bytes LE) |
| 7 | height | f32 (4 bytes LE) |
| 8 | padding | f32 (4 bytes LE) |
| 9 | flex_grow | f32 (4 bytes LE) |
| 10 | flex_direction | u8 enum: 0 column, 1 row |
| 11 | justify_content | u8 enum: 0 start, 1 center, 2 end, 3 space_between |
| 12 | align_items | u8 enum: 0 start, 1 center, 2 end, 3 stretch |
| 13 | thickness | f32 (4 bytes LE) |
| 14 | fixed_size | f32 (4 bytes LE) |
| 18 | label | UTF-8 string |
| 19 | url | UTF-8 string |
| 20 | placeholder | UTF-8 string |
| 21 | disabled | bool (u8 0/1) |
| 22 | underline | bool (u8 0/1) |
| 23 | show_indicator | bool (u8 0/1) |
| 24 | index (alias selected_page) | i32 (4 bytes LE, signed) |
| 25 | value (alias selected_value) | scalar envelope (marker + payload; see below) |
| 26 | options | UTF-8 JSON array |
| 27 | spans | UTF-8 JSON array |
| 28 | leading_actions | UTF-8 JSON array |
| 29 | trailing_actions | UTF-8 JSON array |
| 128 | text_interned (optional optimization) | u16 string_id (resolves to tag 1) |
| 129 | title_interned | u16 string_id (resolves to tag 2) |
| 130 | color_interned | u16 string_id (resolves to tag 3) |
| 131 | background_interned | u16 string_id (resolves to tag 4) |

Interned string references resolve against strings registered earlier in the same patch frame via `REGISTER_STRING`; unknown IDs are an error. The Elixir encoder emits inline strings; the decoder supports both forms.

Tag 25 (`value` / `selected_value`) is a self-describing scalar. The payload starts with a one-byte scalar marker defined in `priv/protocol/v5.json`:

| Marker | Scalar type | Payload after marker |
|--------|-------------|----------------------|
| 0x01 | string | UTF-8 bytes (may be empty) |
| 0x02 | bool | Exactly one byte: `0` or `1` |
| 0x03 | int64 | 8-byte signed little-endian integer |
| 0x04 | float64 | 8-byte IEEE-754 little-endian finite float (NaN and infinities rejected) |

The TLV byte length covers the marker plus payload. Decoders reject missing or unknown markers, truncated or oversized payloads, invalid UTF-8, invalid bool bytes, and non-finite floats before mutating retained state. Malformed scalar validation reports the structured error kinds `invalid_scalar_marker`, `invalid_scalar_width`, `invalid_scalar_bool`, `invalid_utf8`, and `non_finite_float`. A patch frame containing any malformed scalar fails transactionally: the previously retained tree, including its scalar kinds and generation, remains unchanged.

Tag 25 is part of the shared v5 wire format. After changing its encoder/decoder or rebuilding runtime artifacts, rebuild the runtime and native bridges together (`mix dala.deploy --native`) so Elixir, Rust, Swift/Objective-C, and Kotlin/Java agree on the scalar markers and payload rules.

### Event Kinds

Event kind IDs are stable and append-only (u8). They are generated from `event_kinds` in `priv/protocol/v5.json`.

| ID | Kind |
|----|------|
| 0 | tap |
| 1 | change |
| 2 | focus |
| 3 | blur |
| 4 | submit |
| 5 | select |
| 6 | compose |
| 7 | long_press |
| 8 | double_tap |
| 9 | swipe |
| 10 | swipe_left |
| 11 | swipe_right |
| 12 | swipe_up |
| 13 | swipe_down |
| 14 | scroll |
| 15 | drag |
| 16 | pinch |
| 17 | rotate |
| 18 | pointer_move |
| 19 | scroll_began |
| 20 | scroll_ended |
| 21 | scroll_settled |
| 22 | top_reached |
| 23 | scrolled_past |
| 24 | end_reached |
| 25 | action |
| 26 | dismiss |

Node event bindings must use unique event kinds per node and valid kind IDs; unknown kinds or duplicates are rejected.

---

## Patch Frame (`msg_type = 2`)

A patch frame carries exactly `op_count` opcodes after the header. There are **no frame-begin/frame-end markers**; opcodes 0x00 and 0xFF are reserved and rejected.

### Opcodes

| Opcode | Name | Layout |
|--------|------|--------|
| 0x00 | reserved | rejected |
| 0x01 | create_node | `[u64 parent][u32 index][node_record with subtree]` |
| 0x02 | remove | `[u64 id]` |
| 0x03 | update | `[u64 id][u16 prop_count][props TLV...]` (replace all props) |
| 0x04 | patch_node | `[u64 id][u64 field_mask][u16 prop_count][props TLV...]` |
| 0x05 | register_string | `[u16 string_id][u16 len][utf8 bytes]` |
| 0x06 | set_text | `[u64 id][u16 len][utf8 bytes]` |
| 0x07 | set_style | `[u64 id][u16 prop_count][props TLV...]` (merge present props) |
| 0x08 | event | `[u64 target_id][u8 event_type][u64 timestamp][u16 payload_len][payload]` |
| 0x09 | replace_node | `[u64 old_id][node_record with subtree]` (replace in place) |
| 0x0A | update_events | `[u64 id][u16 event_count][event_bindings...]` (replace node's event bindings) |
| 0xFF | reserved | rejected |

- `create_node` inserts the complete decoded subtree at `index` under an existing parent.
- `replace_node` replaces the existing node at its parent/index position (or the root) and removes the old subtree.
- `update` replaces a node's full prop set; `set_style` merges provided props; `set_text` sets tag 1.
- `update_events` replaces a node's event bindings; `create_node`/`replace_node` carry bindings in their node records; `remove` drops the subtree's bindings.
- The full tree and every patch frame carry `render_gen`; each applied frame must advance the generation, and render/patch application is serialized and transactional.
- `patch_node` uses a **64-bit field mask**: bit `tag - 1` corresponds to canonical property tag `tag` (1–64). The set of tags actually present in the payload must match the mask exactly; mismatch is an error.
- Frames are applied transactionally: a frame that fails validation or native application leaves the previously retained tree untouched.

Example mask for `text` (tag 1) + `label` (tag 18): `1 | (1 << 17) = 0x0000000000020001`.

---

## Hashing

### Node ID

Node IDs are a u64 derived from the node's string ID:

1. SHA-256 of the UTF-8 ID string.
2. Take the first 8 bytes and interpret them as a **big-endian** u64.
3. Encode that u64 **little-endian** on the wire.

Implemented by `Dala.Node.stable_id/1`.

### Layout Hash

A deterministic 64-bit FNV-1a hash over layout-relevant data (offset basis `14695981039346656037`, prime `1099511628211`), fed in this exact byte order:

1. `kind` (u8)
2. `width`: presence byte `1` + f32 LE bits if present, else `0`
3. `height`: same optional encoding
4. `padding`: same optional encoding
5. `flex_grow`: same optional encoding
6. `flex_direction` byte (0 column, 1 row)
7. `justify_content` byte (0 start, 1 center, 2 end, 3 space_between)
8. `align_items` byte (0 start, 1 center, 2 end, 3 stretch)
9. `child_count` (u32 LE)

Golden values: `:text` with no layout props and no children → `7749659841053762203`; `:column` with width 10.5, padding 4.0, flex_grow 1.0, row/center/stretch and no children → `5435903667965842095`.

---

## Limits

| Limit | Value |
|-------|-------|
| max_tree_depth | 256 |
| max_node_count | 1000000 |
| max_op_count | 1000000 |
| max_props_per_node | 1024 |
| max_events_per_node | 1024 |
| max_children_per_node | 100000 |
| max_string_length | 65535 |
| max_event_payload | 65535 |

---

## Decoding and Error Handling

- All reads are bounds-checked; truncated input returns a structured error instead of panicking.
- Node/child/property counts and string lengths are validated against limits before allocation.
- Child IDs must match child records; duplicate node IDs are rejected.
- Full-tree decoding retains every node; `node_count` must match the decoded count and no trailing bytes are allowed.
- Each full-tree or patch payload carries a monotonic `render_gen`; stale frames are rejected without mutating retained state.
- Protocol NIFs (`set_root_binary/1`, `apply_patches/1`) use a serialized transactional render lock and return `:ok` on success or `{:error, reason}` on failure; protocol errors never crash the VM.
- Native-to-BEAM UI events are delivered as `{:dala_native_event, reg_id, event_kind, payload}` and resolved against the current screen's event registry (`Dala.Ui.EventRegistry`) into canonical `{:dala_event, %Address{}, event, payload}` envelopes.

### Example

Binary example for a `:text` node (`id: "example"`, `props: %{text: "Hi"}`, `render_gen = 1`), hex-encoded:

```
daa10500000001000100000000000000010000007fcc5e98e058d8502e9ba21ee490528c6b01000102004869000000000000
```

Decoding with `Dala.Ui.Renderer.Decoder.decode_tree/1` yields the single text node with props `%{text: "Hi"}`, `events: []`, and `generation: 1`.

---

## Implementation References

- Schema: `priv/protocol/v5.json`
- Elixir encoder/decoder: `lib/dala/ui/renderer/encoder.ex`, `lib/dala/ui/renderer/decoder.ex`, `lib/dala/ui/renderer/protocol.ex`
- Rust decoder/applier: `native/dala_nif/src/protocol.rs`, `native/dala_nif/src/tree.rs`, `native/dala_nif/src/protocol_generated.rs`
- iOS decoder/patch applier: `ios/DalaBinaryProtocol.{h,m}`, `ios/DalaNode.m`, `ios/DalaViewModel.swift`
- Android decoder/applier + Compose renderer: `android/src/main/java/com/example/dala/DalaBinaryProtocol.java`, `DalaComposeRenderer.kt` (see implementation)
- Golden vectors and harnesses: `priv/protocol/vectors/`, `test/dala/protocol/vectors_test.exs`, `native/dala_nif/src/protocol_edge_tests.rs`, `ios/tests/dala_protocol_harness.m`, `android/src/test/java/com/example/dala/DalaBinaryProtocolHarness.java`

## Verification

Run the shared protocol vectors and scalar checks across all four implementations from the repository root:

```bash
mix dala.protocol.gen
mix test test/dala/protocol test/dala/ui/renderer_scalar_test.exs test/dala/ui/renderer_encoder_test.exs
cargo test --manifest-path native/dala_nif/Cargo.toml --lib protocol
bash ios/tests/run_protocol_harness.sh
bash android/tests/run_protocol_harness.sh
```

The harnesses decode every full-tree and patch vector, assert both tag 25 values and recorded scalar kinds (`string`, `bool`, `int64`, `float64`), assert patch type changes, and verify malformed vectors fail with the expected structured error without mutating retained state. The final two commands pass `21/21` vectors on the current vector set and also run the iOS scalar/sequence checks and Android UI pipeline checks respectively.
