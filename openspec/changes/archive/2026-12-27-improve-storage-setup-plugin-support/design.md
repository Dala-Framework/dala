# Design

## Context

See `proposal.md` for the motivation and the three new spec deltas for externally visible behavior. Current implementation constraints that shape the approach:

- `lib/dala/storage/storage.ex` defines `Dala.Storage.Storage`; docs and `guides/storage.md` call `Dala.Storage.*`, which does not exist. `Storage.dir/1` passes a location atom to a NIF whose Rust side decodes a string and whose host/platform implementations are stubs, then calls `IO.iodata_to_binary/1` on the result. Location-relative input is not supported consistently, and tests only exercise raw absolute paths.
- Async storage/file-picker APIs call NIFs that do not carry a delivery target in Elixir; the Rust platform functions are logging stubs. `Dala.Storage.Blob` docs point at nonexistent `Dala.Blob`, and blob handles live in a Rust map with no release path.
- `Dala.Setup.Ios` resolves its script relative to `:code.priv_dir(:dala)/../scripts`, which is absent from Hex packages (`mix.exs` excludes `scripts/`) and defaults to the dependency's own `ios/` directory rather than the user project. `Dala.Setup.Setup.print_diagnostic/0` calls `Mix.shell/0` from runtime code. `mix dala.setup_bluetooth_wifi` looks in project-relative `scripts/` and falls back to modules that still resolve the dependency directory.
- Plugin moduledocs/examples describe features partially implemented. `Dala.Plugin.auto_register/0` checks the non-existent `:__behaviour__` attribute instead of BEAM's `:behaviour`, `Registry` keys plugins by `plugin.name` while `get_plugin/1`, `Lifecycle`, and `unregister/1` use module names, capability entries duplicate on re-register, and `Manifest.register_from_manifest/1` calls `String.to_atom/1` on untrusted strings. `Dala.Plugin.Protocol.decode_event/1` uses `String.to_atom/1` and crashes on malformed binaries. `Dala.Ui.NativeView.Server` treats plugin components as opaque and never invokes `handle_event/3`.

## Goals / Non-Goals

**Goals:**

- One predictable Elixir contract per area: storage facade/location/path/blob/async delivery; setup check/apply/diagnostics with packaged assets and project-root targeting; plugin identity/registry/lifecycle/manifest/protocol/UI-event behavior.
- Keep existing public entry points working where possible; expose structured `{:ok, _} | {:error, reason}` results for new/changed fallible paths.
- Make all three areas testable on a host without a device or NIF, with explicit errors or documented fallback when native support is unavailable.
- Keep changes aligned with the existing `nif-bridge` contract (declaration/export parity, dirty schedulers, structured errors) rather than duplicating it.

**Non-Goals:**

- No new dependencies or protocol redesign outside plugin storage/event validation.
- No generated-app template (`dala_new`) rewrite in this change; runtime/NIF contracts will be written so template work can follow without changing the Elixir API. Platform-native picker/media implementations that require template bridge methods are tracked as explicit follow-up work.
- No automatic plugin initialization at app startup beyond existing registration/lifecycle APIs (auto-registration registers; `init_all`/`activate` remain explicit).
- No changes to unrelated storage media APIs, GPU/ML, or UI renderer protocol v4.

## Decisions

### Storage

1. **Facade + compatibility implementation**
   - Add `lib/dala/storage.ex` defining `Dala.Storage`, delegating to `Dala.Storage.Storage` (which remains the implementation module for existing callers such as generated templates).
   - Public facade exposes existing operations plus `resolve_dir/1`, `dir/1` (raising variant), and `resolve_path/2` (safe join under a location root). Keep `Dala.Storage.Apple`, `Dala.Storage.Android`, `Dala.Storage.Files`, `Dala.Storage.Blob` names.
   - Alternative considered: renaming `Dala.Storage.Storage` to `Dala.Storage`. Rejected because existing generated apps/tests call `Dala.Storage.Storage`; a delegation facade is additive and cheap.

