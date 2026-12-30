# ML Training Guide

Use this guide for training-oriented ML workflows in Dala/Nx contexts.

Dala's ML training layer builds on optional Nx/Axon/ExBurn dependencies and
provides modality-specific data pipelines that all produce a shared
`Dala.ML.Dataset` value. Datasets convert to the `{inputs, targets}` tuple
expected by both Axon and ExBurn.

## High-level API (raw data -> model -> prediction)

For most apps, use the unified facade. It handles preprocessing, splits, model
presets, training, prediction, evaluation, and portable model artifacts.

```elixir
# Tabular
records = [
  %{"age" => 20, "plan" => "basic", "churned" => "no"},
  %{"age" => 42, "plan" => "pro", "churned" => "yes"}
]

{:ok, model} = Dala.ML.fit_tabular(records, target: "churned", epochs: 5)
{:ok, pred} = Dala.ML.predict(model, %{"age" => 31, "plan" => "pro"})
#=> {:ok, %{label: "yes", confidence: 0.91, scores: %{"no" => 0.09, "yes" => 0.91}}}

# Text
pairs = [{"good movie", "pos"}, {"bad movie", "neg"}]
{:ok, text_model} = Dala.ML.fit_text(pairs, epochs: 5, max_length: 32)
{:ok, text_pred} = Dala.ML.predict(text_model, "great film")

# Vision
{:ok, vision_model} = Dala.ML.fit_vision("priv/training/images", epochs: 3)
{:ok, vision_pred} = Dala.ML.predict(vision_model, "priv/training/images/cat/one.png")

# Evaluate / persist
{:ok, metrics} = Dala.ML.evaluate(model, records)
:ok = Dala.ML.save(model, "model.dmlm")
{:ok, loaded} = Dala.ML.load("model.dmlm")
```

`Dala.ML.fit/2` can infer modality for common sources (map records, labeled text
pairs, image directories) or accept `modality: :tabular | :text | :vision`.
Backend inference handles can be created with
`Dala.ML.Model.from_axon/2`, `from_exburn/2`, `load_coreml/2`, and
`load_onnx/2`, then used with `Dala.ML.predict/2` / `predict_batch/3`.

## Dataset basics

```elixir
dataset = Dala.ML.Dataset.new(inputs, targets, %{task: :classification})

Dala.ML.Dataset.stats(dataset)
#=> %{num_samples: ..., input_shape: ..., target_shape: ...}

split = Dala.ML.Dataset.split(dataset, val_split: 0.2, test_split: 0.1, seed: 42)
batches = Dala.ML.Dataset.batch(split.train, batch_size: 32, shuffle: true, seed: 42)
```

`Dala.ML.Dataset` supports deterministic `shuffle/2`, `split/2`, `batch/3`,
`normalize/2`, `normalize_with_stats/3`, `one_hot/2`, `map_inputs/2`, and
`map_targets/2`.

## Unified training

```elixir
{:ok, %{backend: backend, model: trained, history: history, metrics: metrics}} =
  Dala.ML.Training.train(model, dataset,
    epochs: 5,
    batch_size: 32,
    task: :classification,
    validation_data: split.validation,
    progress: fn epoch, metrics ->
      IO.puts("Epoch #{epoch}: loss=#{metrics.loss}")
    end
  )
```

`Dala.ML.Training.train/3` accepts an Axon graph, `{axon_graph, params}`, an
`Axon.ModelState` with `:graph`, or an `%ExBurn.Model{}`. Use
`Dala.ML.Training.evaluate/4` with `metrics: [:accuracy]` and
`save_checkpoint/3` / `load_checkpoint/1` for persistence.

## Vision training

Load labeled images from class folders (each immediate subdirectory is a class,
sorted lexicographically):

