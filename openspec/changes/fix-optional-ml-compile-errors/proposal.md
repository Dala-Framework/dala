# Proposal

## Why

Dala declares its ML/Nx/Burn/CubeCL dependencies as optional, but a real app that depends on `dala` without those optional packages fails to compile on Elixir 1.18. The Elixir 1.18 type checker reports hard errors for optional-dep struct patterns in `lib/dala/ml/pipeline.ex` (`%ExBurn.Model{}` and `%Nx.Tensor{}`), causing `mix compile` to stop with `Type checking failed with errors ==` (reproduced in `/Volumes/Manh500G1/Dala/test_proj/hello`, which depends on `{:dala, "~> 0.15.0"}` with no Nx/Axon/ExBurn/ExCubeCL deps).

## What Changes

- Make optional-ML code paths compile when optional deps (`nx`, `axon`, `ex_burn`, `ex_cubecl` and related optional packages) are not installed.
- Replace compile-time struct patterns that reference optional modules with runtime-safe guards that preserve existing behavior when the deps are present.
- Guard the unguarded `ExBurn.NifHelper` calls in `Dala.ML.Burn` (`nif_helper_gpu_available?/0`, `nif_helper_device_name/0`) consistently with the module's existing `available?/0`/runtime-guard pattern.
- Eliminate the reported undefined-module/struct compile errors and warnings that break dependency compilation in real apps; no ML API or runtime behavior changes when optional deps are installed.

## Capabilities

### New Capabilities

<!-- None. This change restores compile compatibility for already-documented optional ML integrations; no new spec-level capability. -->

### Modified Capabilities

<!-- None. No spec-level requirement changes (bugfix/compile-compatibility). `skip_specs: true` is set in `.openspec.yaml`. -->

## Impact

- Affected code: `lib/dala/ml/pipeline.ex` (confirmed hard errors at the `%ExBurn.Model{}` and `%Nx.Tensor{}` patterns) and `lib/dala/ml/burn.ex` (unguarded `ExBurn.NifHelper` calls). Other ML modules emit optional-dep undefined-module warnings under the same conditions; the implementation should audit and handle the same class of issue where it causes compile failure/noise in dep-missing environments.
- APIs: no public API changes intended.
- Dependencies/systems: restores compatibility with the declared-optional dep model (`mix.exs` optional deps: `nx`, `emlx`, `polaris`, `scholar`, `nx_signal`, `axon`, `ex_cubecl`, `ex_burn`). Affects apps compiling `dala` as a dependency on Elixir ~1.18 without those packages.
