# Tasks

## 1. Behavior-locking baseline

- [x] 1.1 Add widget characterization tests covering representative components (layout container, text/button, input control, media component, navigation component, overlay/modal, `native_view`) asserting emitted node maps; verify `mix test` passes for the new tests.
- [x] 1.2 Add tests for prop normalization/default/variant behavior (keyword list vs map input, variant presets, accessibility/gesture props) on representative widgets; verify tests pass on current implementation.

## 2. Shared constructor helpers

- [x] 2.1 Introduce a widgets helper module for prop normalization and node assembly (leaf/container/common prop filtering) with unit coverage; verify helper tests pass.
- [x] 2.2 Migrate one widget category (e.g. layout containers) to use helpers while keeping `Dala.Ui.Widgets` API unchanged; verify characterization tests from 1.1 remain green.

## 3. Module organization

- [x] 3.1 Extract remaining widget categories into focused internal modules/grouped sections and delegate from `Dala.Ui.Widgets`; verify all widget characterization tests pass.
- [x] 3.2 Reconcile prop/default definitions with `Dala.Ui.Component` metadata where safe (no output change) and document the source-of-truth rule; verify `mix compile` and widget tests pass.

## 4. Verification

- [x] 4.1 Run `mix format` and `mix credo --strict` on touched widget modules; verify both exit cleanly.
- [x] 4.2 Run full `mix test` to confirm no node-shape regressions; verify exit code 0.