```elixir
{:ok, dataset} =
  Dala.ML.Vision.from_directory("data/images",
    size: {32, 32},
    normalization: :imagenet,
    channels: :last,
    augment: [horizontal_flip: 0.5, random_crop: 0.5],
    seed: 42
  )

dataset.metadata.classes
#=> ["cat", "dog"]

model = Dala.ML.Vision.cnn_classifier(input_shape: {32, 32, 3}, classes: 2)

{:ok, result} = Dala.ML.Training.train(model, dataset, epochs: 2, batch_size: 16)
```

### Image decoding

`Dala.ML.Vision.decode/2` accepts:

- Pre-decoded Nx tensors (`{H, W, C}`)
- PPM files or binaries (`P3` ASCII and `P6` binary)
- Raw pixel binaries when `:image_shape` is given:
  `Vision.decode(binary, image_shape: {height, width, 3})`
- Any other format through a decoder callback:
  `decoder: fn path -> {:ok, tensor} | {:error, reason} end`

Use `from_pairs/2` for explicit `{source, label}` pairs:

```elixir
{:ok, dataset} =
  Dala.ML.Vision.from_pairs(
    [{red_tensor, 0}, {blue_tensor, 1}],
    classes: ["red", "blue"],
    decoder: &MyImageDecoder.decode/1,
    size: {224, 224}
  )
```

### Preprocessing and augmentation

`Dala.ML.Vision.preprocess/2` converts pixels to f32 in `[0, 1]`, resizes via
`:size`, applies `:normalization` (`:minmax`, `:imagenet`, `:standard`,
`{mean, std}`, or `nil`), and converts channel layout with `:channels` (`:last`
or `:first`).

`Dala.ML.Vision.augment/2` supports seeded deterministic `:horizontal_flip`
(probability), `:random_crop` (probability, with `:crop_scale`), `:brightness`
(max delta), and `:contrast` (`{min, max}` multiplier range). Use `augment: false`
for validation/evaluation data.

Batch a vision dataset with `Dala.ML.Vision.to_batches(dataset, batch_size: 16)`.

## Text training

Build a reusable vocabulary, encode sequences, and train a classifier:

```elixir
vocab =
  Dala.ML.Text.Vocabulary.build(["good movie", "bad movie"],
    mode: :word,
    lower: true,
    punctuation: :strip,
    max_vocab_size: 1000
  )

Dala.ML.Text.Vocabulary.save(vocab, "vocab.json")
{:ok, loaded_vocab} = Dala.ML.Text.Vocabulary.load("vocab.json")

{:ok, dataset} =
  Dala.ML.Text.from_pairs(
    [{"good movie", "pos"}, {"bad movie", "neg"}],
    vocab: loaded_vocab,
    max_length: 32
  )

model =
  Dala.ML.Text.classifier_model(
    vocab_size: length(loaded_vocab.tokens),
    embedding_dim: 64,
    max_length: 32,
    classes: 2
  )

{:ok, result} = Dala.ML.Training.train(model, dataset, epochs: 2, batch_size: 16)
```

### Vocabulary and sequence encoding

`Dala.ML.Text.Vocabulary.build(corpus, opts)` supports `:mode` (`:word` or
`:char`), `:lower`, `:punctuation` (`:strip` or `:keep`), `:min_frequency`,
`:max_vocab_size` (counts non-special tokens), and `:specials` (defaults to
`pad: "<pad>", unk: "<unk>"`). Use `Vocabulary.encode(text, vocab)`,
`Vocabulary.decode(ids, vocab)`, and `Vocabulary.save/2` / `load/1`.

Sequence helpers:

```elixir
ids = Dala.ML.Text.encode_batch(["good movie", "bad movie"], vocab, max_length: 32)
%{ids: ids, mask: mask, lengths: lengths} =
  Dala.ML.Text.encode_batch_with_mask(["good movie", "bad movie"], vocab, max_length: 32)
```

Options include `:max_length`, `:padding_side` (`:right`/`:left`),
`:truncation_side` (`:right`/`:left`), and `:pad_id`.

### Text datasets

