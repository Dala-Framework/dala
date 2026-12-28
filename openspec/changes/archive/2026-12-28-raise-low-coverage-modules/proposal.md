# Proposal

## Why

Coverage results show a large set of Dala modules at 0% or far below the project’s expected quality bar, including platform adapters, media/hardware/GPU APIs, onboarding tools, designer LiveView surfaces, and Spark-generated DSL option/entity modules. Raising coverage for these modules reduces regression risk in low-exercised but user-facing/runtime-critical paths.

## What Changes

- Add/expand ExUnit coverage for the listed low-coverage modules to raise **overall project line coverage to >80%** (measured by `mix test --cover`), using mock/stubbed NIF boundaries and pure-function tests where native/device runtimes are unavailable in CI.
- Add focused tests for designer modules (`Dala.Designer.*`) covering render/preview/codegen/live layout behavior that can run in test env.
- Add tests for platform/hardware/media/GPU/onboarding/wakelock/permissions modules through public APIs and adapter contracts (mocked `Dala.Platform.Native`/GPU/native boundaries as needed), including error/edge branches.
- Add tests for Spark-generated DSL option/entity modules listed in coverage by exercising generated structs/options/schema metadata through the DSL/component registry surface; where a generated module cannot be meaningfully instrumented independently, record the measurement constraint in tasks and cover via generated-module API assertions.
- Add any small test-support helpers needed for deterministic coverage (no runtime behavior changes).
- No production runtime behavior changes intended.

## Capabilities

### New Capabilities
<!-- None. No spec-level runtime behavior changes; this change adds tests/coverage only. -->

### Modified Capabilities
<!-- None. -->

## Impact

- Affected code: `test/**` (new/expanded tests), possibly `test/support/**` for mocks/helpers.
- Affected source (only if needed for testability): `lib/dala/designer/**`, `lib/dala/platform/**`, `lib/dala/hardware/**`, `lib/dala/media/**`, `lib/dala/gpu/**`, `lib/dala/onboarding/**`, `lib/dala/spark/dsl/**`, `lib/dala/permissions.ex`, `lib/dala/wakelock.ex` (test seams only, no behavior change).
- Verification: `mix test --cover` showing overall coverage >80%; `mix test`, `mix format`, `mix credo --strict`.
- Assumption (from user “1”, default for generated modules): include all listed modules in scope; priority is raising overall coverage above 80%, with Spark-generated DSL option/entity modules covered through generated-module/API assertions where practical.
