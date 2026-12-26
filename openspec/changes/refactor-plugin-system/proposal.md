# Proposal

## Why

The plugin system spans several modules but concentrates a large amount of macro DSL and generated-callback logic in `Dala.Plugin` (~900+ LOC) while also supporting two declaration styles. Lifecycle/registry/manifest/protocol responsibilities are present but their contracts and validation paths are not consistently centralized, making plugin changes harder to reason about and test.

## What Changes

- Refactor `Dala.Plugin` to separate macro DSL surface from plugin metadata assembly/validation and generated callback wiring.
- Clarify and consolidate the two supported DSL styles (top-level declarations and `plugin do` block) so they share one normalization path and produce identical plugin info/manifest shapes.
- Tighten lifecycle/registry contracts (status transitions, dependency checks, capability/platform queries) with explicit error cases and focused tests.
- Improve manifest/protocol generation boundaries so schema/protocol/manifest logic is testable and consistent with plugin metadata.
- Add developer-facing documentation/comments in code for plugin authoring invariants (no direct BEAM/runtime internals, versioning expectations).

## Capabilities

### New Capabilities

<!-- None. Behavior-preserving refactor; no new spec-level capability. -->

### Modified Capabilities

<!-- None. No spec-level requirement changes (skip_specs: true in .openspec.yaml). -->

## Impact

- Affected code: `lib/dala/plugin.ex`, `lib/dala/plugin/*.ex` (`component_dsl.ex`, `registry.ex`, `lifecycle.ex`, `manifest.ex`, `protocol.ex`, `component.ex`), and plugin-related tests.
- APIs: existing plugin authoring macros/callbacks and `Dala.Plugin.Registry`/`Dala.Plugin.Lifecycle` public functions remain compatible; internal helper modules may be added.
- Dependencies/systems: plugin registration at app startup, component type lookup, capability negotiation, and manifest/protocol generation.
- Risk: plugin registration/lifecycle regressions can break component resolution. Mitigation: characterization tests for both DSL styles and lifecycle/registry flows.
