# Design

## Context

`Dala.Plugin` defines the plugin behaviour, macro DSL (two styles), compile-time metadata accumulation, and generated functions (`__plugin_info__/0`, registration, manifest/protocol helpers). Supporting modules (`Plugin.Registry`, `Plugin.Lifecycle`, `Plugin.Manifest`, `Plugin.Protocol`, `Plugin.ComponentDSL`, `Plugin.Component`) implement storage and lifecycle/runtime concerns. The plugin system is intended to be generic and self-describing (AGENTS #21). See `proposal.md` for motivation.

Constraints:
- Behavior-preserving for existing plugin modules and public runtime APIs.
- Both DSL styles must continue to work (AGENTS #21 documents both).
- No new runtime dependencies; avoid plugins accessing BEAM/runtime internals directly.

## Goals / Non-Goals

**Goals:**
- One normalization/validation path for plugin metadata regardless of DSL style.
- Smaller, clearer `Dala.Plugin` macro surface with shared implementation.
- Explicit lifecycle/registry contracts and tests for status transitions, dependency checks, and capability/platform lookup.
- Consistent manifest/protocol generation from normalized metadata.

**Non-Goals:**
- New plugin capabilities, new protocol version, or breaking plugin author API.
- Rewriting registry storage model (ETS) unless required by a bug found during tests.
- Changing component runtime behavior.

## Decisions

### 1. Shared metadata builder/validator
- **Decision:** Extract a pure internal builder/validator module (e.g. `Dala.Plugin.Definition` or `Dala.Plugin.Builder`) that assembles plugin struct/info from accumulated attributes and validates required fields/version/dependency shapes.
- **Rationale:** Both DSL styles and generated callbacks should consume the same normalized structure.
- **Alternatives:** Keep logic embedded in `__before_compile__` macro — hard to test and duplicates rules.

### 2. DSL macros delegate to shared helpers
- **Decision:** Keep existing macro names/arities but move accumulation/validation logic into helper functions/modules; top-level and `plugin do` block styles feed the same builder.
- **Rationale:** Preserves author-facing API while reducing macro complexity.
- **Alternatives:** Remove one DSL style — breaking.

### 3. Explicit lifecycle/registry contracts
- **Decision:** Document and test allowed status transitions, idempotent/error cases, dependency ordering, and capability/platform query behavior. Fix inconsistencies only when covered by tests and clearly behavior-preserving.
- **Rationale:** Lifecycle correctness is the plugin system's core invariant.
- **Alternatives:** Leave implicit behavior — regressions remain hidden.

### 4. Manifest/protocol as pure functions of metadata
- **Decision:** Ensure manifest/protocol generation depends only on normalized plugin metadata and has unit tests (JSON-compatible shape, versions, components, capabilities, native modules).
- **Rationale:** Makes generation stable and easy to evolve.

## Risks / Trade-offs

- [Macro compile-time regression] → Keep macro names/signatures; add tests that compile sample plugins using both styles.
- [Registry behavior change] → Characterization tests for register/lookup/status/state/dependency ordering.
- [Over-abstraction in macros] → Limit extraction to metadata builder + small macro helpers.

## Migration Plan

1. Add characterization tests for both DSL styles, registry lookup, lifecycle transitions, and manifest/protocol output.
2. Extract metadata builder/normalization and wire macros to it.
3. Align lifecycle/registry edge-case handling with tested contract.
4. Run `mix format`, `mix credo --strict`, `mix test`.
5. Rollback by reverting commits; no persisted migration.

## Open Questions

- None blocking. (If existing plugins rely on an undocumented invalid status transition, preserve compatibility and emit a clearer error path only where already failing.)