2. **Central path normalization and location resolution**
   - Introduce one internal normalization helper used by all path-taking operations:
     - absolute path binary -> accepted as-is (explicitly chosen by caller);
     - `{location_atom, relative_binary}` -> resolve location root, reject non-binary relative paths, absolute segments, `.`/`..` segments escaping root, and NUL bytes with `{:error, :invalid_path}`; return absolute path under root.
     - whole-location atom forms remain for `list/1`, `copy/2` destination, and `move/2` destination.
   - `resolve_dir(location)` resolves in this order: explicit host/application root override when native backend is unavailable (platform is not `:ios`/`:android`), native `storage_dir/1` called with a string location (fix the current atom/string mismatch), then platform fallback rules. Unknown location -> `{:error, :unknown_location}`. Successful resolution ensures the directory exists (`File.mkdir_p/1`); errors propagate as `{:error, reason}`.
   - Host fallback base: `Application.get_env(:dala, :storage_root)` or `System.get_env("DALA_STORAGE_DIR")` or `Path.join(System.tmp_dir!(), "dala_storage")`, with subdirectories `tmp`, `documents`, `cache`, `app_support`. This is only used when not on iOS/Android (or when the NIF is not loaded and platform reports `:unknown`), so real device failures stay visible as structured errors rather than silently writing to a temporary folder.
   - `Dala.Storage.Storage.dir/1` keeps returning a string for compatible locations, but uses `resolve_dir/1` and raises `ArgumentError` for unknown locations and `RuntimeError` with reason for unavailable device storage instead of a function clause / `ArgumentError` from `IO.iodata_to_binary(nil)`.
   - `Dala.Storage.Storage` location resolution is made injectable for tests through the env/app config root; tests use unique host roots and avoid global state races where possible (non-async where config is changed).

3. **File operations**
   - Normalize arguments at the public layer, then reuse `File.*` internals. Ensure destination parent directories are created consistently for `copy/2`, `move/2`, `export/2`, `create/1,2`, `write/2`, `write_text/2`, `append/2`; preserve POSIX error tuples and documented bang-free successes.
   - `extension/1` stays pure for paths/tuples (returns extension for relative name); `exists?/1` returns false for invalid paths rather than raising; all other fallible operations return `{:error, :invalid_path}` / `{:error, :unknown_location}` / POSIX errors.

4. **Async storage/file-picker delivery**
   - Public APIs capture the caller (`self()`, expected to be the screen process) and pass a delivery target through an internal async helper to the platform/NIF bridge. Keep public signatures `Files.pick(socket, opts)`, `Apple.save_to_photo_library(socket, path)`, `Android.save_to_media_store(socket, path, type)` returning `socket`.
   - Normalize native payloads into documented messages:
     - files: `{:files, :picked, items}` (items maps with `path`, `name`, `mime`, `size`), `{:files, :cancelled}`, `{:files, :error, reason}`;
     - storage saves: `{:storage, :saved_to_library, path}`, `{:storage, :error, operation, reason}` where `operation` is `:save_to_library` (and existing docs shape retained; for Android media store error use the same tuple shape documented in `Dala.Storage.Android`).
   - If the platform capability/NIF is unavailable or returns an immediate error, the Elixir helper sends the documented error message to the caller (asynchronously via `send/2`) rather than raising or relying on Rust logging stubs. This keeps screens alive and makes host tests deterministic without claiming a device picker worked.
   - NIF wrappers that need caller correlation get an explicit delivery-target parameter, keeping NIF arity in sync with `Dala.Platform.Native` declarations and `nif_bridge_contract_test`. Platform-specific Rust dispatch is wired through `common.rs` to `ios.rs`/`android.rs` where a platform implementation exists; where the platform host (generated app template) does not yet implement the bridge method, return a structured `{:error, :not_supported}` so Elixir delivers the error message.

5. **Blob lifecycle**
   - Keep `Dala.Storage.Blob` operations; add `release/1` backed by a new `blob_release/1` NIF that removes the entry from the Rust blob map (`:ok | {:error, :invalid_blob}`). `blob_slice`/`blob_to_base64`/`blob_to_file` validate refs/ranges and return documented safe values without crashing; released refs are invalid and never reused. Fix module docs to reference `Dala.Storage.Blob` everywhere and add NIF contract parity entries.

### Setup

