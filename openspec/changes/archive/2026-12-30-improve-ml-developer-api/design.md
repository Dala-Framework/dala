# Design

## Context

See `proposal.md` for motivation and the two delta specs for observable behavior.

Current constraints that shape the implementation:

- `Dala.ML` is a facade over optional dependencies (`nx`, `axon`, `polaris`, `ex_burn`, `emlx`), so all new APIs must load without them and return errors when a needed dependency is absent.
- `Dala.ML.Training.train/3` already returns a useful `%{backend, model, history, metrics}` result for Axon and ExBurn models. `Dala.ML.Unstructured.prepare/2` already fits a tabular encoder and splits datasets; `Dala.ML.Text` and `Dala.ML.Vision` already build modality datasets and model presets.
- Inference preprocessing is not fully reusable today: `Unstructured.Encoder.transform/2` requires a target column; `Text` dataset metadata does not persist all padding/truncation settings; `Vision` metadata covers resize/normalization/channels but a custom decoder function cannot be serialized.
- Native inference wrappers have inconsistent contracts: Axon/ExBurn return tensors, CoreML returns JSON, ONNX consumes and produces raw f32 binaries, and unavailable backends may return `:not_supported` or raise.
- Existing tests depend on current `Dala.ML.predict/2` legacy dispatch and on `Dala.ML.Model` cache/download functions.

## Goals / Non-Goals

**Goals:**

- One high-level path from raw data to a trained, inspectable, saveable `%Dala.ML.Model{}` for tabular, text, and vision tasks.
- Predict/evaluate from raw modality-native inputs using exactly the preprocessing fitted during training.
- One uniform inference surface for Axon, ExBurn, CoreML, and ONNX model handles, with errors over exceptions.
- Preserve all existing APIs, module names, and legacy `Dala.ML.predict/2` behavior.
- No new external dependencies; use Jason for CoreML JSON decoding and existing Nx/Axon/ExBurn/native wrappers.

**Non-Goals:**

- AutoML/hyperparameter search, neural architecture search, or automatic model selection beyond sensible presets.
- Training new native CoreML/ONNX models from Elixir; these remain inference backends.
- Implementing the ONNX Runtime NIF or changing native libraries.
- Streaming/incremental training, quantization, model pruning, export to ONNX/CoreML, or a serving supervision tree.
- Guaranteeing portable model artifacts across incompatible dependency major versions.

## Decisions

### 1. One model handle: `%Dala.ML.Model{}`

Extend the existing `Dala.ML.Model` module with a struct instead of introducing a second model type. Existing cache/download functions remain untouched.

Fields:

- `id` — unique string identifier for the handle/artifact.
- `format_version` — payload schema version (`1` for trained bundles).
- `kind` — `:trained` (high-level pipeline output) or `:backend` (raw inference handle).
- `modality` — `:tabular | :text | :vision | nil`.
- `task` — `:classification | :regression | nil`.
- `backend` — `:axon | :exburn | :coreml | :onnx`.
- `model` — backend payload: `{axon_graph, params_or_model_state}`, `%ExBurn.Model{}`, or `nil` for native handles whose resource lives in `resource`.
- `preprocessing` — modality-specific fitted state (see below).
- `classes` — ordered class labels for classification, `nil` for regression/untagged backends.
- `resource` — `%{type: :coreml, identifier: id}` or `%{type: :onnx, session_id: id}` for native handles; `nil` otherwise.
- `metadata` — user/modality metadata (input shape, feature columns, source info, options needed for decoding such as `image_shape`).
- `training` — `%{history: [...], metrics: %{...}}` for trained models; empty for raw handles.

Alternative considered: define a new `Dala.ML.TrainedModel` module and keep `Dala.ML.Model` cache-only. Rejected because callers would need two terms for prediction/persistence, and the existing module is already the natural home for model lifecycle operations.

### 2. Add dedicated orchestration modules

Keep `lib/dala/ml.ex` as a thin public facade that delegates to:

- `Dala.ML.Pipeline` (new) — modality detection, data resolution, splitting, fitted preprocessing, preset/model construction, raw-input prediction/evaluation, and result decoding.
- `Dala.ML.Inference` (new) — backend handle creation, input conversion, prediction dispatch, output normalization, legacy dispatch, metadata inspection, and release.
- `Dala.ML.Model` (extended) — struct definition, `info/1`, `save/2`, `load/1`, and constructor helpers that delegate to `Inference`.

This keeps `Dala.ML` readable and lets each concern be tested directly. The public contract remains on `Dala.ML` and `Dala.ML.Model`.

### 3. High-level training orchestration

Public entry points:

