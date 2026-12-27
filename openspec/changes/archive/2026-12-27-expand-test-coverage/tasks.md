# Tasks

## 1. Pure module coverage (no NIF)

- [x] 1.1 Add `test/dala/node_test.exs` covering `Dala.Node` construction (`new`/`from_map`), default/id behavior, children/props normalization, and edge cases (nil/missing fields, nested maps); verify with `mix test test/dala/node_test.exs --seed 0`.
- [x] 1.2 Add `test/dala/event_facade_test.exs` (or equivalent) for `Dala.Event` facade/struct contract and edge cases (missing/invalid fields, dispatch/handler guard behavior as exposed) using deterministic inputs; verify with `mix test test/dala/event_facade_test.exs --seed 0`.

## 2. GPU compute wrapper coverage (ExCubecl CPU fallback)

- [x] 2.1 Add `test/dala/gpu/compute/buffer_test.exs` covering buffer creation (`buffer`/`buffer_zeros`/`buffer_from_binary`), shape/dtype/size/read/read_list contracts, and edge cases (empty/small shapes, dtype variants supported by ExCubecl); verify with `mix test test/dala/gpu/compute/buffer_test.exs --seed 0`.
- [x] 2.2 Add `test/dala/gpu/compute/kernel_test.exs` and `test/dala/gpu/compute/pipeline_test.exs` covering kernel registration/lookup/list, pipeline stage construction, and ex_cubecl 0.9 params-map pipeline execution (including empty pipeline / kernel stage) with CPU fallback; verify with `mix test test/dala/gpu/compute/kernel_test.exs test/dala/gpu/compute/pipeline_test.exs --seed 0`.
- [x] 2.3 Add `test/dala/gpu/compute_test.exs` covering `Dala.Gpu.Compute` public API guards/smoke paths (`available?/0`, `device_info/0`, `runtime_info/0`, `select_runtime/1`, add/mul/relu/scale/matmul or equivalent safe kernels) and edge cases (unknown/invalid runtime handling, buffer read/shape helpers); verify with `mix test test/dala/gpu/compute_test.exs --seed 0`.

## 3. ML/GPU integration wrapper coverage

- [x] 3.1 Add `test/dala/ml/gpu/inference_test.exs` covering model config/loading guard behavior, pipeline-build param-map contract (regression for ex_cubecl 0.9), and edge cases (unknown model, empty/invalid frame inputs) without requiring real GPU model weights; verify with `mix test test/dala/ml/gpu/inference_test.exs --seed 0`.
- [x] 3.2 Add `test/dala/media/gpu/processor_test.exs` covering pure/helper and guarded API contracts (filter spec normalization, buffer helper behavior, safe no-hardware paths) plus edge cases (empty filter list/invalid filter args as applicable); verify with `mix test test/dala/media/gpu/processor_test.exs --seed 0`.
- [x] 3.3 Add `test/dala/ml/burn_wrappers_test.exs` (and/or small focused burn training/serving tests) covering `Dala.ML.Burn`/`Burn.Training`/`Burn.Serving` wrapper contracts and edge cases (missing optional modules guarded, option mapping like evaluate/accuracy callbacks, safe function_exported/available? paths); verify with `mix test test/dala/ml --seed 0`.

## 4. Edge-case expansion in existing suites

- [x] 4.1 Expand `test/dala/diff_test.exs` and `test/dala/renderer_test.exs` with edge cases around empty/nil props, unchanged trees, nested list reconciliation, and binary-encode stability where relevant; verify with `mix test test/dala/diff_test.exs test/dala/renderer_test.exs --seed 0`.
- [x] 4.2 Expand at least two existing UI/runtime suites (e.g. `test/dala/ui/style_test.exs`, `test/dala/ui/widgets_test.exs`, `test/dala/socket_test.exs`, or `test/dala/theme/theme_test.exs`) with boundary/invalid-input edge cases found during implementation; verify with the corresponding targeted `mix test ... --seed 0` commands.

## 5. Integration check

- [x] 5.1 Run the full touched test set (all new/modified test files) and then `mix test --seed 0` if the environment supports it; record any environment-limited skips/failures with cause and confirm no regressions in touched areas.
