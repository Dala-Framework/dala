# Design

## Context

See `proposal.md` (Why). The existing ML layer (`lib/dala/ml/`) is a set of wrappers around optional dependencies (`nx`, `axon`, `ex_burn`, `polaris`, `emlx`, `scholar`, `ex_cubecl`) guarded at runtime. Current state that shapes this design:

- `Dala.ML.Training.fine_tune/4` calls `Axon.Loop.trainer/4` and passes `progress_callback:` to `Axon.Loop.run/4`. Axon 0.9 does not recognize that option and forwards leftover options as JIT options; epoch events must be attached with `Axon.Loop.handle_event/4` (`:epoch_completed`).
- `Dala.ML.Training.evaluate/4` reads `:metrics` but ignores it, always attaching `Axon.Loop.metric(:accuracy)`.
- `Dala.ML.Burn.compile/2` only matches `%Axon.ModelState{}` even though `ExBurn.Model.compile/2` also accepts `%Axon{}` and the module docs pass an Axon graph.
- `Dala.ML.Preprocess` moduledoc claims image, text, and audio preprocessing but only provides image/audio tensor helpers; `load_image/1` cannot decode real image files and falls back to flat `u8` bytes.
- Axon training loops consume `{inputs, targets}` tensors (or enumerables of batches); ExBurn's `fit/3` consumes a dense `{inputs, targets}` tensor tuple. `ExBurn.Dataset` offers split/loader/normalize/one_hot only for dense in-memory tensors.

## Goals / Non-Goals

**Goals:**

- One dataset value shared by all modalities and both training backends, with a lossless conversion to the legacy `{inputs, targets}` tuple.
- Shared, deterministic data operations (split, shuffle, batch, normalization, one-hot) used by vision, text, and unstructured pipelines.
- Modality pipelines that produce integer class labels (classification) or float targets (regression) plus metadata (class names, vocabulary, fitted encoders) that survives splitting so validation/test data is transformed with training-fit parameters only.
- Training results normalized across Axon and ExBurn, with working epoch callbacks, metric selection, and checkpointing.
- Pure Elixir data handling; no new runtime dependencies, no native code, deterministic under seeds.

**Non-Goals:**

- Pretrained weights, model zoo downloads, or tokenizer models trained with external corpora.
- JPEG/PNG decoding (pluggable decoder callback; built-in support only for pre-decoded tensors, PPM P3/P6, and raw pixel binaries with explicit shape).
- Distributed training, mixed-precision training loops, or changes to ExBurn/Axon internals.
- Changing existing public `Dala.ML.Training.fine_tune/4`, `evaluate/4`, `save_params/2`, `load_params/1` call contracts.

## Decisions

### 1) `Dala.ML.Dataset` is the shared data currency

- New struct `%Dala.ML.Dataset{inputs: Nx.Tensor.t(), targets: Nx.Tensor.t(), metadata: map()}` in `lib/dala/ml/dataset.ex`.
- Constructors: `new(inputs, targets, metadata \\ %{})`, `from_samples(list, opts \\ [])` (stacks `{input, target}` pairs), `from_tuple/1`, `to_tuple/1`.
- Operations: `stats/1` (`num_samples`, `input_shape`, `target_shape`, input/target types), `split/2` (accepts `val_split:`, `test_split:`, `shuffle:`, `seed:`; returns `{train, val, test}` with `nil` for zero-size splits or a map/tuple avoiding empty tensors — implement as `%{train: ds, validation: ds | nil, test: ds | nil}` to keep call sites explicit), `shuffle/2`, `batch/3` (`Stream` of `{inputs, targets}` tuples with `batch_size:`, `shuffle:`, `drop_last:`, `seed:`), `normalize/2` (returns `{normalized_dataset, stats}`), `normalize_with_stats/3`, `one_hot/2`, `map_inputs/2`, `map_targets/2`.
- Splitting shuffles indices with a seeded Fisher–Yates pass implemented with `:rand.uniform_s/2` local state, avoiding global `:rand` state mutation so concurrent tests and training calls stay deterministic. Same rule for shuffle/batch and augmentation.
- Existing backend APIs keep taking `{inputs, targets}`; the training facade converts a `%Dala.ML.Dataset{}` with `to_tuple/1` at the boundary. Metadata is preserved on modality-specific splits so encoders can transform validation/test sets without refitting.
- *Alternatives*: keep plain tuples everywhere — rejected because metadata (class names, vocabulary, normalization stats) has no home and every modality would reinvent splitting. Add `Enumerable` for Dataset — useful later, unnecessary now since batching returns a stream.

