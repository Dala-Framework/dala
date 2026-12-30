# Tasks

## 1. ML core modules (Nx/Axon/Polaris optional deps)

- [x] 1.1 Add `@compile {:no_warn_undefined, [...]}` to `lib/dala/ml.ex` (`Nx`), `lib/dala/ml/nx.ex` (`Nx, Axon`, normalizing the existing attribute), `lib/dala/ml/emlx.ex` (`Nx`), `lib/dala/ml/dataset.ex` (`Nx`), and `lib/dala/ml/preprocess.ex` (`Nx`); verify each file compiles and lists only the optional modules it references.
- [x] 1.2 Add `@compile {:no_warn_undefined, [...]}` to `lib/dala/ml/inference.ex` (`Axon, Nx`), `lib/dala/ml/training.ex` (`Axon, Axon.Loop, Axon.Losses, Polaris.Optimizers, Nx`), `lib/dala/ml/pipeline.ex` (`Axon, Nx`), and `lib/dala/ml/debug.ex` (`Axon, Nx`); verify each file compiles and no non-optional modules are suppressed.
- [x] 1.3 Add `@compile {:no_warn_undefined, [...]}` to `lib/dala/ml/vision.ex` (`Axon, Nx`), `lib/dala/ml/text.ex` (`Axon, Nx`), `lib/dala/ml/text/vocabulary.ex` (`Nx`), `lib/dala/ml/unstructured.ex` (`Axon`), and `lib/dala/ml/unstructured/encoder.ex` (`Nx`); verify each file compiles and the annotation is placed near the top of the module.

## 2. Burn and GPU/Media optional-dep modules

- [x] 2.1 Add `@compile {:no_warn_undefined, [...]}` to `lib/dala/ml/burn.ex` covering the referenced ExBurn/Nx.Defn modules (`ExBurn, ExBurn.BurnBridge, ExBurn.CubeclBridge, ExBurn.Defn.Compiler, ExBurn.Error, ExBurn.Model, ExBurn.NifHelper, ExBurn.Serving, ExBurn.Tensor, ExBurn.Training, Nx.Defn`); verify the module compiles with no undefined-module warnings for those optional deps.
- [x] 2.2 Add `@compile {:no_warn_undefined, [...]}` to `lib/dala/ml/burn/training.ex` (ExBurn training callback modules referenced) and `lib/dala/ml/burn/serving.ex` (`ExBurn.Serving`); verify both files compile and only referenced optional modules are listed.
- [x] 2.3 Add `@compile {:no_warn_undefined, [...]}` to `lib/dala/ml/gpu/inference.ex` (`ExCubecl, Nx`), `lib/dala/gpu/compute.ex` (`ExCubecl, Nx`), `lib/dala/gpu/compute/buffer.ex` (`ExCubecl`), `lib/dala/gpu/compute/kernel.ex` (`ExCubecl`), `lib/dala/gpu/compute/pipeline.ex` (`ExCubecl`), and `lib/dala/media/gpu/processor.ex` (`ExCubecl, ExCubecl.Audio, ExCubecl.Filter, ExCubecl.Media, ExCubecl.Transcode, ExCubecl.Video`); verify each file compiles and only referenced optional modules are listed.

## 3. Verification

- [x] 3.1 Run `mix compile --force` (or `mix deps.compile dala --force` in the reported context) and confirm the reported undefined-module warnings for Nx/Axon/Polaris/ExBurn/ExCubecl are gone; if `cannot infer signatures from :complex/:ex_burn/:nx` persists, record the exact remaining warning and handle it with a targeted follow-up.
- [x] 3.2 Run `mix test` for affected areas (at minimum the modules/tests that compile these ML/GPU modules) and confirm no regressions from the annotation-only change.
