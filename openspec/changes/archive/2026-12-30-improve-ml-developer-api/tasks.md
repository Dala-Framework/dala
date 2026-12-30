# Tasks

## 1. Model handle and artifact persistence

- [x] 1.1 Add the `%Dala.ML.Model{}` struct with model handle fields, unique-id helper, and existing cache/download functions preserved; verify `mix test test/dala/ml/model_test.exs` still passes and add a struct construction test.
- [x] 1.2 Implement `Dala.ML.Model.save/2` and `load/1` using the versioned `DMLM` header, SHA-256 checksum, compressed term payload, temporary-file rename, safe decode, and model/version validation; verify tests cover round-trip, missing file, corrupt payload, unsupported format version, and non-trained handles.
- [x] 1.3 Implement `Dala.ML.Model.info/1` returning the model summary map and error tuples for non-model values; verify tests cover model fields, metadata, preprocessing summary, and invalid input.
- [x] 1.4 Add `Dala.ML.save/2`, `Dala.ML.load/1`, and `Dala.ML.info/1` delegates, and document the artifact format/trusted-file limitation in `Dala.ML.Model` moduledoc; verify delegate tests pass and `mix compile --warnings-as-errors` succeeds.

## 2. Preprocessing parity for raw-input inference

- [ ] 2.1 Add `Dala.ML.Unstructured.Encoder.transform_features/2` by sharing the feature-row encoding path with `transform/2`; verify tests cover feature-only encoding without a target, missing-value imputation, unseen categories, and missing `:drop`/`:error` failures.
- [x] 2.2 Extend `Dala.ML.Text` dataset metadata to persist full sequence encoding options and accept an explicit `:classes`/`:label_to_index` override when building validation or prediction data; verify tests cover encoding metadata, shared class ordering, unknown-label errors, and unchanged existing call shapes.
- [x] 2.3 Extract/reuse deterministic vision pair resolution from class-folder discovery and include `:image_shape`/preprocessing metadata needed for inference in `Vision` datasets; verify tests cover sorted class folders, pair ordering, metadata contents, and unchanged `from_directory/2` behavior.
- [x] 2.4 Update the moduledocs of `Dala.ML.Unstructured.Encoder`, `Dala.ML.Text`, and `Dala.ML.Vision` for the new inference-parity helpers; verify documented helpers have matching tests.

## 3. Unified inference handles

- [x] 3.1 Implement `Dala.ML.Inference` with backend availability checks, handle constructors for Axon/ExBurn/CoreML/ONNX, input conversion, output normalization, and normalized error tuples; verify input/output normalization helpers with unit tests and unavailable-backend error tests.
- [x] 3.2 Add `Dala.ML.Model.from_axon/2`, `from_exburn/2`, `load_coreml/2`, and `load_onnx/2` constructors delegating to `Inference`; verify tests cover Axon handle creation, invalid model values, missing files, and unavailable backend/platform errors.
- [x] 3.3 Implement unified prediction dispatch for `%Dala.ML.Model{}` backend handles and legacy values in `Dala.ML.Inference`, then route `Dala.ML.predict/2,3` through it; verify existing `Dala.ML.predict/2` tests still pass and add Axon handle, legacy dispatch, and invalid-input tests.
- [x] 3.4 Implement `Dala.ML.predict_batch/3` for trained models and backend handles with ordered results and indexed failure errors; verify tests cover success order, empty list, and a failing item.
- [x] 3.5 Implement resource-aware `Dala.ML.Model.info/1` details and `Dala.ML.release/1` in `Inference` for CoreML unload, ONNX session destroy, and pure-BEAM no-ops; verify tests cover pure-BEAM `:ok`, invalid-value errors, and unavailable/native cleanup error paths.
- [x] 3.6 Update `Dala.ML` and `Dala.ML.Model` docs for backend handles, inference batch behavior, and resource release; verify `mix compile --warnings-as-errors` succeeds.

## 4. High-level tabular workflow

