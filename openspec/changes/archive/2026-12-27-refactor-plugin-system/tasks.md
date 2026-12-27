# Tasks

## 1. Behavior-locking baseline

- [x] 1.1 Add tests that define sample plugins using both DSL styles (top-level and `plugin do`) and assert `__plugin_info__/0`, components, capabilities, permissions, dependencies, and native module metadata; verify tests pass.
- [x] 1.2 Add tests for registry/lifecycle flows (register/lookup, status transitions, dependency checks, capability/platform queries, manifest/protocol generation); verify tests pass on current behavior.

## 2. Plugin metadata normalization

- [x] 2.1 Extract a pure plugin metadata builder/validator used by compile-time plugin assembly; verify 1.1 tests still pass.
- [x] 2.2 Refactor `Dala.Plugin` macros to delegate to shared builder/normalization while keeping macro names/arities unchanged; verify sample-plugin compilation tests pass.

## 3. Lifecycle and registry contracts

- [x] 3.1 Refactor lifecycle/registry internals to use explicit transition/error handling with shared validation where appropriate; verify 1.2 lifecycle/registry tests pass.
- [x] 3.2 Align manifest/protocol generation with normalized metadata and document plugin author invariants in moduledocs; verify manifest/protocol tests pass.

## 4. Verification

- [x] 4.1 Run `mix format` and `mix credo --strict` on touched plugin modules; verify both exit cleanly.
- [x] 4.2 Run full `mix test` to confirm no plugin registration/lifecycle regressions; verify exit code 0.
