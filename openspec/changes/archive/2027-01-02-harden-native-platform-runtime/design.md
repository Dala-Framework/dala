# Design

## Context

See `proposal.md` for the motivating defects. The implementation spans three coupled layers that currently make different assumptions about the same data:

- **Wire protocol**: `priv/protocol/v5.json` is the source for generated Elixir, Rust, Java, and Objective-C constants. Tag 25 (`value` / `selected_value`) is declared as `string`, so Elixir drops non-string values and every native decoder only retains strings. Property TLV lengths carry the payload, and patch field masks already derive bit 24 from tag 25.
- **Retained UI trees**: Rust owns the retained tree, while iOS builds `DalaNode`/SwiftUI views and Android builds `DalaBinaryProtocol.Node`/Compose views. Change detection, typed property decoding, controlled widget state, and interaction emission are implemented independently on each platform.
- **Native services and launchers**: Android `DalaBridge`/Compose and iOS managers/`DalaRootView` are mostly device-only code. Native-to-BEAM callbacks pass through `native/dala_nif/src/callbacks.rs`, but only a subset of events is encoded there and many Android JNI entry points only log. Both embedded launchers construct argv and environment inline, with unchecked paths and no shared validation layer.

Constraints shaping the design:

- Protocol changes require rebuilding the Elixir runtime and both native bridges together; protocol v4 is already rejected.
- Host verification must run without a device, emulator, or Android/iOS hardware. `ios/tests/run_swift_typecheck.sh` already typechecks against the simulator SDK, and both platforms already have golden-vector harnesses.
- Build script target/environment selection is owned by the separate `improve-native-build-scripts` change and is not part of this design.
- Native paths stay small and non-generic: reuse Foundation, CoreBluetooth, CoreNFC, CoreMotion, Android framework classes, and Compose Material3 rather than adding third-party dependencies.

## Goals / Non-Goals

**Goals:**

- Define one wire representation and one decoded scalar model per language for typed tag 25 values, with transactional, validated decoding and shared vectors.
- Centralize renderer prop resolution, change detection, and event emission so SwiftUI and Compose react to the same complete node snapshot and behave predictably for stateful controls.
- Make native callbacks a single, thread-safe, owned-data path into BEAM and bring all documented platform-service events onto it.
- Extract launcher argument, path, environment, idempotency, and runtime-preparation logic into pure host-testable units while keeping the platform entry points thin.
- Make correctness-relevant native compile warnings fail host verification.

**Non-Goals:**

- Do not bump the protocol version, alter the 20-byte header, add opcodes, or change node IDs/layout hashing. Only the tag 25 payload interpretation changes.
- Do not add new catalog components, props, permissions, or platform capabilities; unsupported components use an explicit documented fallback.
- Do not redesign the BEAM distribution bootstrap, OTP bundling, build-script target selection, or app project templates.
- Do not require physical hardware for automated tests; real radios, NFC antennas, and permission dialogs remain device-verification steps.
- Do not replace SwiftUI or Compose composition/layout primitives with a custom rendering engine.

## Decisions

### 1. Tag 25 becomes a tagged scalar envelope in v5

`priv/protocol/v5.json` changes tag 25 from `string` to a new `scalar` property type whose payload begins with a one-byte type marker defined in the same schema:

- `0x01` string: marker followed by UTF-8 bytes; an empty string is valid.
- `0x02` bool: marker followed by exactly one byte, `0` or `1`.
- `0x03` int64: marker followed by eight-byte little-endian signed integer.
- `0x04` float64: marker followed by eight-byte little-endian IEEE-754 value; NaN and infinities are rejected.

The TLV length remains the outer length. Decoders validate marker, exact payload width, UTF-8, bool byte, and finite float before accepting a value. Elixir accepts binaries, booleans, integers in signed 64-bit range, and finite floats; nil, atoms other than booleans, collections, out-of-range integers, and non-finite floats raise an explicit encoding error for tag 25 instead of silently dropping the prop. Booleans remain distinct from integers, and integers remain distinct from floats on all four implementations.

