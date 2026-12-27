# Tasks

## 1. ExCubecl 0.9 API alignment

- [x] 1.1 Update `Dala.Gpu.Compute.Pipeline` kernel stage to pass `params` as a map to `ExCubecl.pipeline_add/5` (remove `term_to_binary` encoding) and confirm the module compiles against ex_cubecl 0.9 (`mix compile` or `mix compile --force lib/dala/gpu/compute/pipeline.ex`).
- [x] 1.2 Update `Dala.ML.Gpu.Inference` pipeline build to pass params as a map to `ExCubecl.pipeline_add/5` and keep return-shape handling compatible with 0.9; verify by compiling the module.
- [x] 1.3 Audit `Dala.Gpu.Compute`/`Buffer`/`Kernel` for ex_cubecl 0.9 contract mismatches (buffer/read/run_kernel/submit/poll/wait/device_count/kernels) and apply minimal fixes only where needed; verify with `mix compile` and a focused `iex -S mix` smoke check that `Dala.Gpu.Compute.available?/0` and `Dala.Gpu.Compute.device_info/0` do not raise when ex_cubecl is loaded.
- [x] 1.4 Add additive ex_cubecl 0.9 runtime pass-throughs in `Dala.Gpu.Compute` (`runtime_info/0`, `select_runtime/1`) with runtime guards and docstrings; verify by compiling and confirming functions exist (`function_exported?(Dala.Gpu.Compute, :runtime_info, 0)`).

## 2. ExBurn 0.7 / Nx 1.1 compatibility audit

- [x] 2.1 Audit `Dala.ML.Burn` delegates against ex_burn 0.7 (`ExBurn.Model/Training/Serving/CubeclBridge/BurnBridge/Tensor`) and fix only confirmed signature/return mismatches; verify by compiling `lib/dala/ml/burn.ex`.
- [x] 2.2 Audit `Dala.ML.Burn.Training` and `Dala.ML.Burn.Serving` callback/serving wrappers against ex_burn 0.7 module names and signatures; verify by compiling those modules and running `mix test test/dala/ml --seed 0` (or the closest available ML test subset) if present.
- [x] 2.3 Audit Nx 1.1 / bumped ML-lib usage in Dala ML paths (`Dala.Ml.Nx`, `Dala.ML.EMLX`, `Dala.ML.Preprocess`, GPU inference tensor conversions) for deprecated/changed APIs and apply minimal fixes; verify with `mix compile` and existing ML tests (`mix test test/dala/ml --seed 0`).

## 3. Integration checks and doc touch-ups

- [x] 3.1 Review `Dala.Media.Gpu.Processor` ex_cubecl 0.9 usage (`Media/Filter/Video/Audio/Transcode` calls and pipeline helpers) and adjust only confirmed incompatibilities; verify by compiling the module.
- [x] 3.2 Update stale version/API comments in touched modules/guides (e.g. ex_cubecl version references) only where misleading; verify the referenced API names match the bumped deps.
- [x] 3.3 Run project checks for touched scope (`mix compile` and targeted tests for changed modules; run broader `mix test` only if environment/deps support it) and record any environment-limited gaps in the implementation notes; verify command outputs are captured.