1. **Declarative feature requirements**
   - Add `Dala.Setup.Requirement`/result maps (plain maps are acceptable; avoid over-engineering) and a built-in catalog for `:bluetooth`, `:wifi`, and `:storage`. Each requirement has `id`, `feature`, `platform` (`:ios | :android | :runtime | :all`), `scope` (`:project | :runtime`), `description`, check function, optional apply function, and fix text.
   - Public API: `Dala.Setup.requirements/1`, `check/2`, `apply/2`, plus `diagnostic/0` and `print_diagnostic/0`. `check/2` returns `{:ok, %{feature: ..., status: ..., requirements: [%{id, status, detail, fix}]}} | {:error, {:unknown_feature, feature}}`; `apply/2` runs applicable fixes, then rechecks and returns the structured result (errors for unwritable/missing files/tools). Feature status is `:ok` only when all required checks pass; otherwise `:missing`, `:unsupported`, or `:error` per check aggregation.
   - Built-ins:
     - Bluetooth/WiFi wrap existing `check_bluetooth/0`/`check_wifi/0` runtime checks plus project requirements (iOS plist keys/source files/Xcode project; Android permissions/uses-feature/bridge file/init).
     - Storage project requirements: iOS `UIFileSharingEnabled` (Documents visible in Files) and `NSPhotoLibraryAddUsageDescription` (photo library save); Android legacy media-store permission `WRITE_EXTERNAL_STORAGE` with `android:maxSdkVersion="28"`. Runtime storage requirement checks resolution/writability of core locations.
   - Keep existing delegates/contracts (`check_bluetooth/0`, `check_wifi/0`, `ensure_bluetooth_permissions/1`, `ensure_wifi_permissions/1`, `diagnostic/0`, `print_diagnostic/0`) intact; extend `diagnostic/0` additively (keep existing `:bluetooth`/`:wifi` keys/shape expected by tests).

2. **Project root + packaged assets**
   - Default project root is `Path.expand(File.cwd!())` (or `Application.get_env(:dala, :project_root)` / explicit `opts[:project_root]`); platform modules default their `ios/`/`android/` directories under that root, not `:code.priv_dir(:dala)/..`.
   - Move setup scripts under `priv/setup/` (included by the existing `priv` package rule) and resolve them with `:code.priv_dir(:dala)`; keep root `scripts/ios_setup.sh` and `scripts/android_setup.sh` as thin compatibility wrappers if needed for repository docs, and update module docs/tasks to the packaged path. Add package content assertion tests.
   - `Dala.Setup.Ios`/`Android` accept optional project root/path arguments on public helpers (backward compatible defaults). iOS plist editing gets pure Elixir fixture-testable helpers (`ensure plist key` via PlistBuddy/plutil when available with safe XML fallback, check mode read-only); Android manifest patching remains Elixir text/XML-safe, idempotent, handles `.java` and `.kt` bridges, and supports check/dry-run without writes.

3. **Runtime/Mix separation**
   - Runtime `Dala.Setup` modules never call `Mix.shell/0`; output is returned in results or printed with `IO.puts/Logger`. `print_diagnostic/0` uses `IO.puts/1` (or an injectable output function) so it works in releases/on-device. Mix tasks retain `Mix.shell`/color formatting and delegate all checks/applies to `Dala.Setup.check/apply` with `project_root: File.cwd!()`.
   - `mix dala.setup_bluetooth_wifi` preserves switches (`--platform`, `--check`/`--dry-run`, `--verbose`, `--no-color`) and alias `mix dala.bt_setup`; it selects platform requirements, prints per-requirement results, and reports failures with non-success task result without searching project-relative `scripts/`.

### Plugin system

1. **Canonical identity and normalized metadata**
   - Add `module` to `%Dala.Plugin{}`; `Definition.build/1` records both `module` (canonical identity; module atom for compiled plugins, `{:manifest, name}` for manifest-only plugins) and `name` alias (defaults to module; can be atom/string for manifest plugins). Widen `plugin_name` type accordingly; `normalize_name/2` keeps compatibility while registry resolves both identifiers.
   - `Definition.normalize_components/1` raises a clear compile-time `ArgumentError` naming duplicate component declarations; keep both DSL styles normalizing through `Definition` so metadata shapes match. Duplicate prop/event names are validated similarly during component block assembly (clear compile error).
   - Default `protocol_version` in `use Dala.Plugin` and generated metadata comes from the canonical runtime protocol version (currently 4, via the generated protocol module/constant) rather than hardcoded 3; explicit `protocol_version(n)` overrides remain allowed and are validated by manifest compatibility checks. Document this compatibility-normalization change.
   - Event struct generation remains compile-time but deduplicated/safely evaluated (`Dala.Plugin.Event.expand` only for declared events; do not create modules dynamically at runtime).