- `Dala.ML.fit(data, opts \\ [])`
- `Dala.ML.fit_tabular(source, opts \\ [])`
- `Dala.ML.fit_text(source, opts \\ [])`
- `Dala.ML.fit_vision(source, opts \\ [])`

All return `{:ok, %Dala.ML.Model{}}` or `{:error, reason}`. Each `fit_*` function calls `Dala.ML.setup/0` (unless `setup: false`) and returns `{:error, reason}` if Nx is unavailable. It then resolves raw input to records/pairs, resolves a train/validation split, fits preprocessing on training data only, builds the model preset, and calls `Dala.ML.Training.train/3` with the existing defaults and overrides.

Modality behavior:

- **Tabular** (`fit_tabular/2`)
  - Source is a list of maps or `{:csv | :json | :jsonl, path_or_contents}` resolved via `Dala.ML.Unstructured.from_*`.
  - Calls `Dala.ML.Unstructured.prepare/2` with target, split, task, missing, scaling, encoding, ignore, and type options.
  - Preset: `Unstructured.classifier_model/1` or `regression_model/1` using `prepared.metadata.num_features`/classes and pass-through `model_options` (`hidden_units`, etc.), unless `:model` is supplied.
  - Stores `preprocessing: %{encoder: prepared.encoder, feature_columns: ..., target: ...}`, `classes`, and split counts/metadata.
  - Training uses `prepared.train` with `validation_data: prepared.validation`, `task: prepared.metadata.task`, and user training options. `prepared.test` is retained in metadata for callers but not automatically evaluated.

- **Text** (`fit_text/2`)
  - Source is a list of `{text, label}` pairs or `{:csv | :jsonl, path_or_contents}` resolved via `Dala.ML.Text.from_*` helpers.
  - Split labeled pairs deterministically before vocabulary construction (reusing `Dataset.shuffled_indices/2` or a small shared split helper) so vocabulary and class mapping are derived only from training data.
  - Build vocabulary from training texts with vocabulary options (`mode`, `lower`, `punctuation`, `max_frequency`/`min_frequency`, `max_vocab_size`, `specials`), then encode train and validation splits with the same vocabulary and encoding settings (`max_length`, `padding_side`, `truncation_side`, `pad_id`, `unk_id`).
  - Extend `Text.from_pairs/from_csv/from_jsonl` with an optional `:classes` (or `:label_to_index`) option so validation/test encoding uses the training label set and unknown labels produce a clear error instead of silently reordering classes. Existing call shapes keep their current behavior.
  - Preset: `Text.classifier_model/1` with vocab size, class count, max length, and `model_options` (`embedding_dim`, `pooling`, `hidden_units`, `dropout`).
  - Stores `preprocessing: %{vocab: vocab, max_length: ..., padding_side: ..., truncation_side: ..., pad_id: ..., unk_id: ...}`.

- **Vision** (`fit_vision/2`)
  - Source is a class-folder directory or a list of `{source, label}` pairs. Resolve class-folder files to pairs with sorted class order (reuse/extract the existing deterministic class-folder logic from `Vision`), split pairs deterministically, then build train/validation datasets with `Vision.from_pairs/2`.
  - Pass the same `:classes` list to both splits and disable augmentation (`augment: false`) for validation/test splits; training uses caller augmentation options. This avoids leaking validation images into augmented training-style views while keeping existing `Vision.from_directory/2` behavior unchanged.
  - Preset: `Vision.cnn_classifier/1` with input shape from the built dataset (`size`/channels), class count, and `model_options` (`filters`, `hidden_units`, `dropout`).
  - Stores `preprocessing: %{size: ..., normalization: ..., channels: ...}`, and metadata including `image_shape` when raw binary decoding is configured. Function options such as `decoder` are not stored in the bundle.

- **Unified `fit/2`** selects modality from `:modality` when present, else by shape: list of maps or tagged CSV/JSON/JSONL source → `:tabular`; list of `{text, label}` pairs → `:text`; directory path → `:vision`. Ambiguous binary strings or pair lists with `modality: :vision` not set require an explicit modality or `fit_*` call; otherwise return an error. Tagged text `{:csv | :jsonl, ...}` with a string source can also be passed via `modality: :text`.

Backend selection:

- Default training uses Axon via `Dala.ML.Training.train/3`.
- `:backend` option supports `:axon` (default) and `:exburn`; `:exburn` compiles the Axon preset with `Dala.ML.Burn.compile/2` (or uses an explicitly provided `%ExBurn.Model{}` in `:model`) and returns an error if ExBurn is unavailable.
- Training result metadata (`history`, `metrics`, `backend`) is stored on the model; model preset options are separated from training options using `:model` / `:model_options`.

