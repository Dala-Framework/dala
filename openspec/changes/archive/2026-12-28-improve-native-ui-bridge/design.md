# Design

## Context

See `proposal.md` for motivation. Current implementation constraints that shape this design:

- `priv/protocol/v4.json` generates constants for Elixir (`lib/dala/ui/renderer/protocol.ex`), Rust (`native/dala_nif/src/protocol_generated.rs`), Objective-C (`ios/DalaProtocol.h`), and Java (`android/src/main/java/com/example/dala/DalaProtocol.java`). v4 has event props only for `on_tap`, `on_change`, `on_action`, `on_dismiss`, each encoded as a `u64` handle from `nif.register_tap({pid, tag})`.
- `Dala.Ui.Renderer.render/4` calls `nif.clear_taps()` then encodes the tree with tap registration. `render_patches/5` encodes patch frames without registering handlers for inserted/replaced nodes, and `patch_node` drops tuple event values. Native handle indices are `Vec` positions reused after `clear_taps`.
- Rust stores per-handler `OwnedEnv`/`SavedTerm` in a global `TAP_HANDLES` vector (`native/dala_nif/src/common.rs`) and holds its mutex while building/sending messages. `native/dala_nif/src/ffi.rs` sends legacy `{:tap, tag}` / `{:change, tag, value}` tuples straight to the registered pid.
- `native/dala_beam/src/header.rs` defines no-op `#[no_mangle]` stubs with the same symbol names as the real implementations in `native/dala_nif/src/ffi.rs` (duplicate definitions across linked native artifacts).
- `Dala.Screen.Screen` intercepts legacy tuples and calls `module.handle_event(event, params, socket)` (3-arity). `Dala.Event.Bridge` converts legacy tuples to canonical envelopes only when a user manually calls it; docs (`guides/event_model.md`, `guides/events.md`, `guides/event_audit.md`) already describe canonical `handle_event(%Address{}, event, payload, socket)` and gesture/scroll/IME events that are not wired end to end.
- iOS decodes v4 and maps only four event tags in `DalaNode.m`; `DalaViewModel.setRoot` drops root updates arriving within 16 ms of the previous one. Android has only a decoder (`DalaBinaryProtocol.java`), `DalaBridge.setRootFromBinary` validates then discards the tree, `applyPatches` returns false, and no Compose renderer exists in the repo.
- `Dala.Ui.NativeView.Server` receives `{:component_event, event, payload_json}` from Rust and decodes JSON with `:json.decode/1`; component handles live in a `Vec` indexed by `i32`, deregistered by marking inactive.

## Goals / Non-Goals

**Goals:**
- One v5 wire contract and one runtime event path shared by Elixir, Rust, iOS, and Android, with generation-scoped registrations and canonical event delivery.
- Lossless, ordered, deadlock-free render updates on both platforms.
- Single authoritative implementation of every native→BEAM callback symbol.
- Complete iOS and Android (Compose) rendering and interaction wiring in-repo, verified by cross-language host tests and device verification tasks.

**Non-Goals:**
- Adding new catalog components or changing widget/DSL authoring syntax (event handler callbacks change delivery contract, not how they are declared).
- Keeping binary compatibility with protocol v4 or with pre-change native builds (v5 is a coordinated breaking release).
- Redesigning device APIs (Bluetooth, motion, NFC, camera, webview) beyond removing duplicate FFI ownership and callback-lock hygiene.
- Server-rendered/LiveView UI path changes beyond updating its message shapes if any share `Dala.Screen`.

## Decisions

### 1. Protocol v5: header generation, per-node event bindings, explicit event kinds

- Header grows to 20 bytes: `[magic 2][u16 version=5][u16 flags][u8 msg_type][u8 reserved][u64 render_gen][u32 count]`, little-endian. `render_gen` is a monotonic per-screen render counter starting at 1.
- Event handlers leave the property TLV space and become a node-record section after properties:
  `[u16 event_count][entries: u8 event_kind, u64 reg_id]…`. Each node therefore carries its bindings; unknown future kinds remain skippable by entry width (fixed 9 bytes). New property tags are not needed for events, avoiding collision with the 64-bit field mask as the event vocabulary grows.