### 2) Unified training facade and fixes in `Dala.ML.Training`

- Add `train(model, data, opts \\ [])` returning `{:ok, result}` / `{:error, reason}` where `result = %{backend: :axon | :exburn, model: trained_model, history: [%{epoch: pos_integer(), loss: float(), ...}], metrics: %{...}}`.
- Dispatch:
  - `%ExBurn.Model{}` → `Dala.ML.Burn.fit/3` on `to_tuple(data)`, with an appended history callback and a `progress` adapter that invokes the caller's callback with `(epoch, metrics_map)`. Training errors and raised exceptions become `{:error, reason}`.
  - `%Axon{}`, `{axon_graph, params}`, or `%Axon.ModelState{}` → build `Axon.Loop.trainer/4`; pass initial state `%{}` (or `params` via loop `init_state`); attach `:epoch_completed` handler(s); run `Axon.Loop.run/4` with `epochs:` and `log:`. Extract trained parameters from `state.step_state.model_state` and return `{axon_graph, params}` as the model (this tuple already works with `Dala.ML.predict/2` and `Dala.Ml.Nx.inference/3`).
  - Unsupported model structs return `{:error, "Unsupported model type: ..."}`.
- `train/3` options: `:epochs` (default 5), `:batch_size`, `:learning_rate` (default 0.001), `:optimizer` (default `Polaris.Optimizers.adam(learning_rate: lr)`), `:loss` (default `:categorical_cross_entropy`; for classification with integer targets use a sparse cross-entropy adapter over `Axon.Losses.categorical_cross_entropy/3, sparse: true` unless caller passes a custom function), `:validation_data`, `:progress` `(epoch, metrics_map) -> :ok`, `:callbacks` (ExBurn callback list), `:task` (`:classification | :regression | nil`), `:seed`.
- Metric extraction: Axon loop metrics contain Nx tensors keyed by epoch (0-based); convert scalar tensors with `Nx.to_number/1`, present epochs 1-based, and flatten `loss` (and `val_loss` if validation loop attached). For validation, attach `Axon.Loop.validate/3` to the training loop with the requested/accuracy metric rather than running a separate loop, or run a post-epoch evaluator handler; either keeps callback metrics complete. (Prefer `Axon.Loop.validate` with evaluator built from the requested metrics.)
- History collector: use a temporary `Agent` (started with `start_link/1`, stopped in `try/after`) that both Axon handlers and ExBurn callbacks update, mirroring the existing `agent_history_callback` pattern. Avoid process dictionary and leaked agents.
- Fix `fine_tune/4`: same trainer loop, but attach `progress` through `Axon.Loop.handle_event(:epoch_completed, fn state -> progress.(epoch, loss); {:continue, state} end)` and keep returning `{:ok, loop_state}` (current call shape) — callback receives `(epoch, loss)` as documented, preserving existing callers. Accept dataset value in place of `{data, labels}`.
- Fix `evaluate/4`: build `Axon.Loop.evaluator/1`, attach only requested `:metrics` (default `[:accuracy]`) using `Axon.Loop.metric/3`, run with trained params (`{model, params}` or state), and return `{:ok, metrics_map}` with scalar numbers; for `%ExBurn.Model{}` dispatch to `Dala.ML.Burn.evaluate/3` with `track_accuracy` derived from the requested metrics. Keep `{:error, reason}` on failure and support dataset values.
- Checkpoints: `save_checkpoint(path, model, metadata \\ %{})` writes compressed `:erlang.term_to_binary(%{version: 1, backend: ..., model: ..., metadata: metadata})`; `load_checkpoint(path)` reads and validates the map, returning `{:ok, checkpoint}` or `{:error, reason}` (missing file, corrupt binary, unsupported version). `save_params/2` and `load_params/1` keep their existing binary format.
- Fix `Dala.ML.Burn.compile/2`: add a `%Axon{}` clause delegating to `ExBurn.Model.compile/2` and widen the spec; keep the `%Axon.ModelState{}` clause.

