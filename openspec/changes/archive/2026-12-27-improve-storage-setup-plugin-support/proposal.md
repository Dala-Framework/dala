# Proposal

## Why

Storage, setup automation, and plugins are advertised as supported device/runtime surfaces, but their implementations drift from their documentation and from each other: the documented `Dala.Storage` facade does not exist, storage location resolution and async native storage calls are partly stubbed, setup automation depends on `Mix` and scripts/paths that are not shipped to user projects, and plugin auto-registration/lifecycle break for named plugins while untrusted manifests can leak atoms. These are concrete support gaps in three adjacent platform-extension areas and should be fixed together so device apps can rely on a consistent runtime contract.

## What Changes

- **Storage API and contract**:
  - Provide the documented `Dala.Storage` facade with consistent location resolution, safe location-relative path handling, and structured errors; keep `Dala.Storage.Storage` compatible.
  - Add deterministic host/off-device storage resolution (with an env override) so location-based operations work in tests and local development, and make missing native capability produce explicit errors instead of crashing `IO.iodata_to_binary/1`.
  - Make async storage APIs (`Dala.Storage.Files`, `Dala.Storage.Apple`, `Dala.Storage.Android`) deliver their documented result messages to the calling screen/process, surface failures instead of native `println` stubs, and align NIF/bridge call shapes (including storage setup/host fallback behavior).
  - Fix blob documentation (`Dala.Storage.Blob`), add blob release/lifecycle support, and make invalid blob handles fail safely.
  - Correct and extend storage tests/docs (locations, relative paths/traversal rejection, host fallback, blob, async result routing).
- **Setup and diagnostics**:
  - Replace the Bluetooth/WiFi-only, `Mix`-dependent setup surface with an extensible setup requirement/check/apply model in `Dala.Setup` that reports structured per-feature results and keeps existing Bluetooth/WiFi convenience functions working.
  - Resolve project targets from the current project (or explicit path) instead of the dependency's own `priv/../ios|android` directory, ship setup assets under `priv/` (included in the package), and have the mix task and platform modules use the same Elixir implementation rather than project-relative `scripts/` lookups.
  - Make iOS/Android setup operations idempotent, testable against fixtures, and usable without `Mix.shell/0` from runtime code; include storage-related platform requirements in the same check/apply framework.
  - Preserve `mix dala.setup_bluetooth_wifi` / `mix dala.bt_setup` behavior while improving its checks and error reporting.
- **Plugin system**:
  - Make plugin identity canonical by module with an optional name alias; fix registry indexing/lookup/unregister/dependency resolution so custom-named plugins work through registration, lifecycle, and cleanup.
  - Fix plugin auto-registration (behaviour attribute scan), make startup tolerant of malformed plugins, and eliminate duplicate capability/component index entries and collision ambiguity.
  - Tighten lifecycle state transitions and error contracts (`:not_registered`, invalid transitions, platform/capability queries) without removing existing functions.
  - Validate plugin metadata, manifests, and protocol codecs: reject malformed/unsupported manifests, avoid atom creation from untrusted input, return structured codec errors with bounds checks, and align generated protocol metadata/version checks with the runtime protocol version.
  - Wire plugin components/events through the existing native-view path so plugin `handle_event/3` and runtime state are actually used, and update plugin docs/tests to match implemented behavior.
- **Non-goals / assumptions**
  - No new mandatory dependencies; keep everything Elixir/Rust/NIF compatible with current optional deps.
  - Existing public APIs remain valid where possible; the only compatibility-impacting changes are explicitly documented in specs/design (e.g., default plugin protocol metadata/version validation and stricter error results for previously crashing/malformed inputs).
  - Native generated-app template bridges (`dala_new`) may need coordinated follow-up for platform picker/media implementations; this change defines and verifies the runtime/NIF contract in `dala`, with cross-repo template work called out in tasks where required.

## Capabilities

### New Capabilities
- `storage`: App-local and platform storage contract — documented facade, named locations and safe path resolution, synchronous file operations, blob lifecycle, and async storage/file-picker result delivery.
- `device-setup`: Runtime and project setup contract — feature requirement checks/application, runtime diagnostics, platform configuration patching, packaging/path resolution, and setup task behavior.
- `plugin-system`: Plugin authoring, metadata, registry/lifecycle, auto-registration, manifest/protocol validation, and UI/runtime event integration contract.

### Modified Capabilities
<!-- None. No existing spec requirements change; storage/setup/plugin behavior is newly specified. The nif-bridge contract is reused, not changed. -->

## Impact

- **Affected code**: `lib/dala/storage/*.ex` (new facade module, storage/files/apple/android/blob), `lib/dala/setup/*.ex`, `lib/dala/setup.ex`/facade delegates, `lib/mix/tasks/{setup_bluetooth_wifi,dala.setup_ios_bluetooth}.ex`, `scripts/` → packaged `priv/` setup assets, `lib/dala/plugin*.ex` and `lib/dala/plugin/*.ex`, `lib/dala/ui/native_view*.ex`, `lib/dala/platform/native.ex`, `native/dala_nif/src/{common,nifs/device,nifs/device_extra,nifs/media}.rs` (storage/blob/file-picker NIF wiring/contracts), `mix.exs` package/docs config, guides `storage.md`, `plugin_architecture.md`, and relevant tests.
- **APIs**: additive `Dala.Storage` facade and structured error/check APIs; plugin registry/lifecycle/manifest/protocol behavior hardened; existing setup and storage convenience entry points preserved where compatible.
- **Dependencies/systems**: no new external dependencies; touches package file list, NIF declarations/Rust exports, platform setup scripts/patching, registry ETS state, and native-view event dispatch.
- **Risk**: storage/file-picker behavior depends on platform bridge availability; mitigated by explicit structured `:not_supported`/error results, host fallback, and tests that do not require a device. Plugin registry/lifecycle changes can affect plugin startup; mitigated by identity-compatibility tests for both DSL styles and named/default plugins.