- `Dala.ML.Text.from_pairs(pairs, opts)` or `from_pairs(pairs, vocab, opts)`
- `Dala.ML.Text.from_csv(path_or_contents, opts)` with `:text_field` and
  `:label_field` (defaults `"text"` and `"label"`)
- `Dala.ML.Text.from_jsonl(path_or_contents, opts)` (blank lines are skipped)

Pass `:vocab` to reuse a vocabulary or `:vocab_opts` to configure vocabulary
building from the dataset texts. Labels map to sorted integer class ids.

### Text model preset

`Dala.ML.Text.classifier_model/1` builds an Axon graph that embeds token ids,
pools with `:pooling` (`:mean` default or `:max`), optionally applies
`:hidden_units` and `:dropout`, and outputs class logits. It accepts options
`:vocab_size`, `:embedding_dim`, `:max_length`, and `:classes`.

## Unstructured/tabular training

Ingest mixed-schema records from maps, CSV, JSON, or JSONL:

```elixir
{:ok, records} = Dala.ML.Unstructured.from_maps([%{age: 20, city: "NY", label: "yes"}])
{:ok, records} = Dala.ML.Unstructured.from_csv("data.csv")
{:ok, records} = Dala.ML.Unstructured.from_json("data.json")
{:ok, records} = Dala.ML.Unstructured.from_jsonl("data.jsonl")

{:ok, schema} = Dala.ML.Unstructured.infer_schema(records, target: "label")
```

`from_maps/2`, `from_csv/2`, `from_json/2`, and `from_jsonl/2` return
`{:ok, records}` with string-keyed maps. `infer_schema/2` returns ordered
entries with `:name`, `:type` (`:numeric`, `:categorical`, or `:unknown`),
`:missing`, and `:role` (`:feature`, `:target`, `:ignored`); options include
`:target`, `:ignore`, and `:types` overrides.

### Encoding pipeline

```elixir
{:ok, encoder} =
  Dala.ML.Unstructured.Encoder.fit(train_records,
    target: "label",
    task: :classification,
    missing: :mean,
    numeric_scaling: :standard,
    categorical_encoding: :one_hot
  )

{:ok, dataset} = Dala.ML.Unstructured.Encoder.transform(encoder, validation_records)
{:ok, %{dataset: dataset, encoder: encoder}} =
  Dala.ML.Unstructured.Encoder.fit_transform(records, target: "label")
```

Encoders are fit on training data only and reuse category vocabularies,
normalization statistics, and imputation values on validation/test records.
Supported options: `:target` (required), `:task` (`:classification` or
`:regression`, inferred from target type), `:ignore`, `:types`, `:missing`
(`:error`, `:drop`, `:zero`, `:mean`, `:median`, `:mode`),
`:numeric_scaling` (`:standard`, `:minmax`, `:none`), and
`:categorical_encoding` (`:one_hot`, `:label`). Unseen categories map to a
deterministic unknown bucket.

### Splitting, preparation, and models

```elixir
split = Dala.ML.Unstructured.split(records, val_split: 0.2, test_split: 0.1, seed: 42)

{:ok, prepared} =
  Dala.ML.Unstructured.prepare(records,
    target: "label",
    task: :classification,
    val_split: 0.2,
    seed: 42
  )

model =
  Dala.ML.Unstructured.classifier_model(
    input_size: prepared.metadata.num_features,
    classes: length(prepared.metadata.classes)
  )

{:ok, result} = Dala.ML.Training.train(model, prepared.train, epochs: 2)
```

`prepare/2` returns `%{train: dataset, validation: dataset | nil, test: dataset | nil, encoder: encoder, schema: schema, metadata: metadata}`.
For regression use `Unstructured.regression_model(input_size: ...)` with
`task: :regression`; it outputs one numeric value per sample.

## Related guides

- [ios_ml_support.md](ios_ml_support.md)
- [ex_burn.md](ex_burn.md)
