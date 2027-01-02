# Changelog

All notable changes to Dala are documented here.

Format based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/);
versioning follows [Semantic Versioning](https://semver.org/).

## [0.21.0]

### Added

- **Protocol v5 typed scalar values** — `value`/`selected_value` (tag 25) now round-trip typed scalars (string, bool, int64, float64) across the Elixir encoder, Rust decoder/retained tree, Android/iOS decoders, and patch application, with golden vectors and malformed-scalar coverage.
- **Native platform service hardening** — Android/iOS WiFi, Bluetooth LE, Motion, and NFC bridges now use typed state helpers/parsers, route callbacks through the Rust callback encoder, and handle lifecycle/error cases more safely (deterministic scan/connection state, safe payload parsing/escaping, interval-based motion samples, NDEF parsing/fallbacks).
- **Embedded BEAM launcher hardening** — iOS/Android launcher startup planning/state modules validate argv/env/runtime paths, coordinate idempotent startup, and surface actionable startup diagnostics.
- **Host-native verification harnesses** — added/expanded JVM, Objective-C/Swift, and Rust host harnesses and scripts for protocol vectors, platform state helpers, launcher planning, and native compile checks; device verification runbook/matrix updated for native-runtime verification.

### Changed

- **Native build scripts are target/environment-aware** — iOS/Android Rust build helpers and example/project build wiring select requested simulator/device/emulator targets and ABIs, resolve host/toolchain paths, verify expected outputs, and fail with actionable diagnostics for missing prerequisites or unknown selectors.
- **iOS/Android UI render parity** — SwiftUI/Compose renderers and node/model decoding handle typed widget values and prop/state/event updates more consistently across the component catalog.

### Fixed

- **NFC ingress normalization** — Elixir message ingress normalizes NFC tag payloads and preserves documented native platform event shapes safely.
- **Renderer encode errors** — binary protocol encoding reports structured property-encoding errors (`Dala.Ui.Renderer.EncodeError`).

## [0.20.0]

### Changed

- **DSL build/verify diagnostics** — `Dala.Spark.DslVerifier`, `Dala.Spark.DslCompileHook`, `Dala.Spark.Dsl`, and `mix dala.verify --dsl` now report actionable diagnostics with consistent severity, module/screen context, source `file:line` when available, nested component path breadcrumbs (e.g. `screen > column > row > text`), and fix hints. Compile-time verification no longer labels error-level issues as warnings before raising.

## [0.19.2]

### Fixed

- **Android 16 KB native build alignment (in-repo build paths)** — enforced 16 KB ELF alignment (`max-page-size=16384`, `common-page-size=16384`) across repo-owned Android native build entry points: `android/jni/Android.mk` now exports the link flags (no longer comment-only), the verify_app Android CMake passes both 16 KB Rust link args in `RUSTFLAGS`, and Android-target-scoped Cargo `rustflags` defaults were added for `android/jni/rust`, `native/dala_nif`, `native/dala_onnx`, and `native/dala_gpu` (no hardcoded NDK linker path).

## [0.19.1]

### Fixed

- **Fix build for Android bridge**.

## [0.19.0]

### Changed

- **BREAKING: Background execution API** — removed `Dala.Platform.Background.keep_alive/0,1` and `stop/0,1` (silent iOS audio-session keep-alive; returned `:ok` from no-op NIFs) and replaced them with lease-based `acquire/1,2` and `release/1,2`.
  - `acquire/2` returns `{:ok, %{id: lease_id, mode: :finite_task | :foreground_service}}` or `{:error, :invalid_request | :unsupported | :not_configured | :permission_denied | :unavailable}`. Missing/unloaded native implementation returns `{:error, :unsupported}` (no crash, no fake success).
  - `release/2` is idempotent (`:ok` for expired/already-released/unknown lease ids).
  - **iOS:** finite `UIApplication` background task (`beginBackgroundTaskWithName:expirationHandler:`). Expiration ends the task and delivers `{:background, :expired, lease_id}` to the acquiring process. Dala does **not** start a silent audio session and does **not** add `UIBackgroundModes` `audio`.
  - **Android:** app-declared foreground service with an ongoing notification and declared `dataSync` type/permissions. Missing config/permission/start rejection returns structured errors; last active lease stops the service/notification.
  - Native NIF contract: `background_acquire/4` / `background_release/1`.
  - Generated `dala_new` iOS projects and bundled examples no longer declare `UIBackgroundModes` `audio` by default; Android bridge/service templates updated to the lease contract.
  - `dala_dev` battery bench/preflight updated to use the public lease contract (no silent-audio keep-alive / no removed NIF export checks).
  - **Migration:** replace `keep_alive()/stop()` with `acquire/1` + `release/1`, handle `{:background, :expired, lease_id}` / `{:background, :failed, lease_id, reason}`, and keep `UIBackgroundModes` `audio` only for apps that genuinely play background audio.

## [0.18.0]

### Added

- **Distribution status API** — added `Dala.Connectivity.Dist.status/0` (delegated as `Dala.Dist.status/0`) to report resolved node/port/platform and startup outcome for Erlang distribution.

### Changed

- **Android distribution startup** — `Dala.Connectivity.Dist.ensure_started/1` now records startup status and waits for ADB-tunnelled EPMD readiness with configurable `:epmd_timeout`/`:epmd_poll` options before starting distribution (pinned dist port, `start_epmd: false`).
- **iOS boot distribution config** — iOS boot honors `DALA_DIST_PORT`, `DALA_NODE_SUFFIX`, and `DALA_DIST_COOKIE`; defaults align with the shared dist-port contract and use a deterministic derived development cookie fallback when no cookie is provided (no hardcoded shared secret).

### Fixed

- **Android 16KB page-size compatibility** — Android Rust/JNI build paths now enforce 16 KB ELF alignment (`max-page-size`/`common-page-size=16384`) in build scripts and legacy `Android.mk`; verify-app Android build config/CMake checks were updated with clearer toolchain/JDK guidance for 16 KB-compatible builds.
- **DSL handler verification** — `Dala.Spark.DslVerifier` recognizes canonical 4-arity `handle_event/4` handlers (`%Dala.Event.Address{id: ...}`) so handler warnings/verification include address-based handlers.

## [0.17.1]

### Fixed

- **OTP runtime release download references** — replaced stale GenericJam release URLs/links in `guides/troubleshooting.md` and `guides/agentic_coding.md` with the canonical `Dala-Framework/dala` location used by OTP runtime downloads.

### Added

- **OTP runtime distribution spec** — archived OpenSpec change/spec (`otp-runtime-distribution`) documenting the canonical pinned OTP runtime asset publication and verification requirements.

## [0.17.0]

### Added

- **ExBurn 0.8.0 mobile runtime support** — `Dala.ML.Burn.Mobile` wraps
  `ExBurn.Mobile` for runtime platform/architecture detection, mobile status,
  canonical target-triple resolution (`EX_BURN_TARGET` /
  `config :ex_burn, :mobile_target`), NIF load/diagnostics reporting,
  capability flags, and recommended mobile serving options. Diagnostics and
  inspection helpers return safe results/errors when ExBurn mobile runtime is
  unavailable or target overrides are invalid.
- **Mobile serving defaults passthrough** — `Dala.ML.Burn.Serving` documents and
  passes through ExBurn 0.8.0's opt-in `:mobile` option (memory-conscious
  defaults: `batch_size: 8`, `batch_timeout: 50`, `partitions: 1`,
  `padding: false`) while preserving explicit-option precedence and existing
  default behavior.