### 3) Vision pipeline (`Dala.ML.Vision`)

- Public API:
  - `from_directory(root, opts \\ [])` → `{:ok, %Dala.ML.Dataset{}}` / `{:error, reason}`. Immediate subdirectories sorted lexicographically are classes; discover image files in sorted order; error if root missing/empty or no files. Options: `:decoder`, `:size` (default `{224, 224}`), `:normalization` (default `:minmax`; supports `:imagenet`, `:standard`, `{mean, std}`, `nil`), `:channels` (`:last` default | `:first`), `:augment` (keyword list / `false`), `:seed`, `:image_shape` for raw binaries, `:image_extensions` if filtering desired.
  - `from_pairs(pairs, opts \\ [])` → explicit `{source, label}` list with `:classes` option; preserves order.
  - `preprocess(image_or_batch, opts \\ [])` → tensor pipeline (RGB normalization, resize, channel layout).
  - `augment(image, opts)` → deterministic augmented tensor with `:seed` and `:index` options.
  - `cnn_classifier(opts)` → `%Axon{}` preset with options `:input_shape` (`{h, w, c}`), `:classes`, `:channels`, `:filters` (default `[16, 32]`), `:dropout` (default 0.2), `:hidden_units` if needed.
  - `to_batches(dataset, opts)` convenience wrapper around `Dala.ML.Dataset.batch/3` with per-batch augmentation disabled for validation.
- Decoding: default decoder handles `%Nx.Tensor{}` directly; binary starting with `P6`/`P3` parsed as PPM; raw binary reshaped using `:image_shape`; file paths read then decoded (PPM works; other formats require `:decoder` callback `fn path -> {:ok, tensor} | {:error, reason} end`). Normalize channels to 3: `{H, W}` → replicate; `{H, W, 1}` → replicate; `{H, W, 4}` → first 3 channels; reject other ranks/shapes with source-identifying error.
- Preprocessing order: convert to f32 in `[0, 1]` → augmentations (only when enabled) → resize to target `{h, w}` (reuse `Dala.ML.Preprocess.resize/2`, extend it if needed) → normalization → channel layout conversion (NHWC → NCHW via `Nx.transpose(image, [2, 0, 1])` and batch transpose `{N,H,W,C} -> {N,C,H,W}` if batched). Pixel-space augmentation works on scaled values; brightness delta/contrast multiplier clipped to `[0, 1]`.
- Augmentation: per-sample RNG state derived from `{base_seed, sample_index}`; horizontal flip probability (default 0.5) using `Nx.reverse(axis: 1)`; random crop with configurable scale range (default 0.8..1.0) choosing offsets then resizing back to target; brightness additive delta range; contrast multiplier range around 1.0. `augment: false` bypasses randomness.
- Labels: integer class ids `{N}` `s64`; metadata `%{modality: :vision, classes: [...], label_to_index: %{...}, input_shape: {h,w,c}, channels: ..., normalization: ...}`. Collation: `Nx.stack` images into `{N, ...}` f32 tensor and labels to `{N}` tensor.
- Model preset: `Axon.input("image", shape: {nil, h, w, c})` (shape reordered for `:first`), conv layers (`Axon.conv/3`, kernel `{3,3}`, padding `:same`, relu, `channels:` matching), `Axon.max_pool(kernel_size: {2,2}, strides: 2)`, repeat per filter tier, `Axon.flatten()`, `Axon.dropout(rate:)`, `Axon.dense(classes)` outputting logits (training facade applies sparse cross-entropy when `:task` is `:classification`).