This is a wire change under the same v5 header. Alternatives rejected:

- **Separate tags per scalar type**: would add new property tags and mask bits, contradicting the canonical tag-25 contract and fragmenting every decoder switch.
- **JSON text in tag 25**: preserves no integer/float/bool distinction without extra metadata, adds parsing cost, and makes an untyped string look like JSON.
- **Raw string for strings plus a marker for non-strings**: ambiguous with strings beginning with marker bytes and requires fallback encodings in every decoder.
- **Protocol v6**: provides no migration path for v5 devices anyway because old decoders reject v6 wholesale; v5 runtime and native bridges are already required to be rebuilt together.

`mix dala.protocol.gen` emits the scalar marker constants for Elixir, Rust, Java, and Objective-C from `v5.json`. A parity test compares the generated outputs and the value-type table with the schema, so drift fails verification.

Representations after decode:

- **Rust**: `ScalarValue::{String, Bool, Int(i64), Float(f64)}` on the retained `Props`; patch merge replaces the whole enum value.
- **Android**: a small immutable `DalaBinaryProtocol.ScalarValue` (kind plus typed accessor) stored for tag 25; `DalaComposeModel` exposes typed accessors instead of coercing from `Object`.
- **iOS**: a small Foundation-only `DalaScalar` object referenced by `DalaNode`; renderer helpers read string/bool/double/longLong through the scalar kind.
- **Elixir**: node props keep native Elixir scalar terms; encoding selects the marker.

Decoding remains transactional: Rust decodes into staged props/nodes before merging; Android stages decoded props and patch frames before swapping retained nodes; iOS validates the frame and constructs a new immutable tree/dictionary before replacing retained state. A failed tag-25 decode returns the existing structured protocol error path, leaves the retained tree untouched, and does not partially apply earlier operations. Existing patch-mask validation stays authoritative; tag 25 continues to map to bit `1 << (25 - 1)`.

Golden vectors gain explicit typed scalar expectations for each marker in full-tree and patch frames. Rather than relying on JSON's ambiguous number/bool representation, new vector expectations record the scalar kind alongside the JSON value for tag 25; existing vectors are regenerated with scalar-encoded tag 25 payloads. Elixir, Rust, Android, and iOS harnesses assert both value and kind.

### 2. Each renderer consumes a complete, typed render snapshot

Both platforms get one authoritative node view model rather than comparing a hand-picked subset of fields:

- **iOS**: `DalaNode` exposes all decoded properties plus a separate event-binding signature (event kind and registration ID) so closures are not used for equality. One equality implementation compares all rendered scalar/string/collection fields, node kind, stable protocol identity, event signatures, and children in order and recursively. Switches over all catalog kinds have an explicit unknown/unsupported fallback; decoding accepts any numeric/string representation a control understands instead of discarding a value on a failed `isKindOfClass` cast. The duplicate Swift `Equatable` conformance is removed in favor of one implementation.
- **Android**: `DalaComposeModel` becomes the single typed prop/option/event resolver, returning a render spec that the Compose functions consume. Compose code does not duplicate prop key/tag lookup or make unchecked casts. Kinds are covered by explicit branches with an unsupported fallback.

The renderer model is copy-on-apply on both platforms: a published node snapshot is never mutated in place. Stable protocol IDs and child order identify elements for SwiftUI `ForEach` and Compose `key`; regenerated UUIDs are not used for diffing. Event closures are rebuilt from the snapshot's event signatures, so changed registration IDs replace old bindings.

Controlled state rules:

- Controls display values derived from the latest node props on each update. Toggles, switches, checkboxes, radios, sliders, dropdowns, segmented controls, pickers, and progress values must visibly change when props change.
- A control never keeps its own copy of a controlled value inside `remember`/`@State` keyed by a stale prop. Only transient UI state (dropdown expanded, picker dialog open, active text draft) is local.
- Text fields keep a local draft keyed by stable node ID; the draft syncs from props only while unfocused, preserving in-progress typing during unrelated renders.
- Disabled state is checked at the control boundary. A stateful control has exactly one interaction path, so adding generic tap handling cannot produce duplicate events or intercept selection from its child controls.

SwiftUI retains native SwiftUI controls and applies complete prop-to-modifier/style mapping, including color, underline, font sizing, border, padding, fill/gap/alignment, picker values, and disabled state. Compose uses existing Material3/Foundation controls for the catalog: real text styling, borders/backgrounds, rows/columns/boxes/scroll containers with children, cards/badges/tooltips/modal/bottom-sheet layouts, actual dropdown options and selected value, date/time picker controls, segmented/tab selection, sliders/toggles/checkboxes/radios, progress, image/media/webview/camera/native-view hosts where supported, and a clearly labeled fallback for components whose native capability is unavailable. Existing data-driven event senders (`uiEventVoid/String/Bool/Double/Json` and `uiComponentEvent`) are selected according to the typed value; values are not stringified when the event contract is typed.

### 3. One callback encoder is the only native-to-BEAM path

`native/dala_nif/src/callbacks.rs` becomes the single canonical event encoder for platform services. `CallbackMessage` is extended to cover the complete documented event set:

- Bluetooth: adapter state, device found, connected, connect failed, disconnected, services discovered, characteristic read/written, notification received, and operation failures.
- WiFi: state changed, scan results, and scan errors.
- Motion: one combined accel/gyro/timestamp sample.
- NFC: tag with `tech`/`raw` plus an error event; existing webview and background messages remain unchanged.

All event atoms and map keys are static Rust atoms; runtime strings/bytes are encoded only as binaries. Complex payloads (scan lists, service lists, options) cross the native boundary as properly serialized JSON and are parsed in Rust, never assembled by string concatenation. Java's Android path uses a pure-Java payload builder that escapes JSON and is host-testable; iOS uses `NSJSONSerialization` or direct typed strings. Mutation of the dispatcher is mutex-protected, delivery copies the `LocalPid` and releases the lock before creating an `OwnedEnv`, and a missing/dead dispatcher or malformed UTF-8/JNI value drops or degrades safely without panicking or creating atoms. Characteristic values are delivered as binaries using the documented key names.

Every Android JNI callback stub currently implemented as log-only is wired to `callbacks::deliver`; missing Java native declarations/receivers callbacks (WiFi/motion/NFC/BLE state and GATT results) are added and routed through the same functions. iOS ObjC managers register all existing callback function pointers, not just found/connected, and invoke the Rust delivery functions directly. Existing duplicate motion/device callback senders are removed or routed through the canonical encoder so two formats cannot diverge.

Platform-service state machines are moved into testable, framework-free helpers where possible, with thin adapter code:

- **BLE**: both platforms serialize scan/connection state on one queue (Android dedicated handler/lock, iOS serial BLE queue), enforce one active scan, increment a scan generation on every start/stop, and capture that generation in timeout work so an old timeout cannot stop a newer scan. Duplicate start requests cancel and replace the prior scan deterministically. Connection/GATT/descriptor statuses are checked; failures emit `connect_failed`/operation-failed events or error results, unknown IDs and malformed UUIDs are rejected safely, and each notification callback has one emitter path.
- **Motion**: a single schedule tick per requested interval snapshots the latest requested sensor values, substitutes zero axes for an unrequested sensor, stamps Unix milliseconds, and sends one combined event. Stop cancels timers/unregisters once and is a no-op when not running.
- **NFC**: NDEF URI/text extraction uses bounds-checked parsing, produces valid UTF-8 or hex fallback for arbitrary bytes, and handles empty/malformed records. Session/scan state resets on completion, error, and cancellation; user/system cancellation is normal completion without an error event.
- **WiFi**: disconnected/unavailable queries return the documented map. Network names/addresses are escaped by the shared payload builder. Android registers and unregisters scan receivers idempotently, delivers one result or error, and owns a connectivity callback for state changes; iOS observes connectivity changes with `NWPathMonitor` to emit current-network updates and returns an explicit unsupported error from scan rather than silently doing nothing.
- **Elixir ingress enrichment**: native NFC events deliver `tech` and valid UTF-8 `raw`; the Elixir ingress adds `parsed` via `Dala.Ui.Scan.parse/1` before screen delivery so both platforms share one parser instead of duplicating NDEF formats in three native languages. Documented error/fallback shapes are updated alongside the new operation-error events.