- [x] 4.1 Implement `Dala.ML.Pipeline.fit_tabular/2` with map/tagged-source resolution, `Unstructured.prepare/2`, model preset selection, `Training.train/3` integration, options/model options, and `%Model{}` construction; verify tests cover classification, regression, CSV source, progress callback, overrides, missing target, and empty input errors.
- [x] 4.2 Implement raw tabular prediction/prediction-batch using `Encoder.transform_features/2`, logits softmax/label decoding, regression value decoding, and stored preprocessing; verify tests cover feature maps without target, unseen categories, missing imputation, regression output, batch order, and invalid input errors.
- [x] 4.3 Implement `Dala.ML.evaluate/2` for raw labeled tabular data with accuracy/regression metric calculation and requested/unsupported metric handling; verify tests cover accuracy, MSE/MAE aliases, unsupported metrics, and malformed evaluation data.
- [x] 4.4 Verify tabular model save/load round-trips preserve info and predictions, and add a tabular high-level quick start to `guides/ml_training.md`; verify the documented snippet has a matching test or executable check.

## 5. High-level text workflow

- [x] 5.1 Implement `Dala.ML.Pipeline.fit_text/2` with pairs/CSV/JSONL resolution, deterministic split before vocabulary fitting, shared vocabulary/classes/encoding options for train and validation, text model preset, training, and `%Model{}` construction; verify tests cover pairs and file sources, split/seed behavior, overrides, malformed pairs, and empty data errors.
- [x] 5.2 Implement raw text prediction/prediction-batch using stored vocabulary and full sequence settings; verify tests cover short/long text padding/truncation parity, decoded label/confidence output, batch order, and invalid text/input errors.
- [x] 5.3 Implement raw labeled text evaluation with stored preprocessing and accuracy/metrics; verify tests cover accuracy, requested/unsupported metrics, and malformed data errors.
- [x] 5.4 Verify text model save/load round-trips preserve vocabulary/classes/settings and predictions, and add a text high-level quick start to `guides/ml_training.md`; verify the documented snippet has a matching test or executable check.

## 6. High-level vision workflow

- [x] 6.1 Implement `Dala.ML.Pipeline.fit_vision/2` with class-folder/pair resolution, deterministic split before preprocessing, consistent classes across splits, augmentation disabled on validation, CNN preset, training, and `%Model{}` construction; verify tests cover directory and pair sources, class ordering, overrides, missing/empty directories, and model options.
- [x] 6.2 Implement raw vision prediction/prediction-batch using stored size/normalization/channels without augmentations and call-time decoder options; verify tests cover tensor and PPM sources, preprocessing parity, custom decoder at prediction time, batch order, and invalid source errors.
- [x] 6.3 Implement raw labeled vision evaluation with stored preprocessing and accuracy/metrics; verify tests cover accuracy, requested/unsupported metrics, and malformed image/label data errors.
- [x] 6.4 Verify vision model save/load round-trips preserve preprocessing/classes and predictions, and add a vision high-level quick start to `guides/ml_training.md`; verify the documented snippet has a matching test or executable check.

## 7. Unified facade and cross-modal behavior

- [x] 7.1 Implement `Dala.ML.fit/2` modality detection and dispatch for tabular sources, text pairs, vision directories, and explicit `:modality`, with clear errors for ambiguous inputs; verify tests cover each modality path and ambiguity/error cases.
- [x] 7.2 Wire all trained/backend prediction, batch prediction, evaluation, and option pass-through through `Dala.ML`; verify cross-modal integration tests cover `%Model{}` handles, vision decoder options, empty batches, and legacy compatibility.
- [x] 7.3 Update `guides/ios_ml_support.md`, `guides/ml_training.md`, module docs, and the ExDoc ML group in `mix.exs` with the unified API and backend-handle examples; verify documentation snippets against executable tests/checks and `mix compile --warnings-as-errors`.
- [x] 7.4 Add tests for unavailable dependency/backend branches used by fit and handles (CoreML on non-iOS, ONNX unavailable, ExBurn unavailable, and the shared dependency-check helper); verify error tuples are descriptive and no calls raise.

## 8. Verification

- [x] 8.1 Run `mix format` and verify `mix format --check-formatted` passes for all changed files.
- [x] 8.2 Run `mix credo --strict` and resolve all issues introduced by this change.
- [x] 8.3 Run `mix test test/dala/ml test/dala/ml_test.exs` and verify all new and existing ML tests pass; run `openspec validate improve-ml-developer-api --strict` and verify the change validates without warnings.

## Workflow follow-up

- Archive the change after implementation is reviewed and all tasks are complete.