### 4. Inference preprocessing parity

- **Tabular**: add `Dala.ML.Unstructured.Encoder.transform_features/2` returning `{:ok, Nx.Tensor.t()}` shape `{n, num_features}` f32 by applying the fitted feature plans without asking for or encoding a target. Refactor existing feature-row encoding so `transform/2` and `transform_features/2` share one path. Missing values use stored imputation; unknown categories use the existing deterministic unknown/zero-vector policy; `:drop`/`:error` on missing prediction inputs returns an error.
- **Text**: store all encoding options in dataset metadata and pipeline preprocessing; prediction calls `Text.encode_batch/3` with those exact options, then runs the backend and decodes logits.
- **Vision**: prediction calls `Vision.decode/2` with stored `:image_shape` plus any caller-supplied `:decoder`, then `Vision.preprocess/2` with stored `:size`, `:normalization`, and `:channels` (no augmentation), adds a batch dimension, and runs the backend.

Result decoding (in `Pipeline`):

- Classification outputs logits of shape `{classes}` or `{batch, classes}`; apply numerically stable softmax (`exp(x - max)` normalized) over the class axis and map indices to ordered `classes` labels.
- Single prediction returns `{:ok, %{label: label, confidence: probability, scores: %{label => probability}}}`; regression returns `{:ok, %{value: number}}`.
- `predict_batch/2` folds `predict/2` in input order for trained models and backend handles, returning `{:ok, list}` or `{:error, reason}` with the failing item/index included. Empty list returns `{:ok, []}`.

### 5. Raw-data evaluation

`Dala.ML.evaluate(model, data, opts \\ [])` accepts the same labeled source formats as the matching `fit_*` call, applies stored preprocessing to build input tensors and target labels, runs the backend, and computes requested metrics in the facade rather than relying on differing Axon/ExBurn metric APIs.

- Classification defaults to `[:accuracy]`; regression defaults to `[:mean_squared_error]`.
- Supported aliases: `:mse`/`:mean_squared_error`, `:mae`/`:mean_absolute_error`; classification `:accuracy`. Unsupported metrics return `{:error, reason}`.
- Metrics are returned as `{:ok, %{metric_name => number}}`; input/target errors return `{:error, reason}`.

### 6. Backend model handles and uniform prediction

`Dala.ML.Model` constructors (all return `{:ok, %Model{kind: :backend}}` or `{:error, reason}`):

- `from_axon(source, opts \\ [])` — accepts `{graph, params_or_model_state}`, a bare Axon graph (empty params or `:params` option), or an `Axon.ModelState` plus `:graph` option. Requires Axon loaded.
- `from_exburn(model, opts \\ [])` — wraps `%ExBurn.Model{}`. Requires ExBurn loaded.
- `load_coreml(path, opts \\ [])` — requires iOS and CoreML native exports. Optionally compiles via `Model.compile/1` when `compile: true`, generates a unique identifier (or uses `:id`), calls `CoreML.load_model/2`, and stores `%{type: :coreml, identifier: id}`. Non-iOS/unavailable returns an error tuple rather than `:not_supported`.
- `load_onnx(source, opts \\ [])` — `source` is a file path or `{:binary, binary}`; uses `ONNX.load_model_from_file/1` or `ONNX.create_session/1`, stores `%{type: :onnx, session_id: id}` and optional `:output_shape`. Unavailable returns an error tuple.

Prediction through `Dala.ML.Inference`:

- Trained models: encode raw input using `Pipeline`, run the stored backend (`Axon.predict` via `{graph, params}` or `Dala.ML.Burn.predict`), and decode output.
- Axon handle: accept Nx tensor or nested list; convert non-tensor via `Nx.tensor/1`; call `Axon.predict(graph, params, tensor)`; return `{:ok, output_tensor}`.
- ExBurn handle: accept Nx tensor or nested list; call `Dala.ML.Burn.predict/2`; return `{:ok, output_tensor}`.
- CoreML handle: accept map; call `CoreML.predict(identifier, map)`; decode JSON binary with `Jason.decode/1` (pass through if already a map); return `{:ok, decoded}`.
- ONNX handle: accept Nx tensor, nested list, or raw f32 binary; convert numeric input to f32 binary (`Nx.as_type(:f32) |> Nx.to_binary` or `Nx.tensor |> Nx.to_binary`); call `ONNX.run(session_id, binary)`; if Nx is available, convert output to `Nx.from_binary(:f32)` and reshape when `:output_shape` was provided; otherwise return raw binary.
- Normalize `:not_supported`, native errors, missing dependencies, and invalid input shapes into `{:error, reason}`; protect native/dependency calls with rescue where appropriate.
- `info/1` returns `{:ok, map}` with `id`, `kind`, `backend`, `modality`, `task`, `classes`, preprocessing summary, metadata, training summary, and resource info (`identifier`/`session_id` plus a best-effort `live_resource` flag). Non-model input returns `{:error, reason}`.
- `release/1` calls `CoreML.unload_model/1` or `ONNX.destroy_session/1` for native handles, returns `:ok` for trained/Axon/ExBurn handles, and returns `{:error, reason}` for invalid values or native cleanup failures.