### Changed

- Bumped optional `ex_burn` dependency from `~> 0.7` to `~> 0.8` (lock updated to
  `ex_burn 0.8.0`, including its `rustler_precompiled` dependency).
- Updated ExBurn guide/AGENTS notes to reflect ExBurn 0.8.0 mobile support and
  clarify quantization semantics: NIF tensor storage remains f32-only (value
  rounding, not reduced-precision storage).

## [0.16.0]

### Added

- **Screen DSL inline expressions** — component prop values and `if`/`unless`
  conditions / `for` filter-id expressions now accept general ref-bearing
  Elixir expressions evaluated at render time (e.g.
  `selected: @plan == "starter"`, `@count + 1`, `!@flag`, string
  interpolation with refs), removing the need for `compute/1` in common cases.
  Ref-free unsupported expressions still fail with actionable guidance pointing
  to `@ref` or `compute/1`.

### Fixed

- **Clean compile without optional ML/GPU deps** — added per-module
  `@compile {:no_warn_undefined, [...]}` annotations for optional `Nx`/`Axon`/
  `Polaris`/`ExBurn`/`ExCubecl` references across ML, GPU, and media modules so
  `mix compile` no longer emits undefined-module warning noise when optional
  dependencies are not loaded.

## [0.15.1]

### Fixed

