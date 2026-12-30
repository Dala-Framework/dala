# Proposal

## Why

Dala already ships strong ML building blocks (datasets, training, modality pipelines, Nx/Axon/ExBurn/CoreML/ONNX integration), but developers must assemble many modules and steps themselves to go from raw data to a usable, saved, and redeployed predictor. This friction makes ML feel like an expert-only subsystem instead of an approachable Dala feature.

## What Changes

- Add a high-level `Dala.ML` workflow facade for the common developer path: raw data in, trained model out, raw input in, prediction out.
- Add one-call training helpers for tabular records, text, and image datasets that apply sensible defaults for splitting, preprocessing, model preset selection, training, and evaluation while still allowing overrides.
- Introduce a portable `%Dala.ML.Model{}` bundle that carries the trained backend model together with everything needed for inference: modality, task, labels/classes, preprocessing state, backend metadata, and training summary.
- Make `Dala.ML.predict/2` and `Dala.ML.predict_batch/2` accept `%Dala.ML.Model{}` and raw modality-native inputs (record maps, text strings, image sources) using the exact preprocessing fitted during training, returning decoded labels/confidences or regression values.
- Add `Dala.ML.evaluate/2`, `Dala.ML.save/2`, `Dala.ML.load/1`, `Dala.ML.info/1`, and `Dala.ML.release/1` so developers can evaluate on raw labeled data, persist/reload a complete model, inspect its summary, and free native resources.
- Add uniform model handles for inference across backends: Axon models, ExBurn models, CoreML models, and ONNX models can be wrapped in `%Dala.ML.Model{}` and predicted through the same API, with uniform error tuples instead of exceptions.
- Preserve existing APIs and dispatch behavior (`Dala.ML.predict/2` legacy forms, `Dala.ML.Training`, modality pipelines, `Dala.ML.Model` cache helpers). No breaking changes.

## Capabilities

### New Capabilities

- `ml-developer-api`: High-level raw-data training, evaluation, prediction, and portable model bundle lifecycle for tabular, text, and vision ML workflows.
- `ml-inference`: Unified model handles and prediction behavior across Axon, ExBurn, CoreML, and ONNX backends, including batch inference, normalized errors, and resource release.

### Modified Capabilities

<!-- None. Existing training, dataset, vision, text, and unstructured specs remain valid; this change adds a higher-level developer layer on top. -->

## Impact

- Public API: `Dala.ML` gains `fit/2`, `fit_tabular/2`, `fit_text/2`, `fit_vision/2`, `evaluate/2`, `predict/3`, `predict_batch/3`, `save/2`, `load/1`, `info/1`, and `release/1`; `Dala.ML.Model` becomes the portable model handle while keeping its existing cache/download functions.
- Modules: changes in `lib/dala/ml.ex`, `lib/dala/ml/model.ex`, plus supporting inference/preprocessing helpers under `lib/dala/ml/`; small inference-parity additions to `Dala.ML.Unstructured.Encoder`, `Dala.ML.Text`, and `Dala.ML.Vision`.
- Preserved compatibility: existing `Dala.ML.Training`, dataset, modality pipeline, `Dala.ML.predict/2` legacy dispatch, and `Dala.ML.Model` cache behavior remain intact.
- Documentation: `guides/ios_ml_support.md` and `guides/ml_training.md` gain a quick-start path for the high-level API; module docs and ExDoc group entries updated.
- Tests: new coverage for raw-data fit/predict/evaluate round-trips, artifact save/load, input validation, missing optional dependencies, and backend model handles.
