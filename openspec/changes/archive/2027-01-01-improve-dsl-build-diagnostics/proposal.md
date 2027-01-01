# Proposal

## Why

DSL screen authoring errors are caught at build/verify time today, but the diagnostics are inconsistent and often hard to trace: compile-hook output can label errors as warnings, nested component failures lack a component path/screen context, and `mix dala.verify --dsl` reports do not consistently show actionable file locations and fixes. This makes broken screen definitions slower to debug during `mix compile` and `mix dala.verify`.

## What Changes

- Standardize build-time DSL diagnostic messages across macro/parse errors (`Dala.Spark.Dsl`), compile-time verification (`Dala.Spark.DslCompileHook`), and verifier/report output (`Dala.Spark.DslVerifier`, `mix dala.verify --dsl`).
- Include consistent context in diagnostics: module/screen, source file and line (when available), component path/breadcrumb for nested entities, the offending value/construct, and a concrete fix suggestion when one can be determined.
- Make compile-hook severity/output consistent (errors reported as errors, warnings as warnings) while preserving the existing "fail the build on DSL errors" behavior.
- Improve `mix dala.verify --dsl` human-readable output to make issues easy to locate and act on (grouping/context, file:line, summary that matches reported issues).
- Keep verification coverage the same (unknown component/prop, invalid handler/attribute/variant, leaf-with-children, missing/unused handlers, duplicate/invalid screen definitions) but make each case easier to track.

## Capabilities

### New Capabilities

<!-- None. -->

### Modified Capabilities
- `ui-screen-dsl`: Strengthen and clarify DSL build/verification diagnostic requirements so compile-time and `mix dala.verify --dsl` failures are actionable and consistently located.

## Impact

- Affected code: `lib/dala/spark/dsl.ex`, `lib/dala/spark/dsl_compile_hook.ex`, `lib/dala/spark/dsl_verifier.ex`, `lib/mix/tasks/dala.verify.ex` (and any directly related DSL diagnostic helpers/tests).
- Affected behavior: developer-facing compile/verify diagnostics only; no runtime screen rendering behavior or wire protocol changes intended.
- APIs: no breaking public API intended; diagnostic text/format may change and verifier warning maps may gain additive context fields.
- Dependencies/systems: none.