2. **Registry as a single-source index**
   - ETS tables: plugin table keyed by canonical identity, name/alias index, component table keyed by type -> owner identity/plugin, capability index (unique sorted lists), status table and state table keyed by canonical identity.
   - `resolve_identity(module_or_name_or_identity)` resolves atom module, alias name, or `{:manifest, name}` string. `get_plugin/1` accepts either; `register(plugin_or_module)` validates the whole plugin first (component conflicts, name conflict with another identity, invalid metadata), then writes atomically and rebuilds derived indexes from the plugin table so no stale/duplicate capability entries can exist. Re-registering the same identity updates metadata while preserving current lifecycle status/state.
   - `unregister/1` resolves identity, removes plugin + its owned components/status/state, and rebuilds indexes; returns `{:error, :not_found}` when absent. `lookup_component/1` keeps returning `{:ok, plugin}`; `list_plugins/list_components/list_capabilities` are deterministic (sorted).
   - `resolve_dependency_order/0` builds the graph on canonical identities, resolving dependency names/modules through the alias index; missing dependencies are not invented as nodes (activation reports them); Kahn's algorithm uses deterministic sorted ready nodes and returns `{:error, {:cycle, identities}}` on cycles. `init_all/cleanup_all` pass canonical identities into Lifecycle and report `{identity, reason}` failures.

3. **Lifecycle**
   - Lifecycle resolves the plugin through Registry first; unregistered identifiers return `{:error, :not_registered}`. Transitions: `init` requires `:registered` -> calls implementation module `init/1` (or default metadata-only callback for manifest plugins) -> `:initialized` + stored state; `activate` requires `:initialized` + satisfied dependencies -> `:active`; `deactivate` requires `:active` -> `:registered`; `cleanup` allows registered/initialized/active/error -> calls implementation `cleanup(state)` with current state, `:unloaded` + cleared state on success, `:error` status on callback failure. Invalid transitions keep structured `{:error, {:invalid_transition, from, to}}`.
   - `supports_platform?/2` resolves plugin and returns `false` for unregistered plugins instead of match-erroring; `negotiate_capabilities/2`/`check_dependencies/1` return structured errors for unregistered plugins and support dependency references by module/alias/string name.

4. **Auto-registration**
   - `auto_register/0` reads `Application.get_env(:dala, :auto_register_plugins, true)` (`false` disables, `true` scans, list restricts), scans loaded application module lists in sorted order, detects `Dala.Plugin` via `module_info(:attributes)` entries `behaviour: [Dala.Plugin]` (also tolerate `behavior`), skips already registered identities, and wraps each module's metadata/registration in try/rescue with `Logger.warning` and continue. Generated `__auto_register__/0` follows the same config semantics for compatibility.

5. **Manifest/protocol validation and codec safety**
   - `Manifest.validate/1` validates required keys/types, SemVer strings for schema/native API, protocol version compatibility against `Protocol.current_version/0`, known platforms (`ios/android/web`), known capability/permission names through fixed lookup maps (no dynamic atoms), component map shapes/native mappings, and dependency list entries with valid version requirements. `from_json/1` decodes then validates? Keep decode returning `{:ok, map} | {:error, reason}`; add validation call in `register_from_manifest/1` returning `{:ok, plugin} | {:error, reason}`? Public compatibility: keep success `:ok` if existing tests expect; spec only says registration returns error tuple on invalid; document `register_from_manifest/1` returns `:ok | {:error, reason}` and validates before changes.
   - `register_from_manifest/1` builds one plugin with identity `{:manifest, name}` (using manifest metadata plugin/component name string; no atom creation), converts capabilities/platforms via fixed allowlists, keeps unknown-free metadata; register atomically so failures leave registry unchanged.
   - `Protocol.current_version/0` returns runtime protocol version; `Protocol.compatible?/1` compares; generated specs/manifests expose it. `decode_event/1` and `decode_value/2` return valid results in their existing shape (`{event, payload}`, `{value, rest}`) and return `{:error, reason}` for malformed/truncated input, unknown type tags, or unknown event/field names. Use explicit length/range checks before binary slicing, `String.to_existing_atom/1` with rescue/rejection instead of `String.to_atom/1`, and no partial consumption (`rest == <<>>` required). Encoding APIs keep their existing success shapes; invalid Elixir inputs keep documented failures.

