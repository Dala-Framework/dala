# Proposal

## Why

The Spark DSL implementation is spread across a large extension module (`Dala.Spark.Dsl`, ~1.2k LOC) and sizable transformer/verifier modules (`render` ~610 LOC, `dsl_verifier` ~660 LOC). The responsibilities (entity definitions, @ref/compute handling, render AST generation, verification, compile hooks, PubSub) are tightly packed, making behavior-preserving changes risky and slow to review.

## What Changes

- Modularize the Spark DSL implementation by responsibility: extension/schema definition, render AST generation, ref/compute expansion, verification, and compile-time hooks.
- Reduce duplication between compile-time verification (`DslVerifier` / extension verifier) and runtime verification paths, with a single source of truth for validation rules.
- Clarify boundaries around generated functions (`render/1`, mount/default handling, PubSub wiring) and keep DSL semantics unchanged.
- Add/strengthen tests for DSL expansion and verification warnings/errors (unknown props/components, @ref handling, conditionals/for/compute, handler checks).

## Capabilities

### New Capabilities

<!-- None. Behavior-preserving refactor; no new spec-level capability. -->

### Modified Capabilities

<!-- None. No spec-level requirement changes (skip_specs: true in .openspec.yaml). -->

## Impact

- Affected code: `lib/dala/spark/dsl.ex`, `lib/dala/spark/dsl_verifier.ex`, `lib/dala/spark/dsl_compile_hook.ex`, `lib/dala/spark/transformers/*.ex`, `lib/dala/spark/pubsub.ex`, and related DSL tests.
- APIs: public DSL surface (`use Dala.Spark.Dsl`, `screen/attributes/defui` macros, generated callbacks) remains compatible.
- Dependencies/systems: Spark compile-time transformers/verifiers, `Dala.Ui.Component` registry, `Dala.Ui.List` expansion/runtime render helpers.
- Risk: compile-time regressions or changed warning behavior. Mitigation: tests for macro expansion/render output and verifier diagnostics.
