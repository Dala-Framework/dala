# Tasks

## 1. Diagnostic envelope and verifier context

- [x] 1.1 Add additive diagnostic context fields in `lib/dala/spark/dsl_verifier.ex` (keep `type/module/line/message`; add screen/file/path/hint/construct as available) and update formatter/`print_warnings` to render file:line, screen/module, component path, and fix hint; verify with focused verifier unit tests covering unknown prop, unknown component, leaf-with-children, and invalid handler cases.
- [x] 1.2 Thread component breadcrumb/path context through entity verification in `lib/dala/spark/dsl_verifier.ex` so nested component diagnostics identify where the failure occurred; verify with a nested-tree test (e.g. failing child inside container) that asserts the reported path/breadcrumb.

## 2. Compile-time DSL diagnostics

- [x] 2.1 Update `lib/dala/spark/dsl_compile_hook.ex` to emit severity-correct compiler diagnostics (error vs warning), include consistent location/context from the verifier envelope, and still raise `CompileError` for error-level issues; verify with compile-time tests/fixtures that an error is labeled as error and a warning is not mislabeled.
- [x] 2.2 Normalize macro/parse-time DSL errors in `lib/dala/spark/dsl.ex` to use consistent actionable messages (module/screen, offending construct/value, expected form, suggestion when available) while preserving source file/line; verify with tests covering representative parse/macro failures (duplicate screen, invalid prop/condition/component usage as applicable).

## 3. mix dala.verify output and docs

- [x] 3.1 Update `lib/mix/tasks/dala.verify.ex` to present the same actionable diagnostic details (file:line, screen/module, path, hint) and a summary consistent with reported issues; verify with a task-level test or captured output test for a project/module with DSL issues.
- [x] 3.2 Update DSL verification documentation/examples as needed (`guides/spark_dsl.md` and/or relevant dev-tool docs) to reflect the diagnostic behavior users will see; verify the documented examples/commands match the implemented output format.

## 4. Integration verification

- [x] 4.1 Run targeted DSL/verify test files plus `mix format` and `mix credo --strict` for touched code, and confirm the delta scenarios in `openspec/changes/improve-dsl-build-diagnostics/specs/ui-screen-dsl/spec.md` are covered by tests or explicit verification notes.