- **Optional ML deps compile on Elixir 1.18** — fixed dependency compilation
  failures when apps use `dala` without optional Nx/Axon/ExBurn/ExCubeCL
  packages. Replaced compile-time optional-dep struct patterns that triggered
  Elixir 1.18 type-check errors (`%ExBurn.Model{}` / `%Nx.Tensor{}` in
  `Dala.ML.Pipeline`) with runtime `is_struct/2` guards, audited the same
  pattern in `Dala.ML.Inference`, and guarded `Dala.ML.Burn` NifHelper wrappers
  (`nif_helper_gpu_available?/0`, `nif_helper_device_name/0`) to return safe
  fallbacks when `ExBurn.NifHelper` is unavailable.

## [0.15.0]

### Added

- **Message bus ergonomics** — `Dala.Message.send/4` and `Dala.Message.reply/4`
  for building and dispatching validated `:dispatch` contract messages with
  source/channel/meta/reply_to/correlation_id options. `reply/4` preserves the
  original correlation id and requires `meta.reply_to`. Added
  `Dala.Message.default_source/0`, `source_from_opts/1`, `build_meta/1`, and
  `merge_meta/2`. `Dala.Message.dispatch/2` and `emit/2` accept
  `{:screen, identifier}` targets resolved through `Dala.Screen.Manager`.
- **Screen messaging API** — `Dala.Screen.send_message/4`, `emit_message/4`,
  and `dispatch/2` (by pid/id/name) for sending raw terms or canonical contract
  messages to active screens. `Dala.Screen.Manager.resolve/1` and `info/1`
  expose live screen lookup, and manager dispatch resolves by pid, registered
  name, or integer id with stale-entry cleanup.
- **Component messaging & lifecycle context** — `Dala.Component.emit/4`,
  `send_message/5`, and `lookup/2` for validated screen↔component dispatch over
  the message contract. `Dala.ComponentRegistry.lookup_by_id/2` and
  `cleanup_dead/2` support id-based lookup/cleanup. `Dala.Socket` carries
  `screen_pid`/`component_id` context (`screen_pid/1`, `component_id/1`) for
  mounted component sockets.
- **Canonical message/event callbacks** — screens and native-view components may
  implement optional `handle_message/2` to receive unwrapped `%Dala.Message{}`
  structs (with fallback to existing `handle_info/2` behaviour). Native-view
  components may implement optional `handle_event/4` to receive canonical
  `{:dala_event, %Dala.Event.Address{}, event, payload}` envelopes.
- **Unified ML model workflow** — `Dala.ML.Model` is now a portable model handle
  with versioned/checksummed `save/2`/`load/1` artifacts, `info/1`,
  `unique_id/1`, and backend handle constructors. `Dala.ML` adds
  `fit/fit_tabular/fit_text/fit_vision`, `evaluate/3`, unified `predict/3`,
  `predict_batch/3`, `release/1`, and `save/load/info` delegations.

### Changed

- `Dala.Event.Target` resolves `{:component, id}` through `Dala.ComponentRegistry`
  when a component is not present in the caller's ancestor chain, returning
  deterministic not-found/dead-target errors.
- Screen and native-view message handling normalizes callback results, preserves
  legacy delivery for raw/device messages, and drops canonical UI events whose
  target process is no longer alive instead of dispatching to a dead pid.
- Screen manager ETS access is guarded for missing-table/safe-lookup cases and
  stale dead registrations are cleaned up consistently.
- ML model artifact loading validates magic/version/size/checksum and decodes
  payloads in safe mode; inference/training APIs are unified around
  `%Dala.ML.Model{}` handles while retaining legacy backend model inputs.

## [0.14.0]

### Breaking

- **UI binary protocol v5** — the canonical schema is now `priv/protocol/v5.json`
  with the 20-byte header
  `[magic][u16 version=5][u16 flags][u8 msg_type][u8 reserved][u64 render_gen][u32 count]`.
  Node records carry per-node event bindings (`[u16 event_count][u8 event_kind][u64 reg_id]...`),
  patch frames add `update_events` (0x0A), and stale/equal render generations are
  rejected. Protocol v4 payloads are rejected; runtime and native bridges must be
  rebuilt together (`mix dala.deploy --native`).
