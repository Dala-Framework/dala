# Design

## Context

`Dala.Ui.Widgets` (`lib/dala/ui/widgets.ex`, ~2071 LOC) defines constructors for all UI components as node maps consumed by `Dala.Ui.Renderer` and mirrored by Spark DSL entities (`Dala.Spark.Dsl.Entities` / `Dala.Ui.Component`). Many constructors repeat the same pattern: accept keyword list or map, filter allowed props, apply defaults/variants, return `%{type, props, children}`. `Dala.Ui.Component` is the central component registry (source of truth for names/props/categories/defaults). See `proposal.md` for motivation.

Constraints:
- No node-shape or prop-semantics changes (renderer and native side depend on them).
- Spark DSL and component registry must remain consistent.
- Public `Dala.Ui.Widgets` API stays stable.

## Goals / Non-Goals

**Goals:**
- Reduce duplication in widget constructors via shared helpers.
- Make component groupings easier to navigate (layout, text/input, media, navigation, feedback, etc.).
- Keep `Dala.Ui.Widgets` as the stable public module.
- Lock representative outputs with tests before/while moving code.

**Non-Goals:**
- Adding/removing components or changing component prop contracts.
- Changing `Dala.Ui.Component`'s role as source of truth beyond safe deduplication.
- Reworking Spark DSL entity generation (except compatibility if a shared helper moves).

## Decisions

### 1. Keep `Dala.Ui.Widgets` as facade; extract internals
- **Decision:** Preserve `Dala.Ui.Widgets` public functions but move implementations into grouped internal modules (e.g. `Dala.Ui.Widgets.Layout`, `Content`, `Input`, `Navigation`, `Feedback`, `Media`) or use `defdelegate`/generated wrappers. Shared helpers live in a small `Dala.Ui.Widgets.Helpers` module.
- **Rationale:** Stable API for callers/DSL/docs while reducing the monolith.
- **Alternatives:** (A) Keep one big file — no maintainability gain. (B) Break API into only namespaced modules — unnecessary churn.

### 2. Centralize node construction helpers
- **Decision:** Introduce helpers for common patterns: normalize props (`keyword|map -> map`), build leaf node, build container node, merge defaults/variant presets, filter by allowed prop lists. Component functions become thin declarations.
- **Rationale:** Removes repetitive boilerplate and makes prop-handling bugs fixable in one place.
- **Alternatives:** Macro-heavy generation — harder to debug; prefer explicit helpers.

### 3. Use `Dala.Ui.Component` as reference, not runtime magic
- **Decision:** Where practical, derive allowed prop lists/defaults from `Dala.Ui.Component` metadata or keep them in one place; avoid duplicating conflicting prop lists. Any consolidation must preserve current output.
- **Rationale:** Reduces drift between registry and widgets.
- **Alternatives:** Full automatic generation from registry — higher risk for special-case components (`text` variants, `native_view` etc.); defer unless trivial.

### 4. Characterization tests per category
- **Decision:** Add tests that assert exact/expected node maps for representative components in each category (column/row/box, text/button, text_field/toggle, image/video, nav/app bar, modal/bottom_sheet, native_view).
- **Rationale:** Node shape is the contract with renderer/DSL.

## Risks / Trade-offs

- [Node-shape regression] → Characterization tests before extraction; compare key props/defaults/children handling.
- [Circular deps between Widgets and Component] → Keep helpers pure/data-only; avoid Widget -> Component runtime calls in hot paths unless already safe.
- [Over-engineering extraction] → Limit to helpers + grouped modules; no new DSL for widget definitions.

## Migration Plan

1. Add widget output characterization tests (baseline).
2. Introduce helper module and migrate one category at a time, keeping `Dala.Ui.Widgets` API.
3. Update moduledocs/cross-references.
4. Run `mix format`, `mix credo --strict`, `mix test`.
5. Rollback by reverting refactor commits; no runtime/data migration.

## Open Questions

- None blocking. (If a component needs bespoke prop handling, it keeps a dedicated constructor; helpers cover the common case.)
