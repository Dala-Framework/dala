# Tasks

## 1. Storage facade, locations, and file operations

- [x] 1.1 Add `lib/dala/storage.ex` defining the documented `Dala.Storage` facade (delegating to `Dala.Storage.Storage` and adding `resolve_dir/1`, `dir/1`, `resolve_path/2`); verify existing storage tests still pass and new facade delegation/location tests fail with clear `{:error, :unknown_location}`/`ArgumentError` behavior.
- [x] 1.2 Add central path normalization for absolute paths and `{location, relative_path}` inputs, registering traversal/absolute-segment/NUL rejection as `{:error, :invalid_path}`, and create missing destination parent directories consistently in copy/move/export/write/create/append; verify unit tests for tuple paths, traversal rejection, and all file lifecycle operations.
- [x] 1.3 Implement `resolve_dir/1` with string-encoded NIF location lookup, `DALA_STORAGE_DIR`/`:storage_root` host fallback under a temp/documents/cache/app_support layout when not on device or NIF is unavailable, directory creation, and structured errors on device failure; verify tests cover host fallback, config override, unknown location, and unavailable-NIF behavior.
- [x] 1.4 Update `guides/storage.md`, storage module docs, README references, and `mix.exs` docs extras so all documented examples use the real facade/path forms; verify with a docs/example review plus `mix test test/dala/storage/storage_test.exs`.

## 2. Storage async delivery, NIF contract, and blobs

- [x] 2.1 Add an internal async storage delivery helper and update `Dala.Storage.Files.pick/2`, `Dala.Storage.Apple.save_to_photo_library/2`, and `Dala.Storage.Android.save_to_media_store/3` to capture the caller and send documented result/error messages (`{:files, :picked, items}`, `{:files, :cancelled}`, `{:files, :error, reason}`, `{:storage, :saved_to_library, path}`, `{:storage, :error, operation, reason}`); verify tests using an injectable/fake backend assert message delivery and no crashes on unavailable backends.
- [x] 2.2 Update `Dala.Platform.Native` declarations, Rust NIF exports, and platform dispatch for storage/file-picker delivery targets so arities match, dirty-scheduler annotations are kept, and unavailable platform bridge methods return structured `{:error, :not_supported}`/errors rather than logging stubs; verify with `mix test test/dala/nif_bridge_contract_test.exs` and targeted Rust tests/compile checks.
- [x] 2.3 Add blob release support (`Dala.Storage.Blob.release/1` + `blob_release/1` NIF and Rust blob-map removal), harden invalid/range/released-handle behavior across slice/base64/to_file, fix `Dala.Blob` doc references, and add tests for blob round-trip/idempotent invalid release/no reuse; verify storage and NIF contract tests pass.
- [x] 2.4 Document async storage/file-picker result messages and blob lifecycle in `guides/storage.md`; verify documented message shapes match implementation tests.

## 3. Setup requirement model and runtime diagnostics

- [x] 3.1 Add setup requirement/result structures and a built-in catalog for `:bluetooth`, `:wifi`, and `:storage` with `requirements/1`, `check/2`, and `apply/2` on `Dala.Setup`, returning normalized per-requirement status/details/fix info and `{:error, {:unknown_feature, feature}}` for unknown features; verify unit tests cover known features, result shape, and unknown features.
- [x] 3.2 Refactor `Dala.Setup.Setup` runtime checks and diagnostics to remove `Mix.shell/0` from runtime code, preserve existing helper contracts/delegates and diagnostic keys, add a storage runtime location/writability check, and make unavailable NIF/platform conditions report `:error`/`:unsupported` entries; verify tests run diagnostics without Mix and assert existing Bluetooth/WiFi shapes remain compatible.
- [x] 3.3 Resolve setup targets from the current project (or explicit project root/config) instead of the dependency directory, move setup assets under `priv/setup/` with `scripts/` compatibility wrappers, and update `mix.exs` package verification; verify temp-project tests target the temp project and a package-content test confirms setup assets are included.
- [x] 3.4 Implement idempotent check/apply operations for iOS plist/source-file requirements and Android manifest permissions/features/bridge `.java`/`.kt` init (including storage requirements: iOS file-sharing/photo-library keys, Android legacy `WRITE_EXTERNAL_STORAGE` maxSdkVersion 28), with check/dry-run read-only behavior and actionable missing-file/tool errors; verify fixture tests apply twice without duplicates, check mode leaves bytes unchanged, and existing `test/dala/setup/platforms_test.exs` passes.
- [x] 3.5 Update `mix dala.setup_bluetooth_wifi` (and `dala.bt_setup` alias) to delegate to `Dala.Setup.check/apply` with `project_root: File.cwd!()`, preserve `--platform`/`--check`/`--dry-run`/`--verbose`/`--no-color`, and report failing platform/requirement results; verify task tests cover platform selection, check mode, and no project-relative `scripts/` lookup; update setup docs/moduledocs.

