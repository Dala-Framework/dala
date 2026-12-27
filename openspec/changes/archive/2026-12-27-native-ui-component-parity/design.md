# Design

## Context

See `proposal.md` for motivation. The Elixir-side catalog/widgets/DSL/encoder support for `dropdown_select`, `link`, `pager`, `rich_text`, and `swipe_actions` already exists (v0.10.0 unreleased work). Native rendering is incomplete:

- iOS (this repo): `ios/DalaNode.h/m` and `ios/DalaRootView.swift` have unverified scaffolding added; prop parsing and view behavior are partial.
- Android: UI renderer lives in `dala_new/priv/templates/dala.new/android/app/src/main/java/__java_path__/DalaBridge.kt.eex` (`RenderNode` + `when(node.type)`, JSON `setRootJson` path). No Android renderer source exists in `dala/android/`.
- Existing specs `ui-component-catalog` and `ui-component-platform-support` already define required behavior (`skip_specs: true` for this change).

## Goals / Non-Goals

**Goals:**
- Make the 5 components render and emit their documented interactions on iOS and Android.
- Align native prop parsing/event payloads with the Elixir component contracts.
- Keep JSON render path working on both platforms; keep iOS binary mapping stable (append-only).

**Non-Goals:**
- Adding new component types or changing existing component names/types.
- Full rich markdown/HTML engine or complex swipe gesture system beyond minimal contract.
- Fixing unrelated audited component gaps (e.g. `empty_state/skeleton/avatar/stepper/grid/list_item`) except where required for these 5.
- Broad binary-protocol remap across all components.

## Decisions

### 1. Implement iOS in this repo; Android in `dala_new` template
**Decision:** Patch iOS renderer in `ios/` here. Patch Android `RenderNode`/helpers in `dala_new` template `DalaBridge.kt.eex`.
**Rationale:** Matches repo topology (native bridge/runtime in `dala`, generator templates in `dala_new`). Android UI renderer source is not present in `dala/android/`.
**Alternative:** Only patch dala - rejected (no Android renderer source here). Only patch template - rejected (iOS source is here).

### 2. Minimal contract fidelity per component
**Decision:** Implement the smallest native behavior that satisfies the already-defined Elixir props/events.
- `dropdown_select`: options list (`label`/`value` strings), selected `value`, `on_change` with selected value string; disabled/placeholder/label.
- `link`: text + URL open via platform handler; `on_tap` preferred when provided; underline default.
- `pager`: children as pages, `index`/`selected_page` binding, `on_change` with integer index, `show_indicator`.
- `rich_text`: render `text` (plain + basic styling support as feasible); treat `spans` as optional structured input if easy, else document limitation.
- `swipe_actions`: trailing/leading action buttons with `on_action(id)`; `on_dismiss` only if platform-native and low-risk.
**Rationale:** Matches current Elixir contracts and avoids speculative API growth.
**Alternative:** Full markdown/spans and full dismissible gestures now - rejected (high risk/scope).

### 3. Add explicit DalaNode prop plumbing for iOS
**Decision:** Add/confirm DalaNode fields and `applyProps` parsing for `options`, `value/selected_page/index`, `show_indicator`, `spans`, `leading_actions/trailing_actions`, and URL/text fields needed by these components.
**Rationale:** Current scaffold uses mismatched fields (`tabs`, `progressValue`, `showUrl`) and will not honor contracts.
**Alternative:** Reuse unrelated existing fields - rejected (fragile, unclear).

### 4. Keep binary mapping append-only; do not remap
**Decision:** Keep encoder stable order and iOS byte cases appended (46-50 for the 5 new components). Do not reorder existing bytes.
**Rationale:** Prevents breaking existing binary indices.
**Alternative:** Full remap/alignment across all components - deferred (cross-repo/native risk).

### 5. Verification by platform smoke tests
**Decision:** Add/adjust Elixir contract tests where needed; verify iOS and Android by building/running and exercising each component interaction.
**Rationale:** Native rendering cannot be fully proven by Elixir tests alone.

## Risks / Trade-offs

- [Android renderer copy drift] → Update template and document/check generated project copies during implementation.
- [iOS DalaNode model complexity] → Limit to props required by these 5 components.
- [Rich text / swipe actions platform differences] → Support minimal contract; emit explicit limitation if a behavior is unsupported.
- [Binary path mismatch remains for legacy indices] → Keep append-only; avoid depending on remap in this change.

## Migration Plan

1. Finalize per-component prop/event contract checklist (from existing Elixir API).
2. Implement iOS DalaNode + SwiftUI cases and verify on simulator/device.
3. Implement Android Compose cases in `DalaBridge.kt.eex` and verify on emulator/device.
4. Run Elixir targeted tests + format/compile.
5. Rollback: revert native cases/props; Elixir API remains additive.

## Open Questions

- Are there other Android renderer copies outside `dala_new/priv/templates` that must be updated for this repo's release flow? (Deferrable discovery during implementation; does not change the contract.)