- **Canonical UI event delivery** — native UI events arrive as
  `{:dala_native_event, reg_id, kind, payload}`, resolve through
  `Dala.Ui.EventRegistry` to `{:dala_event, %Dala.Event.Address{}, event, payload}`,
  and call `handle_event/4` by default. Legacy `handle_event/3` shapes require
  `use Dala.Screen, event_delivery: :legacy`; legacy delivery is never sent alongside
  canonical events. Event handler props are no longer encoded as property TLV tags.
- **NIF/FFI event bridge** — `register_tap/1`, `clear_taps/0`, and `set_taps/1` are
  replaced by `set_event_dispatcher/1`; typed C ABI senders
  (`dala_ui_event_void/string/bool/double/json`, `dala_ui_component_event`) are owned
  solely by `native/dala_nif/src/ffi.rs`, and duplicate no-op stubs were removed from
  `native/dala_beam`.

### Added

- `Dala.Ui.EventRegistry` — generation-scoped, monotonic `reg_id` allocation and
  address/target resolution with stale-event dropping.
- `Dala.Event.Legacy` — opt-in legacy screen shim for canonical-to-`handle_event/3`
  translation (tap/change/list select/focus/blur/submit/select/compose/gestures/scroll).
- `Dala.Test.change/3` for canonical change events; `Dala.Test.tap/2` now injects
  canonical events through `Dala.Screen.Screen.inject_event/5`.
- Android Kotlin + Jetpack Compose library configuration and Compose renderer sources
  (`DalaComposeRenderer.kt`, `DalaUiState.kt`) with a host-testable coalescing pipeline
  (`DalaUiPipeline.java`, `DalaComposeModel.java`) and JNI typed event senders.
- Android patch application (`DalaBinaryProtocol.applyPatches`, `DalaBridge.applyPatches`)
  with generation checks and transactional retained-tree updates.
- iOS v5 event binding wiring in `DalaNode.m` using typed senders, and lossless
  coalescing main-thread update pipeline in `DalaViewModel.swift` (replaces lossy
  16ms throttle).
- v5 golden vectors/harnesses across Elixir, Rust, Objective-C, and JVM; iOS
  ObjC/Swift typecheck script; Android UI pipeline host harness; NIF symbol-ownership
  checks in `test/dala/nif_bridge_contract_test.exs`.

### Changed

- Rust render/patch NIFs serialize through `RENDER_LOCK`, enforce generation
  monotonicity, commit transactionally, and never hold the retained-tree lock across
  native platform calls.
- `Dala.Ui.NativeView.Server` decodes component payload JSON safely with `Jason.decode/1`
  (no atom creation), and drops malformed payloads/unknown events safely.
- Docs updated for protocol v5 and canonical events (`guides/binary_protocol.md`,
  `render_engine.md`, `ui_render_pipeline.md`, `event_model.md`, `events.md`,
  `event_audit.md`, `AGENTS.md`).

## [0.13.0]

### Breaking

- **SQLite → CubDB.** Default app persistence in generated native/LiveView
  projects and `examples/verify_app` now uses CubDB (`cubdb ~> 2.0`) instead of
  Ecto + `ecto_sqlite3`/`exqlite`. Generated apps no longer ship Ecto repos,
  schemas, migrations, or SQLite NIF build steps; data lives under
  `<DALA_DATA_DIR>/cubdb/` (or `priv/data/cubdb/` off-device). Existing SQLite
  `app.db` files are left untouched and are not auto-migrated.
- Removed the `dala_static_sqlite_nif` / `static_sqlite_nif` Rust static NIF
  table feature flags and the SQLite NIF registration; native driver tables now
  keep a single static NIF table.
- `dala_dev` build/deploy/release tooling no longer compiles, links, symlinks,
  bundles, or requires exqlite/sqlite3 NIF artifacts.

### Added

- Screen DSL: `computed` attributes for derived render-time values, and shared
  reusable `defui` components via `Dala.Spark.Components` / `use Dala.Spark.Dsl, components: [...]`.
- `Dala.Renderer.fetch_path/2` for nil-safe nested map/struct/list path lookup.

### Changed

- Screen DSL hardening: duplicate `screen`/attribute validation, stricter
  attribute typing, compile-time validation of local/imported `defui` component
  calls, and clearer compile diagnostics for DSL authoring errors.