Backward compatibility in `Dala.ML.predict/2` (delegating to `Inference`):

- Add `%Model{}` clause first.
- Preserve legacy clauses: binary identifier on iOS → CoreML; integer → ONNX; `{graph, params}` tuple → Axon inference via `Dala.Ml.Nx.inference/3`; `%ExBurn.Model{}` → Burn predict; unsupported → existing `{:error, "Unsupported model type: ..."}` shape.
- `Dala.ML.predict/3` adds opts for trained raw-input prediction (e.g. vision `:decoder`, `:image_shape`) while `predict/2` remains available for every legacy call.

### 7. Portable model persistence

`Dala.ML.Model.save(model, path)` and `load(path)` (delegated by `Dala.ML.save/2`, `Dala.ML.load/1`):

- Only trained `%Model{kind: :trained}` bundles are serializable; backend handles return `{:error, reason}` (native assets are loaded from their files).
- File format: header followed by compressed Erlang term payload:
  - magic `"DMLM"`
  - 16-bit format version (`1`)
  - 32-byte SHA-256 checksum of payload
  - 64-bit payload size
  - payload = `:erlang.term_to_binary(%Model{}, [:compressed])`
- Save writes to a temporary sibling file then renames to the target path to avoid partial files; creates parent directories.
- Load validates magic, version, size, checksum, and decodes with `:erlang.binary_to_term(payload, [:safe])` in a rescue block; verifies the result is a `%Dala.ML.Model{}` with a supported `format_version`. Any failure returns `{:error, reason}` without partial state.
- Model artifacts are trusted application artifacts; checksum/version/safe decoding guard against corruption and accidental format mismatches, not adversarial code execution inside a valid serialized term. Document this limitation in module docs.

### 8. Documentation and examples

- Update `guides/ios_ml_support.md` and `guides/ml_training.md` with a concise quick start (`fit_tabular`/`fit_text`/`fit_vision` → `predict` → `save`/`load`) and backend handle examples.
- Update `Dala.ML`, `Dala.ML.Model`, `Dala.ML.Training`, `Dala.ML.Unstructured.Encoder`, `Dala.ML.Text`, and `Dala.ML.Vision` moduledocs; add new modules to the ExDoc ML group in `mix.exs`.

## Risks / Trade-offs

- **[Serialized Erlang term artifacts are runtime/version sensitive]** → Include format magic, version, checksum, and safe decode; return clear unsupported-version/dependency errors; document that artifacts require compatible Dala/dependency versions and are trusted files.
- **[Custom image decoders are functions not portable in bundles]** → Persist only declarative preprocessing (`size`, `normalization`, `channels`, `image_shape`); `predict/evaluate` accept a `:decoder` option at call time; document that saved vision models using custom decoders need the decoder supplied again.
- **[ONNX Runtime remains a placeholder/limited backend]** → Keep session handling behind `Dala.ML.ONNX`; report availability errors; default ONNX output conversion is a 1-D f32 tensor unless `:output_shape` is supplied.
- **[CoreML/ONNX differ in error styles (`:not_supported`, raw maps/binary)]** → Normalize in `Inference`; explicit tests for unavailable platforms and invalid inputs.
- **[Optional dependencies missing in host/CI]** → Gate all dependency calls with `Code.ensure_loaded?`/native export checks and test error paths without requiring EMLX/ExBurn/CoreML/ONNX hardware.
- **[High-level vision/text splitting changes preprocessing vs existing pipelines]** → Keep existing `Text`/`Vision` behavior intact; only high-level pipeline splits before fitting, and tests assert deterministic splits and preprocessing parity.
- **[Model handles hold native resources without automatic GC]** → Expose `release/1`; document that CoreML/ONNX callers should release when done; tests verify cleanup calls through the wrappers.

## Migration Plan

Additive change only. Existing APIs, module names, and tests remain valid. Deploy by adding the new modules/functions and tests, then updating docs and ExDoc groups. Rollback is removing the new facade/model functions and modules; no existing data or configuration migration is required. Saved `%Dala.ML.Model{}` artifacts are new and versioned, so older runtimes simply do not read them.
