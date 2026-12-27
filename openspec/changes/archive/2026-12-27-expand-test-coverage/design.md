# Design

## Context

See `proposal.md` (Why). The codebase is largely untested by filename parity (106/152 lib modules have no same-named test file), but many untested modules are native/device-bound. The recently adapted ex_cubecl/ex_burn wrappers run in this environment (ExCubecl CPU fallback available; ML tests already pass), so they can be covered with deterministic CPU/runtime-guarded tests. No specs delta (test-only change).

Constraints:
- No production behavior changes except minimal bug fixes proven by a failing test.
- Tests must be deterministic and runnable in local dev/CI-like `mix test` environments without iOS/Android devices or GPU hardware.
- Optional deps (Nx/ExCubecl/ExBurn/EMLX etc.) are present in this repo but code still uses runtime guards; tests should not assume unavailable modules without checks.

## Goals / Non-Goals

**Goals:**
- Add high-value coverage for untested pure/logic modules and for the just-changed GPU/ML wrappers.
- Add edge-case/regression coverage in existing hot suites where gaps are obvious.
- Keep tests stable by isolating NIF/native uncertainty behind explicit guards and CPU-fallback expectations.

**Non-Goals:**
- Full line-coverage instrumentation or coverage percentage gate.
- End-to-end device/simulator UI tests, real camera/bluetooth/NFC/hardware tests.
- Broad refactors to make code "more testable" unless required by a concrete defect.

## Decisions

### 1) Prioritize by testability and risk
- **Decision**: Target three tiers: (1) pure struct/transform modules with no NIF (`Dala.Node` and similar), (2) wrappers with CPU fallback/runtime guards (`Dala.Gpu.Compute*`, ExCubecl-backed paths), (3) wrapper-contract tests for ML/GPU integration (`Dala.ML.Burn*`, `Dala.ML.Gpu.Inference`, `Dala.Media.Gpu.Processor`) using safe inputs and available modules.
- **Rationale**: Gives real codebase-wide progress without flaky device dependence.
- **Alternatives**: Only test new modules touched today (too narrow for option B). Attempt to test every missing module (unrealistic; many are hardware-bound).

### 2) Use real CPU fallback / real modules over heavy mocking
- **Decision**: Prefer calling real ExCubecl CPU-fallback APIs where already available (as verified in this session) and assert on shapes/return contracts; use `Code.ensure_loaded?/1`/`function_exported?/3` guards for optional modules.
- **Rationale**: Matches runtime behavior and catches integration drift; avoids brittle mock scaffolding.
- **Alternatives**: Mock ExCubecl/ExBurn modules globally (fragile, can mask API mismatches). Skip wrapper tests entirely (leaves recent risk uncovered).

### 3) Edge-case tests focus on contracts, not internals
- **Decision**: For existing suites (diff/renderer/socket/theme/ui/spark where touched), add boundary/empty/invalid-input/idempotency cases at public API boundaries.
- **Rationale**: Stable, intention-revealing tests; low maintenance.
- **Alternatives**: Snapshot/golden tests for large outputs (brittle) or white-box private-function tests.

### 4) Bug handling
- **Decision**: If a new test reveals a real defect, fix it minimally in production code and keep the regression test in the same change.
- **Rationale**: Coverage work commonly surfaces real issues; leaving them fails the purpose.
- **Alternatives**: Document-only (leaves known bug).

## Risks / Trade-offs

- [NIF/CPU fallback behavior differs across environments] → Guard with availability checks; assert stable contracts (e.g. returns `{:ok,_}`/struct) not timing/perf; skip with clear reason only when module/NIF unavailable.
- [Optional dep loading side effects] → Keep tests scoped, avoid global application config mutation except where already established.
- [Large scope creep] → Tasks name concrete target modules/files; "codebase-wide push" is satisfied by prioritized untested-module coverage plus edge-case expansions.

## Migration Plan

1. Add pure-module tests (no NIF) and run them.
2. Add GPU/ML wrapper tests using CPU fallback/guards and run targeted suites.
3. Add edge-case expansions to selected existing suites and run touched test files.
4. Run broader `mix test` subset/full as environment allows; fix any real regressions found.

Rollback: remove added tests (and any minimal bugfix paired with them) if they prove environment-flaky.

## Open Questions

- None blocking. If a selected native-bound module cannot be exercised deterministically in this environment, replace it with the next highest-value untested pure module and record the substitution in task notes.
