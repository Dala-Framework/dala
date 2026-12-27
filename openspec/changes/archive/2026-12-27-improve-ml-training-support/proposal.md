# Proposal

## Why

Dala's ML stack is inference-first and its training wrappers only accept dense `{inputs, targets}` Nx tensors. There is no supported way to turn vision, text, or unstructured/tabular data into trainable datasets on-device, and the existing training wrappers have concrete gaps (progress callbacks are passed as an unsupported loop option, `evaluate/4` ignores its `:metrics` option, and `Dala.ML.Burn.compile/2` only matches `Axon.ModelState` while docs pass Axon graphs). Adding modality-specific data pipelines and fixing the shared training facade unblocks on-device fine-tuning for the most common ML data types.

## What Changes

- Add a modality-agnostic dataset layer (`Dala.ML.Dataset`): construction from tensors/lists/streams, deterministic split, shuffle, batching, normalization, label encoding, statistics, and conversion to the `{inputs, targets}` tuple consumed by Axon and ExBurn.
- Add a vision training pipeline (`Dala.ML.Vision`): image-folder and labeled-pair dataset loading with pluggable image decoding, resize/normalize/channel-layout preprocessing, deterministic augmentations (horizontal flip, random crop, brightness/contrast), batch collation, and Axon CNN classifier presets.
- Add a text training pipeline (`Dala.ML.Text`): vocabulary/tokenizer (word and character modes, special tokens, save/load), encode/decode, padding/truncation, CSV/JSONL sequence dataset loading, and text classification model presets using embeddings and pooling.
- Add an unstructured/tabular training pipeline (`Dala.ML.Unstructured`): schema and type inference for maps, CSV, JSON, and JSONL; missing-value strategies; categorical encoders (label/one-hot/vocabulary); numeric normalization; splitting; batch collation; and classification/regression model presets.
- Improve the unified training API (`Dala.ML.Training`): `train/3` dispatches between Axon and ExBurn with a normalized result map, actually wires epoch progress callbacks through Axon loop handlers, honors `:metrics` during evaluation, accepts `%Dala.ML.Dataset{}` as well as raw tuples, and adds checkpoint save/load with metadata. Broaden `Dala.ML.Burn.compile/2` to accept Axon graphs as documented.
- Add tests and documentation covering each modality workflow, keeping all ML libraries optional and runtime-guarded with no new required dependencies.

**Non-goals / assumptions**

- No new mandatory dependencies and no new native/NIF code; JSON/JSONL uses the existing `Jason` dependency and CSV is parsed in-module.
- Image decoding is pluggable via a user-supplied decoder callback (with raw tensor/ppm-style inputs working out of the box); no bundled JPEG/PNG codec is added.
- No pretrained model downloads or model zoo; model presets are lightweight Axon graph builders trained from scratch or attached to user-provided weights.
- Existing `Dala.ML.Training.fine_tune/4`, `evaluate/4`, `save_params/2`, and `load_params/1` APIs remain backward compatible.

## Capabilities

### New Capabilities

- `ml-training`: unified training workflow covering dataset abstraction, backend dispatch, progress callbacks, evaluation metrics, results, and checkpointing.
- `ml-vision-training`: vision dataset loading, image preprocessing/augmentation, collation, and image-classification training presets.
- `ml-text-training`: tokenization/vocabulary, sequence padding/encoding, text dataset ingestion, and text-classification training presets.
- `ml-unstructured-data-training`: schema inference and ingestion for unstructured/tabular records (maps, CSV, JSON, JSONL), feature encoding, and classification/regression training workflows.

### Modified Capabilities

<!-- None. No existing ML capability spec exists; existing ML modules are not covered by current specs. -->

## Impact

- **Affected code**: `lib/dala/ml/training.ex`, `lib/dala/ml/burn.ex`, `lib/dala/ml/preprocess.ex` (reuse/extend), new `lib/dala/ml/dataset.ex`, `lib/dala/ml/vision.ex`, `lib/dala/ml/text.ex`, and `lib/dala/ml/unstructured.ex`; documentation in `guides/ios_ml_support.md`, `guides/ex_burn.md`, and a new ML training guide; `mix.exs` docs extras/groups if a guide is added; tests under `test/dala/ml/`.
- **APIs**: additive Dala ML modules and `Dala.ML.Training.train/3`; existing training wrappers keep their current call shapes while fixing option handling and accepting datasets.
- **Dependencies**: unchanged; relies on existing optional `nx`, `axon`, `ex_burn`, and `polaris` with runtime guards, plus required `jason`.
- **Risk**: modality pipelines involve numeric edge cases and device memory limits; mitigated with pure-Elixir defaults, streaming/batched iteration, deterministic options for tests, and focused unit tests per capability.
