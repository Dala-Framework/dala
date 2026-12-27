# Design

## Context

Dala UI components are defined centrally in `lib/dala/ui/component.ex` and surfaced through widgets (`lib/dala/ui/widgets/*`), Spark DSL entities (`lib/dala/spark/dsl.ex` / generated entities), renderer/token encoding (`lib/dala/ui/renderer/*`), and native renderers (`ios/DalaRootView.swift` and Android renderer/bridge code). The registry currently contains many components, but support is uneven across these layers. See `proposal.md` for motivation and the delta specs for required behavior.

Constraints:
- iOS and Android are both in scope.
- Changes must be additive (no component renames/type changes).
- Priority is adding missing must-have components first, then parity/support improvements.
- The user delegated selection of "must-have missing" components to the audit; this design records the initial candidate set.

## Goals / Non-Goals

**Goals:**
- Add missing must-have native components end-to-end (registry, widget API, DSL, renderer mapping, iOS/Android native support, tests/docs).
- Establish an explicit audit checklist for declared components vs platform support and close high-value gaps.
- Keep component contracts consistent (props/events/categories) across Elixir and native layers.

**Non-Goals:**
- New non-UI platform services or plugin marketplace work.
- Navigation architecture redesign.
- Replacing the binary render protocol or DSL architecture.
- Full pixel-identical parity where a platform limitation requires an explicit documented difference.

## Decisions

### 1. Treat `Dala.Ui.Component` as the source of truth
**Decision:** Every new/improved component starts with a registry entry (name/type/category/props/defaults/docs), then propagates to widgets, DSL, renderer tokens/encoding, and native implementations.
**Rationale:** The codebase already uses the registry as the central component definition; this avoids drift between DSL/widgets/renderer.
**Alternatives considered:** Add native-only components ad hoc (rejected: breaks DSL/widget parity) or add DSL-only components (rejected: no runtime support).

### 2. Add must-have missing components first, using an audit-confirmed candidate set
**Decision:** Implement new components before parity fixes. Initial candidates are `dropdown_select`, `link`, `pager`, `rich_text`, and `swipe_actions`.
**Rationale:** Matches user priority and delivers immediate coverage for common mobile patterns.
**Alternatives considered:** Fix existing parity first (rejected: conflicts with requested priority). Add a larger component batch (rejected: scope/risk too high for one change).
**Audit rule:** During implementation planning/execution, confirm each candidate against current registry/native behavior. If a candidate is already covered or blocked by platform constraints, defer it with a recorded reason and substitute the next highest-value missing native component.

### 3. Define component contracts by behavior, not platform widget names
**Decision:** Specs/tasks define required behavior (selection, navigation, link activation, rich text rendering, swipe actions) and map to native idioms (SwiftUI/UIKit on iOS, Compose/View on Android).
**Rationale:** Cross-platform API should stay stable while native implementations use platform-appropriate controls.
**Alternatives considered:** Force identical visual/control implementation (rejected: brittle and unnatural on platforms).

### 4. Use a parity audit matrix before/while fixing existing support
**Decision:** Produce a checklist mapping each declared component to: registry/widget/DSL presence, renderer token/encoding, iOS case/support, Android case/support, and tests. New components land first; then address gaps found in existing components.
**Rationale:** Makes "better support" measurable and prevents silent omissions.
**Alternatives considered:** Ad-hoc fixes without a matrix (rejected: easy to miss components).

### 5. Verification focuses on contract and platform-relevant paths
**Decision:** Add/extend Elixir tests for registry/widget/DSL/renderer contracts and add platform-side checks/tests where the codebase already supports them; include manual smoke cases for native rendering when automation is unavailable.
**Rationale:** The change spans Elixir and native code; contract tests catch regressions early while native smoke checks confirm real rendering.
**Alternatives considered:** Only native manual testing (rejected: weak regression safety) or only Elixir tests (rejected: misses renderer integration).

## Risks / Trade-offs

- [Native behavior differs by platform] → Define behavior-level contract and document explicit limitations only when parity is not feasible.
- [Scope expands during audit] → Keep "new components first" limited to the candidate set plus only clearly must-have substitutions; move remaining gaps to follow-up changes.
- [Renderer/token/DSL drift] → Require registry-driven updates and contract tests for every added component.
- [Rich text / swipe actions can be complex] → Start with a minimal cross-platform prop/event contract; defer advanced features not needed for must-have use.
- [Android/iOS code paths differ in maturity] → Track support per platform in the audit matrix and do not mark a component supported until both sides meet the contract.

## Migration Plan

1. Run a component audit and finalize the must-have missing list (candidates preselected).
2. Add new components end-to-end (Elixir contract first, then iOS/Android rendering).
3. Apply parity/support fixes for existing components found by audit (after new components).
4. Add tests/docs and run targeted verification (`mix test`, format/credo as applicable; platform build/smoke checks for touched native code).
5. Rollback strategy: revert additive component commits; no data migration or persisted schema changes.

## Open Questions

- None blocking. Any deferred candidate component will be recorded in `tasks.md` with a reason during implementation planning/execution.

## Scope Update (2026-12-27)

User explicitly narrowed acceptance to Elixir-side support. Native iOS/Android renderer implementation and smoke verification were deferred by confirmation; iOS patch scaffolding was prepared in-repo (`ios/DalaNode.h`, `ios/DalaNode.m`, `ios/DalaRootView.swift`) but not built or smoke-tested.