- Component/widget parity: component registry now declares positional DSL args;
  `list_item` is a container component with a widget constructor; widget modules
  build nodes through `Dala.Ui.Component.build_node/3` for registry-driven prop
  normalization and consistent defaults/transforms.
- Platform/hardware/connectivity wrappers accept an optional native module
  argument (defaults preserved) to support deterministic testing/DI.
- Test coverage config ignores `Dala.Platform.Native` (NIF-replaced module not
  instrumentable by Erlang cover).

### Fixed

- `Dala.Storage.resolve_dir/1` returns `{:error, :unknown_location}` for invalid
  locations instead of falling through unexpectedly.

## [0.12.1] - 2026-12-28

### Fixed

- Removed stale `lib/dala_preview/**` prototype modules that referenced
  `Phoenix.LiveView` (a dev/test-only dependency) from the Hex package. This
  fixes `mix dala.install` failing to compile `dala` in fresh projects with
  `module Phoenix.LiveView is not loaded and could not be found`.
- Added package `exclude_patterns` and a release packaging regression test so
  dev-only modules and dev/test-only dependency references cannot leak into
  shipped `lib/` sources.

  Existing projects locked to `dala` 0.12.0 can upgrade with
  `mix deps.update dala`.

## [0.12.0] - 2026-12-27

### Breaking

- **UI binary protocol v4** — canonical schema in `priv/protocol/v4.json` with
  generated constants (`mix dala.protocol.gen`) for Elixir, Rust, Objective-C,
  and Java. Header is now `[magic][u16 version=4][u16 flags][u8 msg_type][u8 reserved][u32 count]`;
  node records include `layout_hash`; properties use self-delimiting
  `[u8 tag][u16 len][payload]` TLV entries; patch frames carry an exact opcode
  count with no frame markers; `PATCH_NODE` uses a 64-bit field mask; v3
  payloads are rejected with an unsupported-version error.
- **Native rebuild required** — runtime and native bridges must be rebuilt
  together (`mix dala.deploy --native`) because the wire format and native
  decode entry points changed.

### Added

- `Dala.Storage` facade (`resolve_dir/1`, `dir/1`, `resolve_path/2`) with safe `{location, relative_path}` handling and documented location errors.
- `Dala.Setup` feature requirement model (`requirements/1`, `check/2`, `apply/2`) covering Bluetooth, WiFi, and storage platform requirements, with structured per-requirement results.
- `Dala.Storage.Blob.release/1` for explicit native blob handle release.
- Shared golden vectors in `priv/protocol/vectors/` with Elixir, Rust,
  Objective-C, and host-JVM Java harnesses
  (`ios/tests/run_protocol_harness.sh`, `android/tests/run_protocol_harness.sh`).
- `Dala.Ui.Renderer.Decoder` v4 reference decoder and canonical
  `Dala.Protocol.Hash` (FNV-1a layout hashes, matching Rust/native).
- iOS pure-Foundation `DalaBinaryProtocol` v4 decoder/applier, `DalaNode`
  conversion, and `DalaViewModel.applyPatches` returning success/failure.
- Android `DalaBinaryProtocol.java` v4 decoder wired into
  `DalaBridge.setRootFromBinary` (returns boolean); `applyPatches` reports
  not-supported so the renderer uses its full-tree fallback.
- NIF bridge contract tests (`test/dala/nif_bridge_contract_test.exs`) and
  full declaration/export parity (126 NIFs).

### Changed

- Storage location resolution falls back to a deterministic writable host directory when native storage is unavailable; missing native capabilities return structured errors instead of crashing.
- Async storage APIs (`Dala.Storage.Files.pick/2`, `Dala.Storage.Apple.save_to_photo_library/2`, `Dala.Storage.Android.save_to_media_store/3`) deliver documented result/error messages to the calling process.
- Setup automation targets the current project (or an explicit root), packages setup assets under `priv/setup/` (with `scripts/` wrappers), and applies platform config changes idempotently without runtime `Mix.shell/0`.
- `mix dala.setup_bluetooth_wifi` / `mix dala.bt_setup` delegate to the shared setup implementation while preserving existing switches.
- Plugin metadata is normalized across DSL styles with canonical module identity/name aliases, default protocol version aligned to runtime, and duplicate component/prop/event rejection.
- Plugin registry/lifecycle hardened for deterministic indexing, atomic conflict handling, structured transition/dependency errors, and behaviour-based auto-registration with configurable filtering.
- Render dispatch is full-tree-first: initial render sends a full tree, later
  renders send patches, and `:not_supported`/patch failures fall back to a
  full-tree render.