- Add opcode `update_events` (10): `[u64 node_id][u16 event_count][entries…]`, replacing all bindings on that node. `create_node`/`replace_node`/node records include bindings; `remove` drops the node's bindings implicitly. Keep opcodes 1–9 semantics; `event` (8) remains reserved for a future native→Elixir wire event channel and is not used for registration.
- `priv/protocol/v5.json` adds `event_kinds` (canonical append-only IDs): `tap, change, focus, blur, submit, select, compose, long_press, double_tap, swipe, swipe_left, swipe_right, swipe_up, swipe_down, scroll, drag, pinch, rotate, pointer_move, scroll_began, scroll_ended, scroll_settled, top_reached, scrolled_past, end_reached, action, dismiss`. Regeneration produces constants + kind names in all four languages.
- Why not keep u64 handles on dedicated property tags: 27+ new event tags would exhaust the 64-bit field mask soon and patch_node would re-encode handler props as opaque u64s; a per-node binding table keeps events structurally separate, patch-friendly, and extensible.

### 2. Elixir owns registrations and addresses; Rust is a stateless-ish transport

- A new `Dala.Ui.EventRegistry` builds a per-render map from the tree: for every event prop, resolve its target (`Dala.Event.Target.resolve/2` against screen pid + component chain) to a pid, build `%Dala.Event.Address{screen, component_path, widget, id, instance, render_id: render_gen}`, and allocate a monotonically increasing `reg_id` from a global `:atomics`/ETS counter (never reused across renders, screens, or hot reload). The registry lives in the screen/socket state (`socket.__dala__.event_registry`) and maps `reg_id -> %{address, target_pid}`.
- Encoder receives the registry map and emits `(event_kind, reg_id)` bindings; it never calls a NIF per handler. `Dala.Ui.Renderer` passes the frame binary to the NIF; Rust decodes the frame (v5 validation, node bindings, generation) and updates its retained tree. Rust stores only the current frame generation and a dispatcher pid (the screen) — no `OwnedEnv`/`SavedTerm` per handler, no handle vector.
- Native views bind each node's `(kind, reg_id)` to closures that call the typed FFI sender with `reg_id`, kind, and payload. Rust looks up the dispatcher pid (short lock copy), builds `{:dala_native_event, reg_id, kind, payload}` in a fresh `OwnedEnv`, and sends it. Rust never dereferences native tree state from the callback and holds no lock across `enif_send`.
- `Dala.Screen.Screen` handles `{:dala_native_event, reg_id, kind, payload}` before user handlers: look up `reg_id` in `socket.__dala__.event_registry`; missing/old generation -> drop with debug log/telemetry; present -> `Dala.Event.dispatch(target_pid, address, kind, payload)` (tracing included). Delivery to the screen itself re-enters as `{:dala_event, %Address{}, event, payload}` and is routed to user code; external targets receive the same canonical envelope directly from `Dala.Event.dispatch/4`. This matches the documented “resolved at render time” rule and makes staleness trivial: only the current render's reg_ids exist in the map.
- Why not store addresses/tags in Rust: storing BEAM terms across calls is the exact memory-safety hazard the NIF spec forbids; keeping them in BEAM state is safe, garbage-collected with the screen, and makes hot reload and multiple screens trivial.
- Why not send raw canonical envelopes straight from Rust: building `%Dala.Event.Address{}` structs in Rust requires term storage and duplicates target resolution; one extra BEAM hop to the screen is negligible and gives one delivery/tracing path.

### 3. Canonical event handler contract with an opt-in legacy shim

- `use Dala.Screen` / `use Dala.Event.Component` default `event_delivery: :canonical`. Canonical screens implement `handle_event(%Dala.Event.Address{}, event, payload, socket)` (4-arity; matches `guides/event_model.md`). Generated default raises with a helpful message; `Dala.Screen.Screen` routes canonical envelopes to `handle_event/4` when exported.
- `use Dala.Screen, event_delivery: :legacy` (and `use Dala.Ui.NativeView` equivalent if needed) installs a shim translating canonical `(address, event, payload)` to the old `handle_event(event, params, socket)` shapes: `:tap` -> `address.id`, `:change` -> `{:change, address.id, payload}`, list row `:select` -> `{:select, id, index}`, scroll/gesture -> documented tuple forms from `guides/events.md`. The shim calls exactly one user clause; no interaction is delivered in both shapes. `Dala.Event.Bridge.legacy_to_canonical/3` stays for synthetic legacy messages but native code no longer produces legacy tuples.
- `Dala.Test` tap/change helpers synthesize canonical events via the registry/address helper (and `Dala.Test.send_message` still forwards arbitrary messages) so tests exercise the same path.
- Why default to 4-arity: the spec and guides already define the Address envelope as the contract; defaulting to it removes the per-event bridge and gives handlers full context (widget kind, instance, render generation). Legacy shim is mechanical and scoped to migration.