### 4) Text pipeline (`Dala.ML.Text`)

- Tokenizer/vocabulary representation: `%Dala.ML.Text.Vocabulary{tokens: [String.t()], token_to_id: %{String.t() => non_neg_integer()}, mode: :word | :char, lower: boolean, special_tokens: %{pad: 0, unk: 1, ...}}`. Build with `Vocabulary.build(corpus, opts \\ [])` where `corpus` is a list of strings or enumerable of tokens; options `:mode` (`:word` default | `:char`), `:max_vocab_size`, `:lower` (default true for word), `:min_frequency` (default 1), `:specials` (default `pad: "<pad>", unk: "<unk>"`).
- Tokenization: word mode splits on whitespace via `String.split(~r/\s+/, trim: true)` with optional punctuation stripping/keeping (option `:punctuation`, default `:strip`, replace with space); char mode uses `String.graphemes`. Frequency ranking is deterministic: sort by frequency descending then token lexicographically; special tokens occupy fixed initial ids (`pad` 0, `unk` 1, optional `bos`/`eos`); `max_vocab_size` limits non-special tokens.
- Encode/decode: `encode(text, vocab)` → list of integer ids; unknown → `unk` id; `decode(ids, vocab)` → join tokens (word) or concatenate graphemes (char), skipping special ids except configurable. Vocabulary persistence: JSON via `Jason` (`save(vocab, path)` / `load(path)` → `{:ok, vocab} | {:error, reason}`, validating required keys and rebuilding the reverse map).
- Sequence encoding: `encode_sequence(text, vocab, opts)` (list of ids, truncation applied); `encode_batch(texts, vocab, opts)` → integer Nx tensor `{N, max_length}` (`s64`); `encode_batch_with_mask(texts, vocab, opts)` → `%{ids: tensor, mask: tensor, lengths: list}` where mask is `1`/`0` integers; options `:max_length` (default 64), `:padding_side` (`:right` default | `:left`), `:truncation_side` (`:right` default | `:left`), `:pad_id`, `:unk_id`.
- Dataset ingestion: `from_pairs(pairs, vocab_or_opts, opts)` → `%Dala.ML.Dataset{}`; `from_csv(path_or_binary, opts)` and `from_jsonl(path_or_binary, opts)` with `:text_field` (default `"text"`), `:label_field` (default `"label"`), `:vocab`/`:vocab_opts` (build from corpus when absent), `:max_length`, encoding options. CSV uses shared parser module (`Dala.ML.CSV`); JSONL uses `Jason.decode/1`; blank JSONL lines skipped; malformed rows/JSONL lines return error with row/line number. String labels mapped to integer ids preserving first-seen order or sorted order (choose sorted for determinism? Spec says maps string labels; pick sorted class names for deterministic classes list), label tensor `{N}` s64, metadata `%{modality: :text, vocab: vocab, classes: [...], max_length: max_length}`.
- Model preset: `classifier_model(opts)` options `:vocab_size`, `:embedding_dim` (default 64), `:max_length`, `:classes`, `:pooling` (`:mean` default | `:max`), `:hidden_units`, `:dropout`. Graph: `Axon.input("tokens", shape: {nil, max_length})` → `Axon.embedding(vocab_size, embedding_dim)` → apply mean/max over sequence axis via `Axon.nx/2` (Nx.mean/Nx.reduce_max over axis 1) → dropout → dense hidden relu → dense classes logits. Accept `{N, max_length}` integer input.

### 5) Unstructured/tabular pipeline (`Dala.ML.Unstructured`)

- Ingestion:
  - `from_maps(records, opts)` — list of maps, mixed key types normalized to string keys; empty list error.
  - `from_csv(path_or_binary, opts)` — shared `Dala.ML.CSV` parser: required header, quoted fields with commas/newlines/escaped `""`, returns rows as string-keyed maps or row lists; error on missing header, unterminated quote, or row field-count mismatch with row number.
  - `from_json(path_or_binary, opts)` — JSON array of objects via `Jason`; non-array or non-object entries return an error.
  - `from_jsonl(path_or_binary, opts)` — one JSON object per non-blank line; invalid line error includes line number.