- Rust protocol NIFs (`set_root_binary`, `apply_patches`) are DirtyCpu,
  bounds-checked, transactional, release the retained-tree lock before native
  calls, and return `{:error, reason}` for malformed/native failures.
- Restored missing NIF wrappers into domain modules (`native/dala_nif/src/nifs/`),
  including device, media, connectivity, UI/test harness, settings, blobs,
  texture/video, and platform APIs; fixed `wakelock_enabled?` export name.
- CoreML/ONNX calls route through `Dala.Native` -> `Dala.Platform.Native` NIFs
  with documented host fallbacks; ONNX placeholder availability reports false
  on host.

### Fixed

- Full-tree decoder now retains every node recursively; `layout_hash`, TLV
  properties, all 58 kinds, and all 29 canonical property tags decode
  consistently across languages.
- `encode_tree_with_taps` recursive node count and multi-branch tap handle
  accumulation; `Diff` field masks cover extended tags and fall back to
  `update_props` for untagged/removed props.
- Removed unsafe `GLOBAL_ENV`/`transmute` callback cache in favor of Rustler
  `OwnedEnv` callback delivery; removed committed `.bak`/`.orig`/`.rej`
  patch artifacts.
- Blob operations handle invalid/released/out-of-range references safely without crashing or reusing freed handles.
- Plugin manifest/protocol decoding validates untrusted input without creating atoms from unknown strings and returns structured bounds/format errors.
- Plugin native-view component events dispatch to `handle_event/3` with persisted runtime state; failed handlers are logged without killing the component.

## [0.11.0] - 2026-12-27

### Added

- `Dala.Gpu.Compute.runtime_info/0` and `select_runtime/1` pass-throughs for ExCubecl 0.9 runtime/backend selection.
- Test coverage for previously untested modules/wrappers: `Dala.Node`, `Dala.Event` facade, `Dala.Gpu.Compute`/`Buffer`/`Kernel`/`Pipeline`, `Dala.ML.Gpu.Inference`, `Dala.Media.Gpu.Processor`, and `Dala.ML.Burn*` wrappers, plus edge-case expansions in diff/renderer/socket/theme tests.

### Changed

- Bumped optional ML/GPU dependency targets: `nx ~> 1.1`, `emlx ~> 0.6`, `polaris ~> 0.2`, `scholar ~> 0.5`, `nx_signal ~> 0.4`, `axon ~> 0.9`, `ex_cubecl ~> 0.9`, `ex_burn ~> 0.7`.
- Adapted GPU compute wrappers to ExCubecl 0.9 API contracts (pipeline params passed as maps; buffer binary upload path).

### Fixed

- ExCubecl 0.9 pipeline compatibility: pass kernel params as maps in `Dala.Gpu.Compute.Pipeline` and `Dala.ML.Gpu.Inference` (removed binary term encoding).
- `Dala.ML.Gpu.Inference.load_model/1`: avoid pre-building placeholder pipeline stages with invalid buffer refs (ExCubecl 0.9 NIF resource contract); pipeline stages are bound at predict time.

## [0.10.1] - 2026-12-27

### Added

- **UI component catalog (Elixir-side)** — new components `dropdown_select`,
  `link`, `pager`, `rich_text`, `swipe_actions` added to `Dala.Ui.Component`
  registry, widget constructors (`Dala.Ui.Widgets.*`), and Spark DSL surface
  (auto-derived from registry), with docs/examples.
- **Native renderer parity** for the 5 new components:
  - iOS: `DalaNode` binary decode/prop mapping + SwiftUI cases for dropdown/link/pager/rich_text/swipe_actions.
  - Android template: `DalaNode`/JSON+binary decode, `setRootFromBinary`, and Compose renderers for the 5 components.
  - Encoder/renderer: new prop/event handle encoding (`on_change`/`on_action`/`on_dismiss`), tap registration path, stable kind bytes preserved.
- **Tests** for new component contracts and renderer encoder kind/prop mapping.

### Changed

- `Dala.Ui.Renderer.Encoder` uses a stable explicit component-kind order
  (preserves legacy indices, appends new components) and falls back to
  deterministic registry-derived kinds for unknown components.
- Android/iOS templates: removed deleted C/ObjC source references from CMake/build scripts and added missing Android template stubs.

### Fixed

