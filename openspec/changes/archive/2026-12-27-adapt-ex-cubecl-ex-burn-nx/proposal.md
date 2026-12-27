# Proposal

## Why

The project has bumped ML/GPU dependencies (Nx 1.1, ex_cubecl 0.9.0, ex_burn 0.7.0 and related libs in `mix.exs`/`mix.lock`) but Dala's wrapper code still targets older ex_cubecl/ex_burn APIs in a few places. This creates compatibility drift and concrete breakage (notably ex_cubecl 0.9 pipeline parameter passing) that should be resolved now so the updated dependency set compiles and behaves as intended.

## What Changes

- Adapt `Dala.Gpu.Compute` wrapper code to the ex_cubecl 0.9.0 API surface (buffer/kernel/pipeline/async calls), fixing parameter-shape mismatches and aligning with current return contracts.
- Fix ex_cubecl pipeline stage wiring that currently passes serialized params (`term_to_binary`) where ex_cubecl 0.9 expects a params map (Dala pipeline and ML GPU inference pipeline build).
- Review and, where safe, expose useful ex_cubecl 0.9 runtime controls already present in the dep (`runtime_info`/`select_runtime`/device metadata) through Dala's compute API without changing existing call sites.
- Audit `Dala.ML.Burn` and `Dala.ML.Burn.*` wrappers against ex_burn 0.7.0 APIs (model/training/serving/cubecl bridge callbacks) and update only where signatures/behavior differ.
- Audit Nx 1.1 and bumped ML-lib usage in Dala ML/GPU code paths (Nx backend/defn/serving/tensor helpers, EMLX/Scholar/Axon/NxSignal touchpoints used by Dala) and make minimal compatibility updates if needed.
- Update stale docs/comments in touched modules/guides only when they would mislead about the supported versions/APIs (no broad doc rewrite).

**Non-goals / assumptions**
- No new ML/GPU product capability; this is dependency-compat adaptation.
- No native Rust NIF source changes planned (deps are hex packages; Dala native code untouched unless a compile issue proves otherwise).
- Keep existing Dala wrapper behavior/API stable except where required for correctness with the bumped deps.
- No vendoring or dependency downgrades.

## Capabilities

### New Capabilities

<!-- None. -->

### Modified Capabilities

<!-- None. No spec-level behavior changes; this preserves existing behavior against bumped dependency APIs. -->

## Impact

- **Affected code**: `lib/dala/gpu/compute.ex`, `lib/dala/gpu/compute/{buffer,kernel,pipeline}.ex`, `lib/dala/ml/gpu/inference.ex`, `lib/dala/media/gpu/processor.ex` (ex_cubecl usage), `lib/dala/ml/burn.ex`, `lib/dala/ml/burn/{training,serving}.ex` (ex_burn API surface), and lightly `lib/dala/ml/{nx,emlx,preprocess}.ex` / other Nx-touching code only if Nx 1.1 requires it.
- **Affected deps (already bumped by user)**: `ex_cubecl 0.9.0`, `ex_burn 0.7.0`, `nx 1.1.0`, `axon 0.9.0`, `scholar 0.5.0`, `nx_signal 0.4.0`, `emlx 0.6.0`, `polaris 0.2.0` (plus lockfile updates).
- **APIs/systems**: Dala GPU compute public wrapper (`Dala.Gpu.Compute*`), Dala Burn wrapper (`Dala.ML.Burn*`), GPU media/inference integration points; no Phoenix/UI/runtime protocol changes expected.
- **Risk**: optional-dep API drift causing compile/runtime errors in ML/GPU paths; mitigated by targeted API audit against dep sources and focused tests/compile checks for touched modules.