### 4. Typed FFI sender API and single symbol ownership

- `native/dala_nif/src/ffi.rs` becomes the sole owner of all native→BEAM exported symbols. Remove the duplicate no-op sender stubs from `native/dala_beam/src/header.rs` (and any duplicate declarations in `android/jni/rust/src/header.rs`); `dala_beam` keeps only BEAM launcher/driver-table/device helpers that do not duplicate `dala_nif` symbols.
- Replace per-event sender proliferation with a small typed C ABI in `dala_nif`:
  - `dala_ui_event_void(uint64_t reg_id, uint8_t kind)`
  - `dala_ui_event_string(uint64_t reg_id, uint8_t kind, const char *utf8)`
  - `dala_ui_event_bool(uint64_t reg_id, uint8_t kind, int value)`
  - `dala_ui_event_double(uint64_t reg_id, uint8_t kind, double value)`
  - `dala_ui_event_json(uint64_t reg_id, uint8_t kind, const char *json)` (decoded with serde_json into maps/lists/scalars with binary keys; malformed JSON -> safe empty payload/drop)
  - `dala_ui_set_dispatcher(pid)` via NIF (or passed on each render) and `dala_ui_component_event(uint64_t handle, const char *event, const char *payload_json)`.
  Existing `dala_send_tap`/`change_*` etc. names are removed; a single header (generated/checked) declares the C ABI for iOS and Android JNI. Native code calls the typed variant matching the event payload contract (e.g. change text -> string, toggle -> bool, slider -> double, scroll/gesture/compose -> json).
- Elixir `Dala.Platform.Native` replaces `register_tap/1`, `clear_taps/0`, `set_taps/1` with `set_event_dispatcher/1` (and render NIFs accept/read generation from the frame). NIF contract tests are updated to assert declared NIFs ↔ Rust exports and to scan all Rust crates for duplicate `#[no_mangle]` callback definitions and missing documented senders.
- Why typed variants instead of one JSON call: keeps high-frequency text/slider events allocation-light and avoids JSON parsing on hot paths while still using structured JSON for rich gesture/scroll/IME payloads; a single crate prevents link-order-dependent duplicate symbols.

### 5. Lossless, ordered render application

- Rust: add a `RENDER_LOCK` mutex separate from `TREE` to serialize render/patch NIF calls end to end (decode + stage + platform apply + commit) across screens/processes. Never hold `TREE` across platform calls or callback dispatch; never hold `RENDER_LOCK` during native code that can call back synchronously. `set_root_binary`/`apply_patches` decode the frame (header generation), reject generation <= last applied generation with `{:error, {:stale_generation, ...}}`, stage the new tree, apply to platform, commit tree+generation on success. Malformed/stale frames leave retained tree untouched.
- iOS: `DalaViewModel` drops the 16 ms throttle. Decode/validate frame off-main (on NIF dirty scheduler / background queue). Enqueue accepted frames onto a serial dispatch pipeline that advances the visible state on the main queue; coalesce multiple pending patch/tree frames by applying them in generation order on the main thread and publishing `rootVersion` once per drain, skipping generations older than the last applied. Native `setRootFromBinary`/`applyPatches` return success once decoded and enqueued (or failure synchronously for invalid/stale frames), so the renderer fallback on decode failure still works; no `DispatchQueue.main.sync` from NIF threads, removing the main-thread deadlock risk. Callbacks capture `reg_id`/kind, not strong node/tree references, and are released when nodes are replaced/removed.
- Android: add Kotlin Compose renderer module under `android/src/main/java/com/example/dala/` (requires Kotlin plugin + Compose BOM + Material3 in `android/src/main/build.gradle`). `DalaBinaryProtocol` implements v5 full-tree decode and `applyPatches` (in-place/immutable tree copy apply with bounds checks and transactional failure). `DalaBridge.setRootFromBinary`/`applyPatches` update a retained `DalaUiState` and enqueue state publication on the main `Handler`; pending snapshots coalesce to the latest generation so rapid BEAM renders cannot leave stale UI; Compose observable state triggers one recomposition per drain. Event bindings install Compose pointer/input modifiers that call the typed native senders via JNI.
- Why enqueue+coalesce instead of blocking sync: SwiftUI/Compose must mutate on main, while NIF calls originate on BEAM dirty schedulers; synchronous main-thread waits can deadlock when the main thread is itself waiting on a NIF callback. Coalescing preserves final state and ordering without stalling the BEAM.

### 6. NativeView / component event hardening