- iOS `DalaNode` binary decode alignment and kind-byte mapping to encoder order.
- iOS duplicate `showIndicator` property / broken `fromBinary` selector / `DalaViewModel` UInt cast.
- NIF `register_tap/1` returns integer handle (was `:ok`).

## [0.10.0]

### Added

- **Spark DSL `for` comprehensions** — `for item <- @items do ... end` renders
  at expansion time; optional keyed form `for item <- @items, id: item.id do`
  gives rows stable ids (`<parent>:item-<key>`) so the diff engine patches
  individual rows.
- **`defui` local components** — reusable UI fragments inside a screen module
  with positional parameters; call sites splice returned nodes as siblings.
  Compile-time arity/block validation; defui params cannot cross loop bounds.
- **Compile-time ref checking** — undeclared `@ref`s emit compiler warnings
  (they previously rendered empty silently).
- **Strict prop validation** — unknown props on any component now fail the
  build with did-you-mean suggestions instead of being dropped by `struct/2`.
- **Prop-call style rejected** — `column do gap :space_sm end` fails with a
  hint pointing at keyword args.
- **Unknown components fail verification** — parsed as `:unknown_component`
  markers and reported as compile errors instead of silently dropping the
  subtree.
- **`unless` branch swap** — desugars to a conditional's ELSE branch (no
  negation AST); conditions validated at parse time (refs, literals,
  compute fns only).
- **Screen-name inference** — omit `name:` to derive it from the module name
  (`MyApp.CounterScreen` → `:counter`).
- **Handler diagnostics** — missing/unused `handle_event` clauses reported via
  `@after_verify` on every `mix compile`; clause heads read from beam debug_info.
- **`mix dala.verify --components --markdown-output <path>`** — generates a
  component reference doc from the registry.
- **`Dala.Renderer` facade additions** — `encode_set_text/2`,
  `encode_register_string/2`, `encode_event/4`, `encode_patch_node/3`,
  `compute_layout_hash/1`.
- **`Dala.Diff.compute_field_mask/2`** facade over `Dala.Ui.Diff`.
- **`Dala.Ui.Widgets.variant_presets/0`** — single source of truth for text
  variants, shared with compile-time verification.
- **Plugin component support in NativeView** — plugin components
  (`{:plugin_component, type}`) skip BEAM-side mount/update/event callbacks;
  native side owns rendering.
- **CI workflow** (`.github/workflows/elixir.yml`) — format / credo / test
  matrix + dialyzer job.
- **Dialyzer** config (`priv/plts`, ignore-warnings file).

### Changed

- **ML/GPU deps are now optional** (`nx`, `emlx`, `polaris`, `scholar`,
  `nx_signal`, `axon`, `ex_cubecl` ~> 0.8, `ex_burn` ~> 0.6). Core runtime
  works without them; all calls are runtime-guarded via
  `Code.ensure_loaded?`. Apps using ML add these to their own mix.exs.
  - `Dala.ML.setup/0` returns `{:error, :nx_not_available}` when Nx is absent;
    new `Dala.ML.nx_available?/0`.
  - `Dala.ML.benchmark/1` uses deterministic matrices (no Nx.Random), isolates
    the Burn benchmark in a supervised process with a 10s timeout.
- **`Dala.Ui.List.expand/4`** — accepts a list of root nodes and screen
  assigns; expands DSL `conditional` and `for` nodes at render time.
- **`Dala.Screen.do_render/3`** — passes assigns into list expansion; patch
  rendering routed through the `Dala.Renderer` facade.
- **WebVTT parser** accepts an optional cue identifier line before timings.
- **SRT parsing** no longer crashes on malformed cues (error tuples propagate).
- Version bump 0.8.1 → 0.9.0.
- Docs: `guides/spark_dsl.md` and `skill-generate-screen-dsl.md` rewritten for
  the new DSL surface; example apps migrated to flat sections + `for`/`defui`.

### Fixed

- `Dala.Setup` pointed at removed modules (`Dala.Bluetooth`,
  `Dala.WiFi`) → now `Dala.Hardware.Bluetooth` / `Dala.Connectivity.Wifi`.
- Verifier line extraction handled Spark anno metadata variants incorrectly.
- Multi-word component types mangled by `String.downcase/1` in verifier →
  `Macro.underscore/1`.
- Unset (`nil`) event-handler props no longer flagged as phantom handlers.

### Known issues