- Schema inference: `infer_schema(records, opts \\ [])` returns ordered columns with inferred type and missing count. Missing values: `nil` and empty string `""`. Type inference ignores missing values. Numeric values (integers/floats) → `:numeric`; strings (even numeric-looking strings) → `:categorical`; mixed numeric+string → `:categorical`; no non-missing values → `:unknown` (dropped unless overridden). Options `:target` (required for supervised workflows), `:ignore` (list of columns), `:types` (map of column => `:numeric | :categorical`).
- Fitted encoding pipeline `%Dala.ML.Unstructured.Encoder{}`:
  - `fit(records, opts)` computes column plan: target column separated; ignored columns dropped; numeric columns store `:mean`/`:std` or `:min`/`:max` stats (depending on `:numeric_scaling`, default `:standard`; `:none` supported) after imputation; categorical columns store sorted category list plus reserved unknown bucket and encoding (`:one_hot` default | `:label`); missing strategy (`:error` default | `:drop` | `:zero` for numeric/categorical unknown | `:mean`/`:median`/`:mode`).
  - `transform(encoder, records)` → `%Dala.ML.Dataset{}` with float input tensor `{N, features}` and target tensor: classification labels integer class ids `{N}` s64 (classes metadata) or regression numeric targets `{N, 1}` f32 (option `:task`, inferred from target type unless provided). Unknown categories map to the reserved unknown bucket; never refits vocabularies/statistics. Drop strategy drops rows with missing required values and reports kept/dropped counts in metadata.
  - `fit_transform(records, opts)` convenience.
  - Split helper: `split(records, opts)` using seeded Fisher–Yates on record indices returning train/validation/test record lists; encode with `fit` on train, `transform` on others (or `Dala.ML.Unstructured.prepare(records, opts)` convenience returning encoded datasets).
- Model presets: `classifier_model(opts)` (`:input_size`, `:classes`, `:hidden_sizes` default `[64, 32]`, `:dropout`) → MLP with relu dense layers + logits output; `regression_model(opts)` (`:input_size`, `:hidden_sizes`, `:dropout`) → MLP with single float output `{batch, 1}` (no activation).
- End-to-end `prepare(records, opts)` returns a map `%{train: Dataset, validation: Dataset | nil, test: Dataset | nil, encoder: %Encoder{}, schema: [...], metadata: ...}` ready for `Dala.ML.Training.train/3`.

### 6) Shared CSV parser and error conventions

- Put CSV parsing in an internal module `Dala.ML.CSV` (used by `Dala.ML.Unstructured` and `Dala.ML.Text`). Character-level state machine handling quoted fields, `""` escaping, embedded commas/newlines, CRLF/LF line endings; returns `{:ok, %{headers: [...], rows: [[...]]}}` or `{:error, reason}` with row number. Avoid adding a CSV dependency.
- JSON/JSONL via existing required `Jason` dependency; decode errors wrapped with line/context.
- Public APIs follow `{:ok, value} | {:error, reason}` where input can fail; pure tensor/model constructors return values directly or raise `ArgumentError` on invalid options (consistent with `Dala.ML.Preprocess.resize/2`). Errors are strings or tuples with stable prefixes; no silent row skipping except explicitly specified blank JSONL lines.

### 7) Module boundaries and optional dependencies

- New modules reference `Nx`/`Axon`/`ExBurn` directly at runtime only (same convention as existing `Dala.ML.*`). Functions that construct Axon graphs or invoke Axon/ExBurn check availability and return `{:error, :axon_not_available}` / `{:error, :exburn_not_available}` when the optional dependency is missing; pure data/CSV/vocabulary/schema functions work without any ML dependency loaded (except Nx tensor operations where tensors are involved).
- Keep `Dala.ML.Preprocess` public API intact; extend it only where needed (`resize` arbitrary batch support if required, plus channel helpers used by Vision) so existing tests/callers stay green.
- Update docs: add a `guides/ml_training.md` guide and link it in `mix.exs` docs extras/groups (and mention in `guides/ios_ml_support.md` / `guides/ex_burn.md` training sections).

