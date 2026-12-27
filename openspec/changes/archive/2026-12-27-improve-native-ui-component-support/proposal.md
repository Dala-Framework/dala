# Proposal

## Why

Dala already exposes a broad UI component registry, but support is uneven across the registry, widgets, Spark DSL, and iOS/Android native renderers. Adding missing must-have native components first (and then closing support gaps) will make common mobile UI patterns buildable without dropping to platform-specific escape hatches.

## What Changes

- Audit the existing UI component surface (registry, widgets, Spark DSL, renderer/token mapping, iOS/Android native rendering) to identify missing must-have native components and declared components with weak/incomplete support.
- Add missing must-have native UI components, prioritized before parity fixes. Candidate must-have additions to validate during spec/design (based on common iOS/Android UI patterns and current gaps): `dropdown_select` (form select/picker), `link` (semantic tappable link), `pager` (swipeable pages with indicator), `rich_text` (multi-span/basic markdown-style text), and `swipe_actions` (swipe-to-reveal actions/dismissible row behavior).
- Improve support for existing declared components where props/events/behavior are missing or inconsistent across iOS and Android, including DSL/widget/renderer parity.
- Add/update tests and documentation for new and improved components.
- No intentional breaking API removals; any compatibility-impacting prop/behavior normalization discovered during audit will be called out explicitly in design/spec deltas.

## Capabilities

### New Capabilities
- `ui-component-catalog`: Defines the cross-platform Dala UI component catalog that must be available through the component registry, widgets, and Spark DSL, including required must-have native components.
- `ui-component-platform-support`: Defines the expected iOS/Android rendering and interaction support for declared catalog components, including prop/event parity and handling of unsupported cases.

### Modified Capabilities
- None.

## Impact

- Affected code: `lib/dala/ui/component.ex`, `lib/dala/ui/widgets/*`, `lib/dala/ui/widgets.ex`, `lib/dala/spark/dsl.ex`/generated DSL entities, `lib/dala/ui/renderer/*`, `ios/DalaRootView.swift` (and related iOS native view/model files), Android renderer/bridge code under `android/`, and component-related tests/docs.
- APIs: additive component/widget/DSL surface; potential additive props/events for existing components.
- Dependencies/systems: iOS SwiftUI/UIKit-native behaviors and Android Compose/View-native behaviors; no new external service dependencies expected.
- Assumptions (to confirm during implementation planning): "must-have missing" components are the candidate set above unless audit reveals a higher-priority native gap; priority is new components first, then parity/support improvements.

## Scope Update (2026-12-27)

User explicitly confirmed narrowing acceptance to Elixir-side support only (registry/widgets/DSL/renderer encoder contract + tests/docs). Native iOS/Android renderer implementation and platform smoke/build verification are deferred to follow-up work; prepared iOS patches were left in working tree but not platform-verified.