Found in review of this changeset — fix before release:

- **`for` bodies reject documented features** (`render.ex` evaluates children
  at compile time with empty assigns): `@ref` and `compute(fn)` inside a `for`
  fail compilation with a cryptic "undefined variable assigns"; nested `for`
  crashes with "cannot escape #Function".
- **Duplicate node ids within rows**: all siblings at each depth share one id
  (`row_id` / `"#{row_id}:c"`), clobbering explicit ids and producing colliding
  `update_props` patches from `Dala.Diff`.
- **Handler collection misses conditional branches and tuple events** — false
  "never referenced" warnings; handlers referenced only inside `if/unless` or
  via `{tag, arg}` tuples are invisible to missing-handler checks too.
- **Spark extension verify callback rejects tuple event values**
  (`dsl.ex verify_entity`) — every compile of screens using `{tag, arg}`
  events prints "Exception while verifying".
- `examples/demo_app` cannot compile: path dep pulls in `dev_tools/` which
  needs `phoenix_live_view`.
- CI: workflow triggers on `main` but default branch is `master`; dialyxir
  invoked with invalid `--plt <path>` usage.
- `NOTICE` deleted — removes MIT attribution for original Mob code.

## [0.8.1]

Maintenance release (see git history).

## [0.8.0]

- New components: `:skeleton`, `:empty_state`, `:avatar`, `:stepper`, `:grid`.
- Accessibility props on all components (`accessibility_label/hint/role/value/hidden`).
- Theme API additions (`Dala.Theme.resolve/1`, `set_accent/1`,
  `prefers_reduced_motion/0`, custom adaptive themes, line-height tokens).
- Expanded icon set (28 → 104 logical names).
- DSL verification (`Dala.Spark.DslVerifier`, `mix dala.verify`).
- Incremental rendering via diff engine (`Dala.Diff`, patch-based updates).
- Bluetooth/WiFi APIs (`Dala.Hardware.Bluetooth`, `Dala.Connectivity.Wifi`).
- Plugin lifecycle with capability registration.
- GPU compute via EXCubeCL integration.
- Dev-only UI preview/designer tool (`Dala.Designer`).

## [0.7.x]

- Media runtime (video, scene graph, clock, filters, subtitles, adaptive
  bitrate, GPU surface).
- ExBurn (Burn) bridge: Nx backend, training loop, serving, model management.
- ML stack unification (`Dala.ML.setup/0`, CoreML bridge, ONNX placeholder).

## [0.6.x]

- Event system (`Dala.Event.*`), platform APIs (background, linking, settings,
  state), storage/blob/files, WebView interact API, motion sensors, NFC.

[Unreleased]: https://github.com/manhvu/dala/compare/v0.21.0...HEAD
[0.21.0]: https://github.com/manhvu/dala/compare/v0.20.0...v0.21.0
[0.20.0]: https://github.com/manhvu/dala/compare/v0.19.2...v0.20.0
[0.19.2]: https://github.com/manhvu/dala/compare/v0.19.1...v0.19.2
[0.19.1]: https://github.com/manhvu/dala/compare/v0.19.0...v0.19.1
[0.19.0]: https://github.com/manhvu/dala/compare/v0.18.0...v0.19.0
[0.18.0]: https://github.com/manhvu/dala/compare/v0.17.1...v0.18.0
[0.17.1]: https://github.com/manhvu/dala/compare/v0.17.0...v0.17.1
[0.17.0]: https://github.com/manhvu/dala/compare/v0.16.0...v0.17.0
[0.16.0]: https://github.com/manhvu/dala/compare/v0.15.1...v0.16.0
[0.15.1]: https://github.com/manhvu/dala/compare/v0.15.0...v0.15.1
[0.15.0]: https://github.com/manhvu/dala/compare/v0.14.0...v0.15.0
[0.14.0]: https://github.com/manhvu/dala/compare/v0.13.0...v0.14.0
[0.13.0]: https://github.com/manhvu/dala/compare/v0.12.1...v0.13.0
[0.12.1]: https://github.com/manhvu/dala/compare/v0.12.0...v0.12.1
[0.12.0]: https://github.com/manhvu/dala/compare/v0.11.0...v0.12.0
[0.11.0]: https://github.com/manhvu/dala/compare/v0.10.1...v0.11.0
[0.10.1]: https://github.com/manhvu/dala/compare/v0.10.0...v0.10.1