### 8) Testing strategy

- Unit tests per module under `test/dala/ml/`: Dataset determinism/batch shapes/split proportions/normalization reuse/one-hot; Training progress callbacks (Axon and ExBurn if available), evaluate metrics, checkpoint round-trip/errors, `Burn.compile` graph clause; Vision PPM/raw decoding, resize/channel layout/normalization, deterministic augmentation, CNN model forward shape and one-epoch train on synthetic tiny dataset (using raw binaries/decoded tensors to avoid codec deps); Text vocabulary build/limit/save/load, encode/decode/unknown/pad/truncate/mask shapes, CSV/JSONL ingestion errors, model forward shape; Unstructured CSV quoted/multiline/escaped/malformed cases, JSON/JSONL errors with line numbers, schema inference/mixed types/overrides, encoder fit-on-train/unseen categories/missing strategies, split determinism, model presets shapes, end-to-end one-epoch training on tiny tabular data.
- Tests that require optional Axon/ExBurn guard on availability (`Code.ensure_loaded?`) and keep tiny tensors/epochs so CPU BinaryBackend runs fast. Deterministic seeds everywhere; avoid global `:rand` state.

## Risks / Trade-offs

- [Tensor operations on large image/text datasets can exhaust device memory if eagerly stacked] → Document dataset-size expectations; provide batch streaming via `Dala.ML.Dataset.batch/3`; modality pipelines process files sequentially and support explicit small target sizes; future lazy decode can sit behind the same Dataset boundary.
- [Image decoding without codec deps limits real-world file support] → Pluggable `:decoder` callback and PPM/raw tensor support in core; users add their own decoder (or native image API) without changing Dala's dependency footprint.
- [Tokenizer/schema inference edge cases (Unicode graphemes, malformed CSV, mixed numeric strings)] → Explicit deterministic rules (documented above), malformed input returns errors with row/line context, tests cover quotes/newlines/unknowns.
- [Axon sparse label handling differs from dense loss expectations] → Classification training uses a sparse cross-entropy adapter for integer targets while allowing custom loss functions; ExBurn's `cross_entropy` already handles integer targets; tests assert loss decreases/runs without shape errors.
- [Optional dependency absent in host app] → Pure data functions (CSV, schema, vocabulary, Dataset on plain data) remain usable; graph/training functions return explicit dependency error tuples rather than raising `UndefinedFunctionError`.
- [Backward compatibility of existing training helpers] → `fine_tune/4` result shape and `(epoch, loss)` callback preserved; `evaluate/4` now returns `{:ok, metrics_map}` but existing tests only require `{:ok, _}`; `save_params`/`load_params` format unchanged.

## Migration Plan

1. Add `Dala.ML.Dataset` + shared CSV parser and tests.
2. Fix `Dala.ML.Training` (progress handlers, evaluation metrics, train facade, checkpoints, dataset acceptance) and `Dala.ML.Burn.compile/2`; update existing tests and run `mix test test/dala/ml`.
3. Implement `Dala.ML.Vision` with PPM/raw/tensor decoding, preprocessing/augmentation, model preset, tests.
4. Implement `Dala.ML.Text` vocabulary/tokenization/sequence encoding/dataset ingestion/model preset, tests.
5. Implement `Dala.ML.Unstructured` ingestion/schema/encoder/splits/model presets, tests.
6. Add `guides/ml_training.md`, update docs extras/guides, run `mix format && mix credo --strict && mix test test/dala/ml` (plus full test suite if environment supports optional ML deps).

Rollback: revert new modules and the `Dala.ML.Training`/`Dala.ML.Burn` edits; no dependency or data-format migrations are required (checkpoint format is versioned and new; existing params format untouched).
