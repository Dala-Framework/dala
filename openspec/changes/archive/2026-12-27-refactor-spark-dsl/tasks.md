# Tasks

## 1. Behavior-locking baseline

- [x] 1.1 Add/extend DSL render tests covering @ref interpolation, bare @ref/compute props, conditionals, `for` loops (keyed/unkeyed), and defui/local component expansion; verify `mix test` passes for DSL-focused tests.
- [x] 1.2 Add/extend verifier tests covering unknown component/prop, invalid handler/event values, leaf-with-children, and invalid variant/attribute cases; verify expected warning/error behavior is locked.

## 2. Render transformer modularization

- [x] 2.1 Extract pure helper functions/modules for @ref/compute parsing and prop/child AST construction from `Dala.Spark.Transformers.Render`; verify 1.1 tests still pass.
- [x] 2.2 Extract control-flow/list expansion helpers (if/unless/for) and keep generated `render/1` shape unchanged; verify 1.1 tests still pass.

## 3. DSL/verifier consolidation

- [x] 3.1 Split `Dala.Spark.Dsl` into focused internal sections/helpers while keeping `use Dala.Spark.Dsl` and macro entry points unchanged; verify `mix compile` and DSL tests pass.
- [x] 3.2 Consolidate verifier/compile-hook validation paths to use shared rule logic in `Dala.Spark.DslVerifier` (or extracted shared module); verify 1.2 tests still pass.

## 4. Verification

- [x] 4.1 Run `mix format` and `mix credo --strict` on touched Spark modules; verify both exit cleanly.
- [x] 4.2 Run full `mix test` to confirm no DSL compile/runtime regressions; verify exit code 0.
