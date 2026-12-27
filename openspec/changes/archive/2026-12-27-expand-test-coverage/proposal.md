# Proposal

## Why

The codebase has 152 modules under `lib/dala` but only 77 test files, leaving many pure/logic modules and recently changed GPU/ML wrappers without dedicated coverage. A focused coverage push reduces regressions in the hot paths (render/diff/ui/spark) and de-risks the newly updated ExCubecl/ExBurn integration.

## What Changes

- Add dedicated unit tests for currently untested pure/logic modules with high value and low native dependency (starting with `Dala.Node` and other small facades/helpers selected during implementation).
- Add tests for the GPU compute wrappers adapted to ex_cubecl 0.9 (`Dala.Gpu.Compute`, `Dala.Gpu.Compute.Buffer/Kernel/Pipeline`) covering pure API/shape/command-construction behavior and CPU-fallback/NIF-available smoke paths where supported.
- Add tests for ML/GPU integration wrappers (`Dala.ML.Burn*`, `Dala.ML.Gpu.Inference`, `Dala.Media.Gpu.Processor`) that validate contracts/guards/edge cases without requiring device-only hardware.
- Expand existing test suites with edge cases (nil/empty/boundary inputs, invalid args, no-op/idempotent paths, and regression cases around recently changed code).
- Keep production behavior unchanged; test-only change unless a test exposes a real bug (bugs are fixed minimally with regression tests).

**Non-goals / assumptions**
- No product/spec-level behavior changes (test/quality hardening only).
- No attempt to exercise real device hardware (camera/bluetooth/NFC/sensors/Metal/GPU device) in CI-less local tests; native-dependent modules are covered via guards, pure helpers, or mockable boundaries only.
- "Codebase-wide" means prioritized coverage across untested modules, not 100% line coverage in one pass.
- Acceptance target: new/updated tests pass locally (`mix test` for touched suites; broader run when feasible) and cover the selected untested modules/edge cases named in tasks.

## Capabilities

### New Capabilities

<!-- None. Test-only change. -->

### Modified Capabilities

<!-- None. No spec-level behavior changes. -->

## Impact

- **Affected code**: `test/**` (new and updated ExUnit tests), plus minimal production fixes only if tests reveal defects.
- **Primary target areas**: `lib/dala/node.ex`, `lib/dala/gpu/compute*.ex`, `lib/dala/ml/gpu/inference.ex`, `lib/dala/media/gpu/processor.ex`, `lib/dala/ml/burn*.ex`, and selected existing suites (`test/dala/diff_test.exs`, renderer/ui/spark/theme/socket where edge gaps are found).
- **APIs/systems**: no public API changes intended; ExUnit test suite only.
- **Risk**: flaky tests if they depend on NIF/device state; mitigated by using CPU fallback, runtime guards, and deterministic inputs.
