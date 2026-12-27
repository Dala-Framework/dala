# Proposal

## Why

The new Elixir/DSL component catalog entries (`dropdown_select`, `link`, `pager`, `rich_text`, `swipe_actions`) exist, but native renderer parity is incomplete: iOS has only unverified scaffolding and the Android renderer (DalaBridge.kt.eex template) has no cases for these components. This leaves the existing `ui-component-platform-support` spec unmet for these components.

## What Changes

- Implement native rendering and interaction for `dropdown_select`, `link`, `pager`, `rich_text`, and `swipe_actions` on iOS (`ios/DalaNode.*`, `ios/DalaRootView.swift`).
- Implement native rendering and interaction for the same 5 components in the Android renderer template (`dala_new/priv/templates/dala.new/android/app/src/main/java/__java_path__/DalaBridge.kt.eex`), and confirm any other Android renderer source-of-truth locations that must stay in sync.
- Add/fix DalaNode prop parsing and event wiring needed by these components (JSON path; align binary path only where already in scope).
- Add platform smoke/build verification for the 5 components on iOS and Android.
- No new component names/types; no breaking API changes.

## Capabilities

### New Capabilities
<!-- None - this change implements existing spec requirements. -->

### Modified Capabilities
<!-- None - no spec-level behavior change; fulfills existing ui-component-platform-support requirements. -->

## Impact

- iOS: `ios/DalaNode.h`, `ios/DalaNode.m`, `ios/DalaRootView.swift`
- Android template: `dala_new/priv/templates/dala.new/android/app/src/main/java/__java_path__/DalaBridge.kt.eex` (and any other renderer copies identified during implementation)
- Elixir: only if prop/event contract adjustments are needed for native parity (expected minimal)
- Verification: iOS simulator/device build + Android emulator/build smoke checks
- Related specs: `ui-component-platform-support`, `ui-component-catalog` (no requirement changes)
