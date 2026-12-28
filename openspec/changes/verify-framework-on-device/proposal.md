# Proposal

## Why

Dala 0.12.0 landed large runtime and native changes — UI binary protocol v4, full-tree-first render dispatch with patch fallback, restored NIF wrappers, storage/setup facades, plugin/message-bus hardening, and expanded ML support — but on-device verification so far has been partial, and some smoke runs used UI-only harnesses without a BEAM event round-trip. We need a systematic, feature-by-feature verification pass on the booted iOS simulator and Android emulator so documented behavior is proven on the real runtime, defects found are fixed, and the results stay reproducible.

## What Changes

- Define a prioritized device verification matrix covering the framework's documented feature areas:
  1. Build, deploy, BEAM boot, distribution connection, and `Dala.Test` access.
  2. UI binary protocol v4 rendering (full tree + patches/fallback), UI component catalog rendering and interactions, theming/styling.
  3. Screen lifecycle, navigation stacks/tab bar/modals, event handling, Spark DSL and DSL verification.
  4. Dev tooling: runtime inspection (`Dala.Test`), runtime logs/log level, designer preview/codegen.
  5. Storage/files/blobs, device setup checks/apply, settings, clipboard, linking, permissions.
  6. Message bus/PubSub and plugin system lifecycle/registry.
  7. Hardware/connectivity, media, and ML/GPU features where supported by the target simulator/emulator.
- Run each applicable feature on both the iOS simulator and Android emulator using a BEAM-backed Dala app; exercise documented user interactions and confirm results through BEAM state (`Dala.Test`) plus visual checks where layout/rendering matters.
- Record per-feature results as pass, fail, or explicitly unsupported on that target (with reason and evidence), and fix failures in the owning repo (dala runtime/native/bridges, dala_dev build/deploy, or dala_new templates).
- Rebuild native artifacts when required, re-run the failing feature on device after each fix, and add automated regression coverage for every fixed defect.
- Publish the verification matrix and results in the repo docs, and update changelogs/guides where behavior, limitations, or setup requirements were clarified.

## Capabilities

### New Capabilities

- `device-feature-verification`: defines the requirement to maintain a documented framework feature verification matrix, verify each applicable feature end-to-end on iOS simulator and Android emulator, record pass/fail/unsupported evidence, and fix and regression-test defects uncovered by device verification.

### Modified Capabilities

<!-- None. -->

## Impact

- Runtime/native code in this repo: `lib/dala/**`, `ios/**`, `android/**`, `native/**`, protocol vectors/decoders.
- Cross-repo fixes as needed: `dala_dev` (build/deploy/device tooling) and `dala_new` (project and Android/iOS templates).
- Example/verification app under `examples/**` (or a dedicated verification app) used to exercise features on devices.
- Tests: Elixir tests, native/host protocol harnesses, and device verification evidence docs.
- No intended public API breakage; UI binary protocol remains v4.
