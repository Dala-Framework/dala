# Proposal

## Why

`Dala.Ui.Widgets` is a 2,000+ line monolithic module with ~158 function heads and repeated boilerplate for every component (list/map normalization, prop filtering, defaults, node shape). This makes adding/fixing components error-prone and obscures the intended contract between widgets, `Dala.Ui.Component` metadata, and the renderer.

## What Changes

- Reorganize `Dala.Ui.Widgets` into focused modules/groupings (by component category or concern) while preserving the existing `Dala.Ui.Widgets` API as the stable entry point.
- Extract shared constructor/normalization helpers to remove repetitive per-component boilerplate (prop normalization, common prop sets, node assembly) without changing emitted node maps.
- Align widget construction with `Dala.Ui.Component` metadata where safe (shared prop/default definitions), reducing drift between widget functions and the component registry.
- Add characterization tests that lock the node-map output for representative components (leaf, container, style/variant handling, accessibility/gesture props).

## Capabilities

### New Capabilities

<!-- None. Behavior-preserving refactor; no new spec-level capability. -->

### Modified Capabilities

<!-- None. No spec-level requirement changes (skip_specs: true in .openspec.yaml). -->

## Impact

- Affected code: `lib/dala/ui/widgets.ex`, possibly new modules under `lib/dala/ui/widgets/` or `lib/dala/ui/`, and `lib/dala/ui/component.ex` only if shared metadata extraction is needed.
- APIs: `Dala.Ui.Widgets.*` function signatures and return shapes remain compatible; internal helper modules may be introduced.
- Dependencies/systems: Spark DSL entities/rendering and renderer expectations depend on widget/node shape; DSL verification and component registry must remain consistent.
- Risk: subtle node-shape regressions (missing prop keys/defaults) that break rendering. Mitigation: output-locking tests per representative component and no behavior changes.