6. **UI/runtime event integration**
   - Add a plugin runtime dispatch helper (for example `Dala.Plugin.dispatch_event/3` delegating to lifecycle/runtime logic) that resolves a component's owning plugin, reads current state from Registry, invokes implementation `handle_event(event, payload, state)` (default `{:ok, state}` for manifest-only plugins), persists `{:ok, new_state}` in Registry, and returns `{:ok, state} | {:error, reason}` (rescuing/logging callback exceptions as errors).
   - `Dala.Ui.NativeView.Server` stores/uses the resolved plugin identity for `{:plugin_component, type}` modules; both `{:event, ...}` casts and `{:component_event, event, payload_json}` messages call the helper, send the existing `Dala.Message.Internal.component_changed` notification to the screen, and keep the component process alive with previous state on error. Missing `:id` remains a clear `ArgumentError`; default plugin component props/existing render path stay unchanged.

## Risks / Trade-offs

- **Host fallback could mask device failures** -> Fallback is only used when platform is not iOS/Android or NIF is absent on host; on device missing implementations return `{:error, :not_supported}`/structured errors; tests cover both branches via injected platform/config seam where possible.
- **Async NIF arity changes can break native parity** -> Update Elixir declarations, Rust exports, and `nif_bridge_contract_test` together; keep public Elixir signatures stable and degrade to documented error messages when platform bridge methods are absent (generated-app template follow-up).
- **Plugin registry changes could affect existing default-name plugins** -> Keep default identity equal to module, accept both module and alias identifiers, preserve struct fields/API names, and add lifecycle/unregister/dependency tests for both default and custom-named plugins plus manifest-only plugins.
- **Choosing runtime protocol v4 as plugin default changes generated metadata for plugins not declaring a version** -> Document as an intentional compatibility normalization; algorithmically update tests/fixtures and keep explicit version overrides accepted.
- **Setup XML/plist text patching can corrupt project files** -> Use idempotent, fixture-tested helpers that preserve content/line endings, prefer platform tools where available, and make `--check` strictly read-only; keep a backup/validation path via check mode and actionable errors.
- **Package path changes might break repository scripts** -> Keep compatibility wrappers in `scripts/` and update docs/tests to use packaged assets; add package-content checks.
- **Scope size** -> Implement in three independently testable slices (storage, setup, plugin) with shared contract tests; each slice can merge independently if needed. Cross-repo template bridge parity is tracked separately and not required for Elixir host tests.

## Migration Plan

1. Storage: add facade/path resolver/host fallback and tests/docs, then update async helpers/NIF contracts and blob release, then run storage + NIF contract tests and `mix format`/credo.
2. Setup: move/package assets, add requirement catalog/check/apply/diagnostics, update platform modules/task, add fixture tests for idempotence/check-mode/packaging, then update docs.
3. Plugin: add identity/module metadata and registry/lifecycle fixes, then auto-registration, manifest/protocol validation/codec safety, then UI event integration; run plugin tests plus NativeView/renderer tests.
4. Run full Elixir test suite and Rust tests/contract checks where feasible; update guides (`storage.md`, `plugin_architecture.md`, setup/getting-started docs) and `mix.exs` docs/package metadata.
5. Rollback: each slice is additive/compatible at the public API level; reverting the change restores prior modules/tests/package config. No data migrations or external service changes are required.

## Open Questions

- None that change the specs/approach; exact platform-native picker/media bridge implementation in generated app templates (`dala_new`) is deferred as coordinated follow-up while the runtime contract and host-safe error delivery land here.
