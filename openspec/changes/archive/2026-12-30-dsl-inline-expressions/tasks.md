# Tasks

## 1. Parser and render-time expression evaluation

- [x] 1.1 Add ref-bearing expression detection and conversion in `lib/dala/spark/dsl.ex` so `convert_value_node/2` (and condition fallback) accepts expressions containing `@ref`/in-scope loop vars/defui args by recursively converting ref leaves into existing markers; verify with a test that `radio selected: @plan == "starter"` compiles and renders `true`/`false` based on assign.
- [x] 1.2 Extend `lib/dala/spark/transformers/render/values.ex` to rebuild generic AST expression nodes containing converted markers (after specific handlers); verify with tests covering operator ref expressions in props (boolean `!@flag`, comparison `@count > 0`, string concat `@name <> "!"`) and a ref-bearing function call in a condition (`String.starts_with?(@name, "A")`).
- [x] 1.3 Preserve the ref-free guard by keeping the existing compile error/guidance when an unsupported expression contains no ref/loop var/defui arg; verify with regression tests for a ref-free expression in a prop and in an `if` condition that assert `CompileError` mentions `compute(fn assigns -> ... end)`.

## 2. Loop, defui, and diagnostic integration

- [x] 2.1 Extend ref-collection and runtime marker substitution (`lib/dala/spark/transformers/render.ex`, `lib/dala/spark/transformers/render/markers.ex`, and any needed loop runtime path) to traverse generic AST expression nodes; verify with a test that an undeclared `@ref` inside a prop expression emits the existing undeclared-ref warning.
- [x] 2.2 Add coverage for mixed bindings in expressions; verify with tests that a `for` body prop expression (`item.id == @selected_id`) evaluates per row and that a loop condition with a ref-bearing expression still renders correctly.
- [x] 2.3 Add coverage for defui argument + `@ref` expressions in prop values; verify with a test that a shared/local `defui` renders the expression against the passed argument and current assigns.

## 3. Documentation

- [x] 3.1 Update `guides/spark_dsl.md` and `skill-generate-screen-dsl.md` to document ref-bearing expressions in prop values/conditions (including the `radio selected: @plan == "starter"` example) and note that `compute/1` remains for ref-free or complex logic; verify docs match behavior by running the relevant DSL tests (`mix test test/dala/spark`).

## Workflow follow-up

- When ready for implementation, start the OpenSpec apply workflow for `dsl-inline-expressions` and work through these tasks.
- Archive the change after implementation/review requirements are satisfied.
