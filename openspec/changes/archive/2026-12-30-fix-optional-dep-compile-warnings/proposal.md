# Proposal

## Why

Compiling `dala` (e.g. `mix deps.compile dala --force`) emits a large wall of compiler warnings from ML/GPU modules that call optional dependencies (`Nx`, `Axon`, `Polaris`, `ExBurn`, `ExCubecl` and their submodules) which may not be loaded in the compilation context. The noise obscures real warnings and makes compile output untrustworthy.

## What Changes

- Add per-module `@compile {:no_warn_undefined, [...]}` annotations to Dala modules that reference optional ML/GPU dependencies, listing only the optional modules each file actually calls.
- Cover the optional dependency surface behind the affected modules: `Nx`, `Axon`, `Axon.Loop`, `Axon.Losses`, `Axon.Metrics` (if referenced), `Polaris.Optimizers`, `ExBurn`/`ExBurn.*` training/serving/model/tensor/bridge modules, and `ExCubecl`/`ExCubecl.*` (Media, Filter, Transcode, Video, Audio) modules.
- Normalize the existing single-case annotation in `Dala.Ml.Nx` (`@compile {:nowarn_undefined, [:Nx]}`) to include `Axon` as well, since that module calls `Axon.predict/3`.
- No runtime behavior changes, no API changes, no dependency changes.

## Capabilities

### New Capabilities

<!-- None. -->

### Modified Capabilities

<!-- None. Build/compile-hygiene only; no spec-level behavior changes. -->

## Impact

- Affected code (compile-time annotation only): `lib/dala/ml.ex`, `lib/dala/ml/nx.ex`, `lib/dala/ml/inference.ex`, `lib/dala/ml/training.ex`, `lib/dala/ml/pipeline.ex`, `lib/dala/ml/debug.ex`, `lib/dala/ml/emlx.ex`, `lib/dala/ml/dataset.ex`, `lib/dala/ml/preprocess.ex`, `lib/dala/ml/vision.ex`, `lib/dala/ml/text.ex`, `lib/dala/ml/text/vocabulary.ex`, `lib/dala/ml/unstructured.ex`, `lib/dala/ml/unstructured/encoder.ex`, `lib/dala/ml/burn.ex`, `lib/dala/ml/burn/training.ex`, `lib/dala/ml/burn/serving.ex`, `lib/dala/ml/gpu/inference.ex`, `lib/dala/gpu/compute.ex`, `lib/dala/gpu/compute/buffer.ex`, `lib/dala/gpu/compute/kernel.ex`, `lib/dala/gpu/compute/pipeline.ex`, `lib/dala/media/gpu/processor.ex`.
- Affected systems: compile-time warning output only. Optional deps remain optional and runtime-guarded as before.
- Non-goal: suppressing unrelated warnings or hiding undefined calls to non-optional modules.
