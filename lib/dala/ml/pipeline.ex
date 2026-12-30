defmodule Dala.ML.Pipeline do
  @compile {:no_warn_undefined, [Axon, Nx]}

  @moduledoc false

  alias Dala.ML.{Dataset, Model, Text, Training, Unstructured, Vision}
  alias Dala.ML.Unstructured.Encoder

  @spec fit(term(), keyword()) :: {:ok, Model.t()} | {:error, term()}
  def fit(data, opts \\ []) do
    with {:ok, modality} <- detect_modality(data, opts) do
      case modality do
        :tabular -> fit_tabular(data, opts)
        :text -> fit_text(data, opts)
        :vision -> fit_vision(data, opts)
      end
    end
  end

  @spec fit_tabular(term(), keyword()) :: {:ok, Model.t()} | {:error, term()}
  def fit_tabular(source, opts \\ []) do
    with :ok <- ensure_training_deps(opts),
         {:ok, records} <- resolve_tabular_source(source),
         {:ok, prepared} <- prepare_tabular(records, opts),
         {:ok, model_spec} <- build_tabular_model(prepared, opts),
         {:ok, result} <-
           train_model(
             model_spec,
             prepared.train,
             prepared.validation,
             prepared.metadata.task,
             opts
           ) do
      model = %Model{
        id: Model.unique_id(:tabular),
        kind: :trained,
        modality: :tabular,
        task: prepared.metadata.task,
        backend: result.backend,
        model: result.model,
        preprocessing: %{
          encoder: prepared.encoder,
          feature_columns: prepared.metadata.feature_columns,
          target: Keyword.get(opts, :target) |> to_string_safe(),
          num_features: prepared.metadata.num_features
        },
        classes: prepared.metadata.classes,
        metadata: %{
          schema: prepared.schema,
          split_counts: prepared.metadata.split_counts,
          label_to_index: prepared.metadata.label_to_index,
          test: prepared.test
        },
        training: %{history: result.history, metrics: result.metrics}
      }

      {:ok, model}
    end
  rescue
    e -> {:error, Exception.message(e)}
  end

  @spec fit_text(term(), keyword()) :: {:ok, Model.t()} | {:error, term()}
  def fit_text(source, opts \\ []) do
    with :ok <- ensure_training_deps(opts),
         {:ok, pairs} <- resolve_text_source(source, opts),
         {:ok, train_pairs, val_pairs} <- split_pairs(pairs, opts),
         {:ok, train_dataset} <- build_text_dataset(train_pairs, opts, nil),
         {:ok, val_dataset} <- build_text_validation_dataset(val_pairs, train_dataset, opts),
         {:ok, model_spec} <- build_text_model(train_dataset, opts),
         {:ok, result} <-
           train_model(model_spec, train_dataset, val_dataset, :classification, opts) do
      model = %Model{
        id: Model.unique_id(:text),
        kind: :trained,
        modality: :text,
        task: :classification,
        backend: result.backend,
        model: result.model,
        preprocessing: text_preprocessing(train_dataset),
        classes: train_dataset.metadata.classes,
        metadata: %{label_to_index: train_dataset.metadata.label_to_index},
        training: %{history: result.history, metrics: result.metrics}
      }

      {:ok, model}
    end
  rescue
    e -> {:error, Exception.message(e)}
  end

  @spec fit_vision(term(), keyword()) :: {:ok, Model.t()} | {:error, term()}
  def fit_vision(source, opts \\ []) do
    with :ok <- ensure_training_deps(opts),
         {:ok, pairs, classes} <- resolve_vision_source(source, opts),
         {:ok, train_pairs, val_pairs} <- split_pairs(pairs, opts),
         {:ok, train_dataset} <- build_vision_dataset(train_pairs, classes, opts, training: true),
         {:ok, val_dataset} <- build_vision_validation_dataset(val_pairs, classes, opts),
         {:ok, model_spec} <- build_vision_model(train_dataset, opts),
         {:ok, result} <-
           train_model(model_spec, train_dataset, val_dataset, :classification, opts) do
      model = %Model{
        id: Model.unique_id(:vision),
        kind: :trained,
        modality: :vision,
        task: :classification,
        backend: result.backend,
        model: result.model,
        preprocessing: vision_preprocessing(train_dataset, opts),
        classes: train_dataset.metadata.classes,
        metadata: %{
          label_to_index: train_dataset.metadata.label_to_index,
          input_shape: train_dataset.metadata.input_shape,
          image_shape: train_dataset.metadata.image_shape
        },
        training: %{history: result.history, metrics: result.metrics}
      }

      {:ok, model}
    end
  rescue
    e -> {:error, Exception.message(e)}
  end

  @spec predict(Model.t(), term(), keyword()) :: {:ok, term()} | {:error, term()}
  def predict(%Model{kind: :trained, modality: :tabular} = model, input, _opts) do
    with {:ok, features} <- encode_tabular_input(model, input),
         {:ok, output} <- run_trained_model(model, features) do
      decode_prediction(model, output)
    end
  end

  def predict(%Model{kind: :trained, modality: :text} = model, input, _opts)
      when is_binary(input) do
    with {:ok, tensor} <- encode_text_input(model, [input]),
         {:ok, output} <- run_trained_model(model, tensor) do
      decode_prediction(model, output)
    end
  end

  def predict(%Model{kind: :trained, modality: :text}, input, _opts) do
    {:error, "text prediction input must be a string, got: #{inspect(input)}"}
  end

  def predict(%Model{kind: :trained, modality: :vision} = model, input, opts) do
    with {:ok, tensor} <- encode_vision_input(model, input, opts),
         {:ok, output} <- run_trained_model(model, tensor) do
      decode_prediction(model, output)
    end
  end

  def predict(%Model{}, _input, _opts), do: {:error, "unsupported trained model for prediction"}

  @spec evaluate(Model.t(), term(), keyword()) :: {:ok, map()} | {:error, term()}
  def evaluate(%Model{kind: :trained, modality: :tabular} = model, data, opts) do
    with {:ok, records} <- resolve_tabular_source(data),
         {:ok, inputs, targets} <- encode_tabular_labeled(model, records),
         {:ok, output} <- run_trained_model(model, inputs) do
      compute_metrics(model, output, targets, opts)
    end
  end

  def evaluate(%Model{kind: :trained, modality: :text} = model, data, opts) do
    with {:ok, pairs} <- resolve_text_source(data, opts),
         {:ok, dataset} <-
           build_text_dataset(pairs, evaluation_text_opts(model, opts), model.preprocessing.vocab),
         {:ok, output} <- run_trained_model(model, dataset.inputs) do
      compute_metrics(model, output, dataset.targets, opts)
    end
  end

  def evaluate(%Model{kind: :trained, modality: :vision} = model, data, opts) do
    with {:ok, pairs, _classes} <- resolve_vision_source(data, opts),
         {:ok, dataset} <-
           build_vision_dataset(pairs, model.classes, evaluation_vision_opts(model, opts),
             training: false
           ),
         {:ok, output} <- run_trained_model(model, dataset.inputs) do
      compute_metrics(model, output, dataset.targets, opts)
    end
  end

  def evaluate(%Model{}, _data, _opts),
    do: {:error, "evaluation is only supported for trained models"}

  def evaluate(_other, _data, _opts), do: {:error, "expected a trained %Dala.ML.Model{}"}

  # ---------------------------------------------------------------------------
  # Tabular
  # ---------------------------------------------------------------------------

  defp prepare_tabular(records, opts) do
    target = Keyword.get(opts, :target)

    cond do
      is_nil(target) ->
        {:error, "tabular training requires a :target option"}

      true ->
        prepare_opts =
          opts
          |> Keyword.put_new(:val_split, Keyword.get(opts, :val_split, 0.2))
          |> Keyword.put_new(:shuffle, true)
          |> Keyword.put_new(:seed, Keyword.get(opts, :seed, 0))

        Unstructured.prepare(records, Keyword.put(prepare_opts, :target, target))
    end
  end

  defp build_tabular_model(prepared, opts) do
    case Keyword.get(opts, :model) do
      nil ->
        model_opts =
          [input_size: prepared.metadata.num_features]
          |> then(fn opts ->
            if prepared.metadata.task == :regression do
              opts
            else
              Keyword.put(opts, :classes, length(prepared.metadata.classes || []))
            end
          end)
          |> Keyword.merge(Keyword.get(opts, :model_options, []))

        model =
          case prepared.metadata.task do
            :regression -> Unstructured.regression_model(model_opts)
            _ -> Unstructured.classifier_model(model_opts)
          end

        case model do
          {:error, reason} -> {:error, reason}
          graph -> {:ok, graph}
        end

      model ->
        {:ok, model}
    end
  end

  defp encode_tabular_input(model, input) when is_map(input) do
    with {:ok, encoder} <- fetch_preprocessing(model, :encoder) do
      Encoder.transform_features(encoder, [input])
    end
  end

  defp encode_tabular_input(_model, input) do
    {:error, "tabular prediction input must be a feature map, got: #{inspect(input)}"}
  end

  defp encode_tabular_labeled(model, records) when is_list(records) do
    with {:ok, encoder} <- fetch_preprocessing(model, :encoder),
         true <-
           is_binary(encoder.target) ||
             {:error, "trained tabular model is missing target metadata"},
         {:ok, dataset} <- Encoder.transform(encoder, records) do
      {:ok, dataset.inputs, dataset.targets}
    else
      {:error, reason} -> {:error, reason}
      false -> {:error, "trained tabular model is missing target metadata"}
    end
  end

  # ---------------------------------------------------------------------------
  # Text
  # ---------------------------------------------------------------------------

  defp build_text_dataset(pairs, opts, vocab) do
    opts = Keyword.put_new(opts, :max_length, 64)

    cond do
      is_nil(vocab) -> Text.from_pairs(pairs, opts)
      true -> Text.from_pairs(pairs, vocab, opts)
    end
  end

  defp build_text_validation_dataset([], _train_dataset, _opts), do: {:ok, nil}

  defp build_text_validation_dataset(pairs, train_dataset, opts) do
    opts =
      opts
      |> Keyword.put_new(:max_length, train_dataset.metadata.max_length)
      |> Keyword.put(:classes, train_dataset.metadata.classes)
      |> Keyword.put(:padding_side, train_dataset.metadata.padding_side)
      |> Keyword.put(:truncation_side, train_dataset.metadata.truncation_side)
      |> Keyword.put(:pad_id, train_dataset.metadata.pad_id)
      |> Keyword.put(:unk_id, train_dataset.metadata.unk_id)

    Text.from_pairs(pairs, train_dataset.metadata.vocab, opts)
  end

  defp build_text_model(dataset, opts) do
    case Keyword.get(opts, :model) do
      nil ->
        model_opts =
          [
            vocab_size: length(dataset.metadata.vocab.tokens),
            classes: length(dataset.metadata.classes),
            max_length: dataset.metadata.max_length
          ]
          |> Keyword.merge(Keyword.get(opts, :model_options, []))

        case Text.classifier_model(model_opts) do
          {:error, reason} -> {:error, reason}
          graph -> {:ok, graph}
        end

      model ->
        {:ok, model}
    end
  end

  defp text_preprocessing(dataset) do
    meta = dataset.metadata

    %{
      vocab: meta.vocab,
      max_length: meta.max_length,
      padding_side: meta.padding_side,
      truncation_side: meta.truncation_side,
      pad_id: meta.pad_id,
      unk_id: meta.unk_id
    }
  end

  defp encode_text_input(model, texts) do
    with {:ok, vocab} <- fetch_preprocessing(model, :vocab) do
      opts = [
        max_length: get_preprocessing(model, :max_length, 64),
        padding_side: get_preprocessing(model, :padding_side, :right),
        truncation_side: get_preprocessing(model, :truncation_side, :right),
        pad_id: get_preprocessing(model, :pad_id, Dala.ML.Text.Vocabulary.pad_id(vocab)),
        unk_id: get_preprocessing(model, :unk_id, Dala.ML.Text.Vocabulary.unk_id(vocab))
      ]

      {:ok, Text.encode_batch(texts, vocab, opts)}
    end
  end

  defp evaluation_text_opts(model, opts) do
    opts
    |> Keyword.put_new(:max_length, get_preprocessing(model, :max_length, 64))
    |> Keyword.put_new(:padding_side, get_preprocessing(model, :padding_side, :right))
    |> Keyword.put_new(:truncation_side, get_preprocessing(model, :truncation_side, :right))
    |> Keyword.put_new(:pad_id, get_preprocessing(model, :pad_id, nil))
    |> Keyword.put_new(:unk_id, get_preprocessing(model, :unk_id, nil))
    |> Keyword.put(:classes, model.classes)
  end

  # ---------------------------------------------------------------------------
  # Vision
  # ---------------------------------------------------------------------------

  defp build_vision_dataset(pairs, classes, opts, mode_opts) do
    training? = Keyword.get(mode_opts, :training, false)
    augment = if training?, do: Keyword.get(opts, :augment, false), else: false

    opts =
      opts
      |> Keyword.put(:classes, classes)
      |> Keyword.put(:augment, augment)
      |> Keyword.put_new(:size, {32, 32})
      |> Keyword.put_new(:normalization, :minmax)
      |> Keyword.put_new(:channels, :last)

    Vision.from_pairs(pairs, opts)
  end

  defp build_vision_validation_dataset([], _classes, _opts), do: {:ok, nil}

  defp build_vision_validation_dataset(pairs, classes, opts) do
    build_vision_dataset(pairs, classes, opts, training: false)
  end

  defp build_vision_model(dataset, opts) do
    case Keyword.get(opts, :model) do
      nil ->
        model_opts =
          [
            input_shape: dataset.metadata.input_shape,
            classes: length(dataset.metadata.classes),
            channels: dataset.metadata.channels
          ]
          |> Keyword.merge(Keyword.get(opts, :model_options, []))

        case Vision.cnn_classifier(model_opts) do
          {:error, reason} -> {:error, reason}
          graph -> {:ok, graph}
        end

      model ->
        {:ok, model}
    end
  end

  defp vision_preprocessing(dataset, opts) do
    %{
      size: dataset.metadata.size,
      normalization: dataset.metadata.normalization,
      channels: dataset.metadata.channels,
      image_shape: Keyword.get(opts, :image_shape, dataset.metadata.image_shape)
    }
  end

  defp encode_vision_input(model, input, opts) do
    preprocessing = model.preprocessing || %{}

    decode_opts =
      []
      |> maybe_put(:image_shape, opts[:image_shape] || Map.get(preprocessing, :image_shape))
      |> maybe_put(:decoder, opts[:decoder])

    preprocess_opts = [
      size: Map.get(preprocessing, :size, {32, 32}),
      normalization: Map.get(preprocessing, :normalization, :minmax),
      channels: Map.get(preprocessing, :channels, :last)
    ]

    with {:ok, decoded} <- Vision.decode(input, decode_opts) do
      image = decoded |> Vision.preprocess(preprocess_opts) |> Nx.new_axis(0)
      {:ok, image}
    end
  rescue
    e -> {:error, Exception.message(e)}
  end

  defp evaluation_vision_opts(model, opts) do
    preprocessing = model.preprocessing || %{}

    opts
    |> Keyword.put_new(:size, Map.get(preprocessing, :size, {32, 32}))
    |> Keyword.put_new(:normalization, Map.get(preprocessing, :normalization, :minmax))
    |> Keyword.put_new(:channels, Map.get(preprocessing, :channels, :last))
    |> maybe_put(:image_shape, opts[:image_shape] || Map.get(preprocessing, :image_shape))
    |> Keyword.put(:augment, false)
    |> Keyword.put(:classes, model.classes)
  end

  # ---------------------------------------------------------------------------
  # Shared training / prediction
  # ---------------------------------------------------------------------------

  defp train_model(model_spec, train_dataset, val_dataset, task, opts) do
    backend = Keyword.get(opts, :backend, :axon)

    training_opts =
      opts
      |> Keyword.take([
        :epochs,
        :batch_size,
        :learning_rate,
        :optimizer,
        :loss,
        :seed,
        :shuffle,
        :progress,
        :callbacks
      ])
      |> Keyword.put(:task, task)
      |> maybe_put(:validation_data, val_dataset)

    case backend do
      :axon ->
        Training.train(model_spec, train_dataset, training_opts)

      :exburn ->
        with :ok <- ensure_exburn() do
          compiled =
            case model_spec do
              m when is_struct(m, ExBurn.Model) -> m
              graph -> Dala.ML.Burn.compile(graph, exburn_compile_opts(opts, task))
            end

          Training.train(compiled, train_dataset, training_opts)
        end

      other ->
        {:error, "unsupported training backend: #{inspect(other)}"}
    end
  end

  defp exburn_compile_opts(opts, task) do
    default_loss = if task == :regression, do: :mse, else: :cross_entropy

    [
      loss: Keyword.get(opts, :loss, default_loss),
      optimizer: Keyword.get(opts, :exburn_optimizer, :adam)
    ]
    |> Keyword.merge(Keyword.get(opts, :model_options, []))
  end

  defp run_trained_model(%Model{backend: :axon, model: {graph, params}}, input) do
    with :ok <- ensure_loaded(:axon) do
      {:ok, Axon.predict(graph, params, input)}
    end
  rescue
    e -> {:error, Exception.message(e)}
  end

  defp run_trained_model(%Model{backend: :exburn, model: model}, input) do
    with :ok <- ensure_exburn() do
      case Dala.ML.Burn.predict(model, input) do
        {:ok, output} -> {:ok, output}
        {:error, reason} -> {:error, format_reason(reason)}
      end
    end
  rescue
    e -> {:error, Exception.message(e)}
  end

  defp run_trained_model(%Model{backend: backend}, _input) do
    {:error, "unsupported trained model backend: #{inspect(backend)}"}
  end

  defp decode_prediction(%Model{task: :regression}, output) do
    value =
      output
      |> Nx.squeeze()
      |> to_number()

    {:ok, %{value: value}}
  rescue
    e -> {:error, "failed to decode regression prediction: #{Exception.message(e)}"}
  end

  defp decode_prediction(%Model{classes: classes} = model, output) when is_list(classes) do
    probs = output |> prediction_logits() |> softmax() |> Nx.to_flat_list()
    labels = classes

    scores =
      labels
      |> Enum.zip(probs)
      |> Map.new(fn {label, prob} -> {label, prob} end)

    {label, confidence} =
      Enum.max_by(Enum.zip(labels, probs), fn {_label, prob} -> prob end, fn -> {nil, 0.0} end)

    if label == nil and model.task == :classification do
      {:error, "model has no classes to decode prediction"}
    else
      {:ok, %{label: label, confidence: confidence, scores: scores}}
    end
  rescue
    e -> {:error, "failed to decode classification prediction: #{Exception.message(e)}"}
  end

  defp decode_prediction(_model, output), do: {:ok, output}

  defp prediction_logits(tensor) do
    case Nx.shape(tensor) do
      {_batch, _classes} -> tensor[0]
      {_classes} -> tensor
      shape -> Nx.reshape(tensor, {elem(shape, tuple_size(shape) - 1)})
    end
  end

  defp softmax(logits) do
    max = Nx.reduce_max(logits)
    exps = Nx.exp(Nx.subtract(logits, max))
    Nx.divide(exps, Nx.sum(exps))
  end

  defp compute_metrics(%Model{task: :regression}, output, targets, opts) do
    preds = output |> Nx.squeeze() |> Nx.as_type(:f32)
    targets = targets |> Nx.squeeze() |> Nx.as_type(:f32)

    with {:ok, names} <- requested_metrics(opts, :regression) do
      metrics =
        Enum.reduce(names, %{}, fn
          :mse, acc -> Map.put(acc, :mse, mse(preds, targets))
          :mae, acc -> Map.put(acc, :mae, mae(preds, targets))
        end)

      {:ok, metrics}
    end
  rescue
    e -> {:error, "failed to compute regression metrics: #{Exception.message(e)}"}
  end

  defp compute_metrics(%Model{task: :classification} = model, output, targets, opts) do
    with {:ok, names} <- requested_metrics(opts, :classification) do
      metrics =
        Enum.reduce(names, %{}, fn
          :accuracy, acc -> Map.put(acc, :accuracy, accuracy(output, targets, model.classes))
        end)

      {:ok, metrics}
    end
  rescue
    e -> {:error, "failed to compute classification metrics: #{Exception.message(e)}"}
  end

  defp requested_metrics(opts, task) do
    defaults = if task == :regression, do: [:mse], else: [:accuracy]
    metrics = Keyword.get(opts, :metrics, defaults) |> List.wrap()

    Enum.reduce_while(metrics, {:ok, []}, fn metric, {:ok, acc} ->
      case normalize_metric(metric, task) do
        {:ok, normalized} -> {:cont, {:ok, acc ++ [normalized]}}
        {:error, reason} -> {:halt, {:error, reason}}
      end
    end)
  end

  defp normalize_metric(metric, :classification) when metric in [:accuracy, "accuracy"],
    do: {:ok, :accuracy}

  defp normalize_metric(metric, :regression)
       when metric in [:mse, "mse", :mean_squared_error, "mean_squared_error"], do: {:ok, :mse}

  defp normalize_metric(metric, :regression)
       when metric in [:mae, "mae", :mean_absolute_error, "mean_absolute_error"], do: {:ok, :mae}

  defp normalize_metric(metric, task),
    do: {:error, "unsupported #{task} metric: #{inspect(metric)}"}

  defp accuracy(output, targets, _classes) do
    preds = output |> Nx.argmax(axis: 1)
    targets = targets |> Nx.as_type(:s64) |> Nx.squeeze()
    Nx.equal(preds, targets) |> Nx.mean() |> Nx.to_number()
  end

  defp mse(preds, targets),
    do: preds |> Nx.subtract(targets) |> Nx.pow(2) |> Nx.mean() |> Nx.to_number()

  defp mae(preds, targets),
    do: preds |> Nx.subtract(targets) |> Nx.abs() |> Nx.mean() |> Nx.to_number()

  # ---------------------------------------------------------------------------
  # Source resolution / splitting
  # ---------------------------------------------------------------------------

  defp detect_modality(data, opts) do
    case Keyword.get(opts, :modality) do
      modality when modality in [:tabular, :text, :vision] -> {:ok, modality}
      nil -> infer_modality(data)
      other -> {:error, "unsupported modality: #{inspect(other)}"}
    end
  end

  defp infer_modality({tag, _}) when tag in [:csv, :json, :jsonl], do: {:ok, :tabular}

  defp infer_modality(data) when is_binary(data) do
    cond do
      File.dir?(data) ->
        {:ok, :vision}

      true ->
        {:error,
         "ambiguous string input; pass :modality or use fit_text/2, fit_tabular/2, or fit_vision/2"}
    end
  end

  defp infer_modality([%{} | _]), do: {:ok, :tabular}

  defp infer_modality([{a, b} | _])
       when is_binary(a) and (is_binary(b) or is_atom(b) or is_number(b)), do: {:ok, :text}

  defp infer_modality([{_a, b} | _]) when is_binary(b) or is_atom(b) or is_number(b),
    do: {:ok, :vision}

  defp infer_modality([]), do: {:error, "cannot infer modality from empty data"}
  defp infer_modality(other), do: {:error, "cannot infer modality from input: #{inspect(other)}"}

  defp resolve_tabular_source(records) when is_list(records), do: Unstructured.from_maps(records)
  defp resolve_tabular_source({:csv, source}), do: Unstructured.from_csv(source)
  defp resolve_tabular_source({:json, source}), do: Unstructured.from_json(source)
  defp resolve_tabular_source({:jsonl, source}), do: Unstructured.from_jsonl(source)

  defp resolve_tabular_source(source) when is_binary(source) do
    cond do
      File.regular?(source) ->
        case Path.extname(source) |> String.downcase() do
          ".csv" ->
            Unstructured.from_csv(source)

          ".json" ->
            Unstructured.from_json(source)

          ".jsonl" ->
            Unstructured.from_jsonl(source)

          _ ->
            {:error,
             "unsupported tabular file extension for #{source}; use a tagged source tuple"}
        end

      true ->
        {:error,
         "tabular source must be records, a tagged source tuple, or a supported file path"}
    end
  end

  defp resolve_tabular_source(other),
    do: {:error, "unsupported tabular source: #{inspect(other)}"}

  defp resolve_text_source(pairs, _opts) when is_list(pairs), do: normalize_text_pairs(pairs)
  defp resolve_text_source({:csv, source}, opts), do: csv_text_pairs(source, opts)
  defp resolve_text_source({:jsonl, source}, opts), do: jsonl_text_pairs(source, opts)

  defp resolve_text_source(source, opts) when is_binary(source) do
    if File.regular?(source) do
      case Path.extname(source) |> String.downcase() do
        ".csv" ->
          csv_text_pairs(source, opts)

        ".jsonl" ->
          jsonl_text_pairs(source, opts)

        _ ->
          {:error,
           "unsupported text file extension for #{source}; use {:csv, ...} or {:jsonl, ...}"}
      end
    else
      {:error, "text source must be labeled pairs or a tagged/file source"}
    end
  end

  defp resolve_text_source(other, _opts),
    do: {:error, "unsupported text source: #{inspect(other)}"}

  defp normalize_text_pairs(pairs) do
    pairs = Enum.to_list(pairs)

    if pairs == [] do
      {:error, "cannot build a text dataset from an empty pair list"}
    else
      pairs
      |> Enum.with_index(1)
      |> Enum.reduce_while({:ok, []}, fn
        {{text, label}, _index}, {:ok, acc} when is_binary(text) ->
          {:cont, {:ok, [{text, normalize_label(label)} | acc]}}

        {other, index}, _acc ->
          {:halt, {:error, "text pair #{index} must be {text, label}, got: #{inspect(other)}"}}
      end)
      |> case do
        {:ok, normalized} -> {:ok, Enum.reverse(normalized)}
        error -> error
      end
    end
  end

  defp csv_text_pairs(source, opts) do
    text_field = Keyword.get(opts, :text_field, "text")
    label_field = Keyword.get(opts, :label_field, "label")

    with {:ok, records} <- Unstructured.from_csv(source) do
      records
      |> Enum.with_index(1)
      |> Enum.reduce_while({:ok, []}, fn {record, index}, {:ok, acc} ->
        text = Map.get(record, text_field)
        label = Map.get(record, label_field)

        cond do
          not is_binary(text) or String.trim(text) == "" ->
            {:halt, {:error, "CSV row #{index} missing text field #{inspect(text_field)}"}}

          is_nil(label) or label == "" ->
            {:halt, {:error, "CSV row #{index} missing label field #{inspect(label_field)}"}}

          true ->
            {:cont, {:ok, [{text, normalize_label(label)} | acc]}}
        end
      end)
      |> case do
        {:ok, []} -> {:error, "text CSV contains no data rows"}
        {:ok, pairs} -> {:ok, Enum.reverse(pairs)}
        error -> error
      end
    end
  end

  defp jsonl_text_pairs(source, opts) do
    text_field = Keyword.get(opts, :text_field, "text")
    label_field = Keyword.get(opts, :label_field, "label")

    with {:ok, records} <- Unstructured.from_jsonl(source) do
      records
      |> Enum.with_index(1)
      |> Enum.reduce_while({:ok, []}, fn {record, index}, {:ok, acc} ->
        text = Map.get(record, text_field)
        label = Map.get(record, label_field)

        cond do
          not is_binary(text) or String.trim(text) == "" ->
            {:halt, {:error, "JSONL line #{index} missing text field #{inspect(text_field)}"}}

          is_nil(label) ->
            {:halt, {:error, "JSONL line #{index} missing label field #{inspect(label_field)}"}}

          true ->
            {:cont, {:ok, [{text, normalize_label(label)} | acc]}}
        end
      end)
      |> case do
        {:ok, []} -> {:error, "text JSONL contains no records"}
        {:ok, pairs} -> {:ok, Enum.reverse(pairs)}
        error -> error
      end
    end
  end

  defp resolve_vision_source(source, opts) when is_binary(source) do
    Vision.pairs_from_directory(source, opts)
  end

  defp resolve_vision_source(pairs, opts) when is_list(pairs) do
    pairs = Enum.to_list(pairs)

    if pairs == [] do
      {:error, "cannot build an image dataset from an empty pair list"}
    else
      classes = Keyword.get(opts, :classes) || infer_vision_classes(pairs)
      {:ok, Enum.map(pairs, fn {source, label} -> {source, label} end), classes}
    end
  end

  defp resolve_vision_source(other, _opts),
    do: {:error, "unsupported vision source: #{inspect(other)}"}

  defp infer_vision_classes(pairs) do
    labels = Enum.map(pairs, fn {_source, label} -> label end)

    cond do
      Enum.all?(labels, &is_integer/1) ->
        labels |> Enum.uniq() |> Enum.sort() |> Enum.map(&Integer.to_string/1)

      true ->
        labels |> Enum.map(&normalize_label/1) |> Enum.uniq() |> Enum.sort()
    end
  end

  defp split_pairs(pairs, opts) do
    val_split = Keyword.get(opts, :val_split, 0.2)
    seed = Keyword.get(opts, :seed, 0)
    n = length(pairs)

    indices =
      if Keyword.get(opts, :shuffle, true),
        do: Dataset.shuffled_indices(n, seed),
        else: Enum.to_list(0..(n - 1)//1)

    n_val = min(round(n * val_split), n)
    n_train = n - n_val
    {train_idx, val_idx} = Enum.split(indices, n_train)
    train = Enum.map(train_idx, &Enum.at(pairs, &1))
    val = Enum.map(val_idx, &Enum.at(pairs, &1))
    {:ok, train, val}
  end

  # ---------------------------------------------------------------------------
  # Utilities
  # ---------------------------------------------------------------------------

  defp ensure_training_deps(opts) do
    if Keyword.get(opts, :setup, true), do: Dala.ML.setup()

    cond do
      not Code.ensure_loaded?(Nx) ->
        {:error, "Nx is required. Add {:nx, \"~> 0.10\"} to your deps."}

      not Code.ensure_loaded?(Axon) ->
        {:error, "Axon is required. Add {:axon, \"~> 0.8\"} to your deps."}

      true ->
        :ok
    end
  end

  defp ensure_exburn do
    if Code.ensure_loaded?(Dala.ML.Burn) and Dala.ML.Burn.available?() do
      :ok
    else
      {:error, "ExBurn is not available. Add {:ex_burn, \"~> 0.5\"} to your deps."}
    end
  end

  defp ensure_loaded(:axon) do
    if Code.ensure_loaded?(Axon) and Code.ensure_loaded?(Nx) do
      :ok
    else
      {:error,
       "Axon/Nx is not available. Add {:axon, \"~> 0.8\"} and {:nx, \"~> 0.10\"} to your deps."}
    end
  end

  defp fetch_preprocessing(%Model{preprocessing: preprocessing}, key)
       when is_map(preprocessing) do
    case Map.fetch(preprocessing, key) do
      {:ok, value} -> {:ok, value}
      :error -> {:error, "trained model is missing preprocessing key #{inspect(key)}"}
    end
  end

  defp fetch_preprocessing(_model, key),
    do: {:error, "trained model is missing preprocessing key #{inspect(key)}"}

  defp get_preprocessing(%Model{preprocessing: preprocessing}, key, default)
       when is_map(preprocessing) do
    Map.get(preprocessing, key, default)
  end

  defp get_preprocessing(_model, _key, default), do: default

  defp maybe_put(list, _key, nil), do: list
  defp maybe_put(list, key, value), do: Keyword.put(list, key, value)

  defp to_number(tensor) when is_struct(tensor, Nx.Tensor),
    do: tensor |> Nx.squeeze() |> Nx.to_number()

  defp to_number(number) when is_number(number), do: number

  defp normalize_label(label) when is_binary(label), do: label
  defp normalize_label(label) when is_atom(label) and not is_nil(label), do: Atom.to_string(label)
  defp normalize_label(label) when is_number(label), do: to_string(label)
  defp normalize_label(label), do: inspect(label)

  defp to_string_safe(nil), do: nil
  defp to_string_safe(value) when is_binary(value), do: value
  defp to_string_safe(value) when is_atom(value), do: Atom.to_string(value)
  defp to_string_safe(value), do: to_string(value)

  defp format_reason(reason) do
    cond do
      is_binary(reason) -> reason
      is_atom(reason) -> Atom.to_string(reason)
      is_exception(reason) -> Exception.message(reason)
      true -> inspect(reason)
    end
  end
end
