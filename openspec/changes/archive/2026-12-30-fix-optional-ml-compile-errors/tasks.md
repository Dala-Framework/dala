# Tasks

## 1. Fix blocking optional-struct compile errors

- [x] 1.1 In `lib/dala/ml/pipeline.ex`, replace the `%ExBurn.Model{}` case pattern in `train_model/5` (around line 467) with an `is_struct(..., ExBurn.Model)` runtime guard that preserves the same branch behavior; verify by reading the updated clause and confirming no `%ExBurn.Model{}` compile-time struct pattern remains there.
- [x] 1.2 In `lib/dala/ml/pipeline.ex`, replace the `%Nx.Tensor{}` struct clause in `to_number/1` (around line 906) with an `is_struct(..., Nx.Tensor)` runtime guard that preserves the same return/exception behavior; verify by reading the updated clause and confirming no `%Nx.Tensor{}` compile-time struct pattern remains there.
- [x] 1.3 Audit other optional-dep struct patterns in `lib/dala/ml/` (e.g. `%Nx.Tensor{}` clauses in `lib/dala/ml/inference.ex`) and apply the same runtime-safe guard shape where they can trigger Elixir 1.18 optional-dep compile errors; verify with `rg "%Nx\.Tensor\{|%ExBurn\.Model\{" lib/dala/ml` showing only intentionally safe/justified remaining cases (or none).

## 2. Guard unguarded ExBurn.NifHelper wrappers

- [x] 2.1 In `lib/dala/ml/burn.ex`, guard `nif_helper_gpu_available?/0` and `nif_helper_device_name/0` with a module-availability/runtime check consistent with existing Burn wrappers, returning a safe fallback when `ExBurn.NifHelper` is unavailable; verify by reading the functions and confirming they no longer call `ExBurn.NifHelper` unconditionally.
- [x] 2.2 Add or adjust tests covering the guarded NifHelper wrapper behavior when `ExBurn.NifHelper` is unavailable (and existing behavior when available, if testable in this repo context); verify with `mix test` for the touched test file(s).

## 3. Verify real-app compile compatibility

- [x] 3.1 Run `mix compile` in `/Volumes/Manh500G1/Dala/dala` and confirm no new compile errors/warnings are introduced by the change; verify the command exits 0.
- [x] 3.2 Reproduce the reported scenario by running `mix compile` in `/Volumes/Manh500G1/Dala/test_proj/hello` (dala dep, no optional Nx/Axon/ExBurn/ExCubeCL deps) and confirm the previous `error: struct ExBurn.Model is undefined` / `error: struct Nx.Tensor is undefined` and `Type checking failed with errors ==` no longer occur; verify the command exits 0.