## 4. Plugin metadata, registry, and lifecycle

- [x] 4.1 Add canonical `module` identity to `%Dala.Plugin{}`, align default `protocol_version` with the runtime protocol version constant, normalize both DSL styles through `Definition`, and reject duplicate component/prop/event declarations with clear compile-time errors; verify tests for equivalent styles, named plugins, duplicate declarations, and default/explicit protocol metadata.
- [x] 4.2 Rework `Dala.Plugin.Registry` identity/indexing: canonical identity plus name-alias resolution, atomic validation/registration rejecting component/name conflicts without partial writes, idempotent re-registration preserving lifecycle status/state, owner-scoped unregister, unique deterministic component/capability indexes, and resolved lookups for module/alias; verify tests for named plugin lookup/lifecycle/unregister, conflict rollback, re-register dedupe, and unregister isolation.
- [x] 4.3 Harden `Dala.Plugin.Lifecycle` and dependency/bulk APIs: `{:error, :not_registered}` on unregistered identifiers, structured invalid transitions, state passed to `cleanup/1` with `:error` status on failure, `supports_platform?/2` returning false without match errors, dependency checks resolving module/alias/string names, deterministic topological ordering with cycle reporting, and `init_all/cleanup_all` reporting failing identities; verify lifecycle/dependency/bulk tests including custom-named plugins.
- [x] 4.4 Fix `Dala.Plugin.auto_register/0` to scan BEAM `:behaviour`/`:behavior` attributes, honor `:auto_register_plugins` `false`/`true`/module-list configuration, sort deterministically, skip already registered plugins, and log/continue on malformed plugin modules; verify auto-registration tests for discovery, disabled/restricted config, skip duplicate, and broken-plugin tolerance.

## 5. Plugin manifests, protocol safety, and UI integration

- [x] 5.1 Add `Dala.Plugin.Manifest.validate/1` and make manifest decode/registration validate required fields/types, versions/protocol compatibility, known platforms/capabilities, component/native-mapping shapes, and dependency requirements; register one plugin per valid manifest using string/safe identities without `String.to_atom/1` on untrusted strings, leaving the registry unchanged on errors; verify manifest round-trip, malformed/invalid rejection, and atom-growth tests.
- [x] 5.2 Add `Dala.Plugin.Protocol.current_version/0`/`compatible?/1`, align generated specs with runtime protocol metadata, and harden `decode_event/1`/`decode_value/2` with bounds checks, full-consumption checks, structured `{:error, reason}` results for truncation/unknown tags/unknown names, and `String.to_existing_atom/1`/safe resolution instead of dynamic atom creation; verify round-trip tests and malformed/truncated/unknown/atom-safety tests.
- [x] 5.3 Add plugin runtime event dispatch (resolve owning plugin, invoke `handle_event/3` with registry state, persist returned state, log/rescue failures) and wire it into `Dala.Ui.NativeView.Server` for plugin components so component casts and `component_event` messages refresh via `component_changed` while keeping components alive on errors; verify native-view plugin component render/event/error/missing-id tests.
- [x] 5.4 Update `guides/plugin_architecture.md` and plugin moduledocs/examples to match implemented identity, lifecycle, auto-registration, manifest/protocol validation, and UI event behavior; verify documented examples align with tests.

## 6. Integration verification

- [x] 6.1 Run `mix format --check-formatted`, `mix credo --strict`, `mix test` (including storage/setup/plugin/NIF contract suites), and relevant Rust `cargo test`/compile checks; verify all pass with no new warnings.
- [x] 6.2 Run `openspec validate "improve-storage-setup-plugin-support" --strict` and `mix hex.build` package-content checks; verify change artifacts validate and packaged assets/docs include the moved setup files.

## Workflow follow-up

- Archive the change after review/approval and verify the archived result.
- Coordinate cross-repo generated-app template work in `dala_new` for any platform-native picker/media bridge methods that remain stubs; the runtime contract in this change degrades with documented errors until that follow-up lands.