- `Dala.Ui.NativeView.Server` parses component payload JSON with `Jason.decode/1` (binary keys, no atom creation); malformed payloads become `{:error, ...}` logged and dropped or an empty map per contract. Handles move from a `Vec` index to a monotonic `u64` slab/hash map in Rust (never reused, removed on deregister); dispatch to a missing handle is a logged no-op. Component server terminates clean up handle and registry; events racing unmount are dropped.
- `handle_event/3` remains the native component callback shape (`(event_string, payload_map, socket)`), with payload map now strictly structured and tested; the component then notifies the screen via existing component-change message after state update.

### 7. Testing and migration enforcement

- Golden vectors for v5 live in `priv/protocol/vectors/v5/` and are executed by Elixir, Rust (`cargo test`), Objective-C harness (`ios/tests/run_protocol_harness.sh`), and JVM harness (`android/tests/run_protocol_harness.sh`), covering full tree, patch frames, all event kinds, generation acceptance/rejection, malformed inputs, and Android/iOS patch application.
- Elixir tests cover registry staleness/uniqueness, encoder/decoder, Screen canonical + legacy shim, patch registration updates, NativeView payload safety, renderer fallback, and the extended NIF contract/symbol scan.
- Rust tests cover protocol decode/apply, generation ordering, transactional failure, handle slab safety, and callback payload encoding (where host-testable).
- Native integration is verified by a device checklist task (iOS simulator/device, Android emulator/device) exercising render, patch updates, tap/change/select/gesture/scroll/compose events, rapid update convergences, and unmount races.

## Risks / Trade-offs

- [Breaking v5 wire and Elixir handler arity break existing apps/templates] -> Ship as a coordinated major change: update examples/tests/docs/templates in the same work; provide `event_delivery: :legacy` shim and explicit migration guide; reject v4 with a clear error.
- [Adding Compose renderer is a large scope addition] -> Keep it inside a dedicated Android module with a small documented entry point (`DalaComposeRoot`/`DalaBridge.attach`), roster all 57 catalog kinds with tests/harness, and gate `applyPatches` correctness with host JVM tests before device verification.
- [Main-thread enqueue semantics mean platform NIF reports success before pixels update] -> Decode/validation failures still return errors synchronously so renderer fallback works; ordering/coalescing guarantees final state; telemetry/logging exposes dropped/stale frames; device verification checks convergence.
- [Per-screen registry map could grow with render churn] -> Replace map wholesale per render; reg_ids are 64-bit counters; O(handlers in current tree) memory; removed entries vanish with the next render and with screen termination.
- [Duplicate symbol cleanup could remove a helper another crate relies on] -> Audit link maps/staticlib order and run the symbol contract test + full native build for iOS and Android in verification tasks.
- [Rust callback to dispatcher PID requires the screen process to resolve external targets] -> Screen remains the single dispatcher while alive; if it dies, callbacks drop safely; external target events are still delivered through `Dala.Event.dispatch/4` from the screen process (documented extra hop).

## Migration Plan

1. Add `priv/protocol/v5.json`, regenerate Elixir/Rust/ObjC/Java constants; update decoder/encoder/harnesses and vectors; remove v4 acceptance (reject with explicit version error).
2. Land Rust NIF changes (generation header, event bindings decode/apply, `RENDER_LOCK`, dispatcher-only event transport, typed FFI senders, component handle slab) and delete duplicate FFI stubs from `dala_beam`/`android/jni/rust`; run Rust tests + contract symbol scan.
3. Implement Elixir `EventRegistry`, v5 encoder render dispatch, Screen canonical routing + legacy shim, `Dala.Test` updates, NativeView payload safety; update existing tests/examples/screens to `handle_event/4` or `event_delivery: :legacy`.
4. Implement iOS v5 event bindings + lossless coalescing pipeline in `DalaNode.m`/`DalaRootView.swift`/`DalaViewModel.swift`; update bridging header declarations.
5. Add Android Compose renderer, v5 patch application, coalesced state pipeline, JNI event wiring, and gradle Compose/Kotlin configuration.
6. Update docs (`guides/binary_protocol.md`, `event_model.md`, `events.md`, `event_audit.md`, `render_engine.md`, `AGENTS.md` rule #11, CHANGELOG) and run host harnesses + `mix test`/`mix format`/`mix credo --strict` + device verification.
7. Rollback: revert the change and rebuild native with the previous protocol version; no persistent UI state exists in v5 format across app restarts, so no data migration/rollback is needed.

## Open Questions

- Whether to keep a deprecated `Dala.Event.Bridge` public API beyond the legacy shim for external callers; defer until implementation, does not affect specs or approach.