### 4. Launchers are built from pure launch plans

Each launcher is split into a pure planning/validation layer and a thin FFI entry point. The plan owns argv strings, resolved paths, environment pairs, runtime flag overrides, and bridge readiness; the entry point only validates pointer/FFI inputs, publishes diagnostics, applies the plan, and calls `erl_start`.

- **Arguments**: argv is built as a `Vec<CString>` of real arguments only. The C pointer array is `args.len()` valid pointers followed by a null pointer; `argc` is exactly `args.len()`. The iOS empty-string sentinel that is currently counted in `argc` is removed, and Android gains the missing null terminator. Embedded NULs, invalid UTF-8/module names, and null C inputs fail with a diagnostic naming the bad value rather than `expect`/`unwrap` panics.
- **Paths and environment**: OTP root, ERTS bin, OTP app beams (with validated Documents fallback), boot file, and required library paths are checked before any environment write or runtime call. Android checks files/native-library directories are initialized and writable; path failures name the missing/unwritable path. Environment values come from the validated plan, all `set_var` calls are serialized under one mutex on iOS, and no `/tmp`/HOME fallback is used unless the fallback directory exists and is writable.
- **Bridge initialization**: Android validates the Java VM, activity/context, `filesDir`, and bridge class, clears pending JNI exceptions, and returns an explicit status instead of a void return. Initialization is serialized and idempotent; a failed initialization clears any partial context so later service/start calls fail safely. The native bridge ABI may return an `int` status because it is rebuilt with the runtime.
- **Single-shot startup**: a mutex/condvar state machine (`Idle → Preparing → Starting → Started | Failed`) reserves startup before doing work. Concurrent callers wait for the in-progress result; later callers get an idempotent already-started/already-failed outcome and never invoke `erl_start` twice. Startup state advances through runtime preparation, bridge initialization, runtime start, and terminal ready/error, published through the existing startup phase/error hooks (and the host UI's startup status) plus diagnostic files/logs.
- **Android runtime preparation**: aliases are created only at the intended bin paths. An existing matching symlink is left alone; a mismatched symlink may be replaced atomically; an existing regular file or directory at a required alias path is an error and is never deleted. Failures report the alias and cause before runtime entry.

Contract tests exercise the pure plan/state-machine/preparation functions directly. The platform entry points remain responsible for permission/main-thread details and call the same functions with real host context.

### 5. Host verification covers extracted logic and strict compile checks

Tests are layered by what can execute without hardware:

- **Protocol vectors**: update the vector generator and all four harnesses (Elixir tests, Rust protocol tests, Android JVM harness, iOS ObjC harness) for scalar tag 25 full-tree/patch/malformed cases, plus a generated-constant parity test.
- **Android JVM**: extend `android/tests/run_protocol_harness.sh` to compile the pure-Java protocol, scalar, Compose model/render-spec, payload builder, WiFi/scan, BLE state generation, motion tick, and NDEF parsing helpers with `javac -Xlint:all -Werror`, then run a self-contained assertion runner without Android SDK or device dependencies. Framework adapters (`DalaBridge` Android imports, Compose functions) stay thin over these helpers.
- **iOS host**: refactor Foundation-only parsing/equality/NDEF/payload/manager-state logic into sources compiled and executed by a Foundation harness and/or Swift test binary; UIKit/CoreBluetooth/CoreNFC/CoreMotion adapters remain typechecked against the simulator SDK. `ios/tests/run_swift_typecheck.sh` adds `-warnings-as-errors` for Swift and `-Werror` with the relevant nullability/format/unreachable-cast warnings for ObjC; no blanket `-w` suppression. Correctness warnings found in the existing sources are fixed rather than hidden.
- **Launchers and callbacks**: pure launch-plan, path validation, symlink-preparation, idempotency, and callback payload/encoder tests run with host Rust tests without platform target libraries (platform-only imports remain behind thin entry points). Callback tests cover every event variant, missing dispatcher, malformed values, and concurrent delivery. Android/iOS host tests for manager helpers cover generation timeouts, cancellation, NDEF records, and JSON escaping.
- **Device verification**: add the host test commands to the pre-device section of `docs/device_verification_runbook.md`; reserve matrix entries for real hardware/permission behaviors that host tests cannot establish (real BLE/NFC/WiFi scans, sensor timing on device, app boot). Every fixed defect gets a regression test that fails on the old helper/protocol behavior and passes after the change.

## Risks / Trade-offs

- **[Scalar tag 25 is incompatible with old decoders]** → Runtime and native bridges must be rebuilt together, which is already required for protocol changes; regenerate all vectors/constants and warn in protocol docs. Old and new binaries must not be mixed. There is no persistent decoded-tree storage, so a coordinated rollback only requires reverting code and rebuilding together.
- **[Full catalog parity on Compose is broad and could regress layout]** → Put prop/option resolution and fallback selection in the pure model so host tests cover component contracts, keep layout primitives native, and use explicit unsupported fallbacks rather than risky placeholder substitutes. Device matrix covers visual/interaction spot checks.
- **[Making warnings errors can surface unrelated existing warnings]** → Fix correctness warnings in touched native sources first; use targeted warning flags and `-Werror`/`-warnings-as-errors` without broad suppression, and keep host-compilable logic free of platform SDK dependencies.
- **[Callback threads can deadlock or reenter native managers]** → Never hold a service lock while encoding/sending to BEAM or invoking a callback into another layer; copy data out under lock, use serial platform queues and generation tokens, and test concurrent start/stop/delivery paths.
- **[Launcher changes can break boot only on device]** → Keep runtime semantics (flags, env names, boot paths) unchanged in the pure plan, assert exact argv/pointer termination and path checks on host, and preserve diagnostics plus device boot verification. Do not hide failures behind silent fallbacks.
- **[Typed values increase native model churn]** → Use small immutable scalar types and typed accessors; only tag 25 changes representation, while other tags keep their generated types.
- **[Host doubles can drift from real frameworks]** → Only extract framework-free logic for executable host tests; typecheck all real Swift/ObjC/Compose-facing code against SDKs and keep hardware-dependent behavior on the device matrix.

## Migration Plan

1. Land the schema/generator change with scalar support in Elixir, Rust, Android, and iOS decoders, patch handling, and regenerated vectors in one coordinated change set. Rebuild runtime and native bridges together (`mix dala.deploy --native` for apps) before verifying device rendering.
2. Update renderers, platform-service callback wiring/managers, and launchers alongside their host tests. The retained tree is in-memory only; no data migration is needed.
3. Run protocol vectors, Android JVM harness, iOS host/typecheck harness, Rust tests, and strict warning checks; then repeat the documented device verification boot and hardware-capability checks where applicable.
4. Rollback is a coordinated revert of the runtime and native layers followed by a native rebuild; do not roll back only one side because tag 25 interpretation differs. Regenerated vectors/constants roll back with the schema.
