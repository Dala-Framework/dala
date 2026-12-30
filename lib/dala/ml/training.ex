defmodule Dala.ML.Training do
  @compile {:no_warn_undefined, [Axon, Axon.Loop, Axon.Losses, Polaris.Optimizers, Nx]}

  @moduledoc """
  On-device training support for Dala ML.

  Provides a unified `train/3` entry point that dispatches between Axon and
  ExBurn models, plus fine-tuning, evaluation, parameter persistence, and
  checkpointing helpers. Datasets can be passed as `%Dala.ML.Dataset{}` values
  or legacy `{inputs, targets}` tensor tuples.

  ## Usage

      model =
        Axon.input("input", shape: {nil, 784})
        |> Axon.dense(128, activation: :relu)
        |> Axon.dense(10, activation: :softmax)

      {init_fn, _predict_fn} = Axon.build(model)
      params = init_fn.(Nx.template({1, 784}, :f32), %{})

      {:ok, result} =
        Dala.ML.Training.train({model, params}, {train_data, train_labels},
          epochs: 5,
          batch_size: 32,
          learning_rate: 0.001,
          progress: fn epoch, metrics ->
            IO.puts("Epoch \#{epoch}: loss=\#{metrics.loss}")
          end
        )
  """

  alias Dala.ML.Dataset

  @doc """
  Fine-tunes a model on-device with progress reporting.

  Kept for backward compatibility; accepts either a `%Dala.ML.Dataset{}` or a
  `{inputs, targets}` tensor tuple.

  ## Options

  - `:epochs` — Number of training epochs (default: 5)
  - `:batch_size` — Mini-batch size (default: 32)
  - `:learning_rate` — Optimizer learning rate (default: 0.001)
  - `:optimizer` — Optimizer function (default: `Polaris.Optimizers.adam/1`)
  - `:loss` — Loss function (default: `:categorical_cross_entropy`)
  - `:progress` — Callback `(epoch, loss) -> :ok` (default: no-op)
  - `:validation_data` — `{val_data, val_labels}` tuple or dataset for eval
  - `:shuffle` — Shuffle batches each run (default: true)
  - `:seed` — Seed for batch shuffling (default: 0)
  """
  @spec fine_tune(term(), term(), {term(), term()} | Dataset.t(), keyword()) ::
          {:ok, term()} | {:error, term()}
  def fine_tune(model, params, data, opts \\ []) do
    if not Code.ensure_loaded?(Axon) do
      {:error, :axon_not_available}
    else
      do_fine_tune(model, params, data, opts)
    end
  end

  defp do_fine_tune(model, params, data, opts) do
    try do
      epochs = Keyword.get(opts, :epochs, 5)
      batch_size = Keyword.get(opts, :batch_size, 32)
      lr = Keyword.get(opts, :learning_rate, 0.001)
      progress_fn = Keyword.get(opts, :progress, fn _, _ -> :ok end)
      loss_fn = Keyword.get(opts, :loss, :categorical_cross_entropy)
      optimizer = Keyword.get_lazy(opts, :optimizer, fn -> default_optimizer(lr) end)
      seed = Keyword.get(opts, :seed, 0)
      shuffle = Keyword.get(opts, :shuffle, true)

      dataset = to_dataset!(data)
      batches = training_batches(dataset, batch_size: batch_size, shuffle: shuffle, seed: seed)

      loop =
        model
        |> Axon.Loop.trainer(loss_fn, optimizer, log: 0)
        |> Axon.Loop.handle_event(:epoch_completed, fn state ->
          epoch = state.epoch + 1
          progress_fn.(epoch, state_loss(state))
          {:continue, state}
        end)

      result = Axon.Loop.run(loop, batches, params, epochs: epochs, strict?: false)
      {:ok, result}
    rescue
      e -> {:error, Exception.message(e)}
    end
  end

  @doc """
  Trains a model using the unified training entry point.

  Accepts an Axon graph, an `{axon_graph, params}` tuple, an Axon model state
  with a `:graph` option, or an `%{__struct__: ExBurn.Model}`. Returns `{:ok, result}` where
  `result` contains `:backend`, `:model`, `:history`, and `:metrics`.

  ## Options

  - `:epochs` — Number of training epochs (default: 5)
  - `:batch_size` — Mini-batch size (default: 32)
  - `:learning_rate` — Optimizer learning rate for Axon (default: 0.001)
  - `:optimizer` — Axon optimizer function (default: Adam with learning rate)
  - `:loss` — Loss function or atom; defaults based on task (classification
    uses a logits-compatible categorical cross-entropy adapter)
  - `:task` — `:classification` or `:regression` (inferred when omitted)
  - `:validation_data` — Validation dataset or `{inputs, targets}` tuple
  - `:progress` — Callback `(epoch, metrics_map) -> :ok`
  - `:callbacks` — Extra ExBurn callbacks
  - `:shuffle` — Shuffle batches (default: true)
  - `:seed` — Seed for shuffling (default: 0)
  """
  @spec train(term(), {term(), term()} | Dataset.t(), keyword()) ::
          {:ok, map()} | {:error, term()}
  def train(model, data, opts \\ []) do
    try do
      cond do
        exburn_model?(model) ->
          train_exburn(model, data, opts)

        axon_graph?(model) ->
          train_axon(model, nil, data, opts)

        axon_graph_tuple?(model) ->
          {graph, params} = model
          train_axon(graph, params, data, opts)

        axon_model_state?(model) ->
          train_from_model_state(model, data, opts)

        true ->
          {:error, "Unsupported model type: #{inspect(model)}"}
      end
    rescue
      e in UndefinedFunctionError ->
        {:error, "Dependency not available: #{inspect(e.module)}"}

      e ->
        {:error, Exception.message(e)}
    end
  end

  @doc """
  Evaluates a model on validation data.

  Returns `{:ok, metrics_map}` containing the requested metrics as scalar
  numbers, or `{:error, reason}` on failure.

  ## Options

  - `:metrics` — List of metrics to compute (default: `[:accuracy]`)
  - `:batch_size` — Evaluation batch size (default: 32)
  """
  @spec evaluate(term(), term(), {term(), term()} | Dataset.t(), keyword()) ::
          {:ok, map()} | {:error, term()}
  def evaluate(model, params, data, opts \\ [])

  def evaluate(model, _params, data, opts)
      when is_map(model) and is_struct(model, ExBurn.Model) do
    if not Code.ensure_loaded?(ExBurn) do
      {:error, :exburn_not_available}
    else
      do_evaluate_exburn(model, data, opts)
    end
  end

  def evaluate(model, params, data, opts) do
    if not Code.ensure_loaded?(Axon) do
      {:error, :axon_not_available}
    else
      do_evaluate_axon(model, params, data, opts)
    end
  end

  defp do_evaluate_axon(model, params, data, opts) do
    try do
      metrics = Keyword.get(opts, :metrics, [:accuracy])
      batch_size = Keyword.get(opts, :batch_size, 32)
      dataset = to_dataset!(data)
      batches = training_batches(dataset, batch_size: batch_size, shuffle: false, seed: 0)

      loop =
        model
        |> Axon.Loop.evaluator()
        |> attach_metrics(metrics)

      state = Axon.Loop.run(loop, batches, params, epochs: 1, strict?: false)
      raw_metrics = Map.get(state.metrics, 0, state.metrics)

      {:ok, extract_requested_metrics(raw_metrics, metrics)}
    rescue
      e -> {:error, Exception.message(e)}
    end
  end

  defp do_evaluate_exburn(model, data, opts) do
    try do
      metrics = Keyword.get(opts, :metrics, [:accuracy])
      dataset = to_dataset!(data)
      track_accuracy = accuracy_requested?(metrics)

      result =
        Dala.ML.Burn.evaluate(model, Dataset.to_tuple(dataset), track_accuracy: track_accuracy)

      {loss, accuracy} =
        case result do
          {loss, accuracy} -> {loss, accuracy}
          loss -> {loss, nil}
        end

      available = %{loss: loss}
      available = if accuracy != nil, do: Map.put(available, :accuracy, accuracy), else: available
      build_exburn_metrics(metrics, available)
    rescue
      e -> {:error, Exception.message(e)}
    end
  end

  @doc """
  Saves a training checkpoint containing model data, backend type, and metadata.
  """
  @spec save_checkpoint(Path.t(), term(), map()) :: :ok | {:error, term()}
  def save_checkpoint(path, model, metadata \\ %{}) when is_map(metadata) do
    payload = %{
      version: 1,
      backend: backend_for(model),
      model: model,
      metadata: metadata
    }

    binary = :erlang.term_to_binary(payload, [:compressed])

    case File.write(path, binary) do
      :ok -> :ok
      {:error, reason} -> {:error, format_error(reason)}
    end
  rescue
    e -> {:error, Exception.message(e)}
  end

  @doc """
  Loads a training checkpoint saved with `save_checkpoint/3`.
  """
  @spec load_checkpoint(Path.t()) :: {:ok, map()} | {:error, term()}
  def load_checkpoint(path) do
    case File.read(path) do
      {:ok, binary} -> decode_checkpoint(binary)
      {:error, reason} -> {:error, format_error(reason)}
    end
  end

  defp decode_checkpoint(binary) do
    payload = :erlang.binary_to_term(binary)
    validate_checkpoint(payload)
  rescue
    e -> {:error, "Invalid checkpoint: #{Exception.message(e)}"}
  end

  defp validate_checkpoint(%{version: 1, backend: backend, model: model, metadata: metadata}) do
    if is_map(metadata) do
      {:ok, %{version: 1, backend: backend, model: model, metadata: metadata}}
    else
      {:error, "Invalid checkpoint format"}
    end
  end

  defp validate_checkpoint(%{version: version}) when version != 1 do
    {:error, "Unsupported checkpoint version: #{inspect(version)}"}
  end

  defp validate_checkpoint(_payload), do: {:error, "Invalid checkpoint format"}

  @doc """
  Saves model parameters to a file for later loading.
  """
  @spec save_params(term(), String.t()) :: :ok | {:error, term()}
  def save_params(params, path) do
    binary = :erlang.term_to_binary(params)
    File.write(path, binary)
  rescue
    e -> {:error, Exception.message(e)}
  end

  @doc """
  Loads model parameters from a file.
  """
  @spec load_params(String.t()) :: {:ok, term()} | {:error, term()}
  def load_params(path) do
    case File.read(path) do
      {:ok, binary} ->
        params = :erlang.binary_to_term(binary)
        {:ok, params}

      {:error, reason} ->
        {:error, format_error(reason)}
    end
  end

  # ── Unified dispatchers ──────────────────────────────────────────

  defp exburn_model?(model), do: is_struct(model, ExBurn.Model)
  defp axon_graph?(model), do: is_struct(model, Axon)
  defp axon_model_state?(model), do: is_struct(model, Axon.ModelState)

  defp axon_graph_tuple?({graph, _params}), do: is_struct(graph, Axon)
  defp axon_graph_tuple?(_other), do: false

  defp train_from_model_state(model_state, data, opts) do
    graph = Keyword.get(opts, :graph) || Keyword.get(opts, :model)

    if graph == nil do
      {:error,
       "Training from an Axon.ModelState requires an Axon graph; pass {graph, model_state} " <>
         "or use the :graph option"}
    else
      train_axon(graph, model_state, data, opts)
    end
  end

  defp train_axon(graph, params, data, opts) do
    if not Code.ensure_loaded?(Axon) do
      {:error, :axon_not_available}
    else
      do_train_axon(graph, params, data, opts)
    end
  end

  defp do_train_axon(graph, params, data, opts) do
    try do
      dataset = to_dataset!(data)
      epochs = Keyword.get(opts, :epochs, 5)
      batch_size = Keyword.get(opts, :batch_size, 32)
      lr = Keyword.get(opts, :learning_rate, 0.001)
      optimizer = Keyword.get_lazy(opts, :optimizer, fn -> default_optimizer(lr) end)
      loss = Keyword.get_lazy(opts, :loss, fn -> default_loss(dataset, opts) end)
      seed = Keyword.get(opts, :seed, 0)
      shuffle = Keyword.get(opts, :shuffle, true)

      batches = training_batches(dataset, batch_size: batch_size, shuffle: shuffle, seed: seed)

      {:ok, agent} = Agent.start_link(fn -> [] end)

      try do
        loop =
          graph
          |> Axon.Loop.trainer(loss, optimizer, log: 0)
          |> attach_validation(
            Keyword.get(opts, :validation_data),
            graph,
            batch_size: batch_size,
            shuffle: false,
            seed: seed
          )
          |> Axon.Loop.handle_event(:epoch_completed, fn state ->
            epoch = state.epoch + 1

            metrics =
              state.metrics
              |> normalize_metrics()
              |> Map.put(:epoch, epoch)
              |> Map.put(:loss, state_loss(state))

            Agent.update(agent, fn history -> [metrics | history] end)
            invoke_progress(Keyword.get(opts, :progress), epoch, metrics)
            {:continue, state}
          end)

        state = Axon.Loop.run(loop, batches, params || %{}, epochs: epochs, strict?: false)
        history = Agent.get(agent, &Enum.reverse/1)
        trained_model = {graph, extract_model_state(state)}
        final_metrics = last_metrics(history)

        {:ok, %{backend: :axon, model: trained_model, history: history, metrics: final_metrics}}
      after
        Agent.stop(agent)
      end
    rescue
      e -> {:error, Exception.message(e)}
    end
  end

  defp attach_validation(loop, nil, _graph, _batch_opts), do: loop

  defp attach_validation(loop, validation_data, graph, batch_opts) do
    validation_batches =
      validation_data
      |> to_dataset!()
      |> training_batches(batch_opts)

    Axon.Loop.validate(loop, graph, validation_batches)
  end

  defp train_exburn(model, data, opts) do
    if not Code.ensure_loaded?(ExBurn) do
      {:error, :exburn_not_available}
    else
      do_train_exburn(model, data, opts)
    end
  end

  defp do_train_exburn(model, data, opts) do
    try do
      dataset = to_dataset!(data)
      progress = Keyword.get(opts, :progress)
      user_callbacks = Keyword.get(opts, :callbacks, [])
      {:ok, agent} = Agent.start_link(fn -> [] end)

      try do
        history_callback = fn metrics ->
          epoch = normalize_epoch(Map.get(metrics, :epoch) || Map.get(metrics, "epoch"))

          clean_metrics =
            metrics
            |> Map.delete(:model)
            |> normalize_metrics()
            |> Map.put(:epoch, epoch)

          Agent.update(agent, fn history -> [clean_metrics | history] end)
          invoke_progress(progress, epoch, clean_metrics)
          metrics
        end

        fit_opts =
          opts
          |> Keyword.drop([
            :progress,
            :task,
            :metrics,
            :learning_rate,
            :optimizer,
            :loss,
            :seed,
            :graph,
            :model
          ])
          |> Keyword.put(:callbacks, user_callbacks ++ [history_callback])
          |> normalize_validation_opt()

        trained = Dala.ML.Burn.fit(model, Dataset.to_tuple(dataset), fit_opts)
        history = Agent.get(agent, &Enum.reverse/1)
        final_metrics = last_metrics(history)

        {:ok, %{backend: :exburn, model: trained, history: history, metrics: final_metrics}}
      after
        Agent.stop(agent)
      end
    rescue
      e -> {:error, Exception.message(e)}
    end
  end

  defp normalize_validation_opt(opts) do
    case Keyword.fetch(opts, :validation_data) do
      {:ok, nil} ->
        opts

      {:ok, validation_data} ->
        Keyword.put(
          opts,
          :validation_data,
          validation_data |> to_dataset!() |> Dataset.to_tuple()
        )

      :error ->
        opts
    end
  end

  # ── Helpers ──────────────────────────────────────────────────────

  defp to_dataset!(%Dataset{} = dataset), do: dataset
  defp to_dataset!({inputs, targets}), do: Dataset.new(inputs, targets)

  defp to_dataset!(other) do
    raise ArgumentError,
          "expected a Dala.ML.Dataset or {inputs, targets} tuple, got: #{inspect(other)}"
  end

  defp training_batches(dataset, opts) do
    dataset
    |> Dataset.batch(
      batch_size: Keyword.get(opts, :batch_size, 32),
      shuffle: Keyword.get(opts, :shuffle, true),
      seed: Keyword.get(opts, :seed, 0)
    )
    |> Enum.to_list()
  end

  defp default_optimizer(lr) do
    Polaris.Optimizers.adam(learning_rate: lr)
  end

  defp default_loss(%Dataset{targets: targets} = dataset, opts) do
    task = Keyword.get(opts, :task) || Map.get(dataset.metadata, :task) || infer_task(targets)

    if task == :regression do
      :mean_squared_error
    else
      sparse = sparse_targets?(targets)

      fn y_true, y_pred ->
        Axon.Losses.categorical_cross_entropy(y_true, y_pred,
          reduction: :mean,
          sparse: sparse,
          from_logits: true
        )
      end
    end
  end

  defp infer_task(targets) do
    {type, _bits} = Nx.type(targets)
    shape = Nx.shape(targets)

    cond do
      type in [:s, :u] -> :classification
      tuple_size(shape) == 2 and elem(shape, 1) == 1 -> :regression
      true -> :classification
    end
  end

  defp sparse_targets?(targets) do
    {type, _bits} = Nx.type(targets)
    tuple_size(Nx.shape(targets)) == 1 and type in [:s, :u]
  end

  defp attach_metrics(loop, metrics) do
    Enum.reduce(metrics, loop, fn
      metric, acc when is_atom(metric) ->
        Axon.Loop.metric(acc, metric)

      {name, metric}, acc ->
        Axon.Loop.metric(acc, metric, name)

      other, _acc ->
        raise ArgumentError,
              "invalid metric #{inspect(other)}; expected an atom or {name, metric}"
    end)
  end

  defp extract_requested_metrics(raw_metrics, requested) do
    Map.new(requested, fn descriptor ->
      {result_key, raw_key} = descriptor_keys(descriptor)
      {result_key, fetch_metric_value(raw_metrics, raw_key, result_key)}
    end)
  end

  defp descriptor_keys(metric) when is_atom(metric), do: {metric, Atom.to_string(metric)}
  defp descriptor_keys({name, _metric}), do: {name, name}

  defp fetch_metric_value(metrics, raw_key, result_key) do
    cond do
      Map.has_key?(metrics, raw_key) ->
        scalar_value(Map.get(metrics, raw_key))

      Map.has_key?(metrics, result_key) ->
        scalar_value(Map.get(metrics, result_key))

      Map.has_key?(metrics, to_string(raw_key)) ->
        scalar_value(Map.get(metrics, to_string(raw_key)))

      true ->
        nil
    end
  end

  defp accuracy_requested?(metrics) do
    Enum.any?(metrics, fn
      metric when is_atom(metric) -> metric == :accuracy
      {"accuracy", _metric} -> true
      {:accuracy, _metric} -> true
      _other -> false
    end)
  end

  defp build_exburn_metrics(metrics, available) do
    Enum.reduce_while(metrics, {:ok, %{}}, fn descriptor, {:ok, acc} ->
      {result_key, metric_key} = exburn_descriptor_keys(descriptor)

      case Map.fetch(available, metric_key) do
        {:ok, value} ->
          {:cont, {:ok, Map.put(acc, result_key, value)}}

        :error ->
          {:halt, {:error, "Unsupported ExBurn evaluation metric: #{inspect(descriptor)}"}}
      end
    end)
  end

  defp exburn_descriptor_keys(metric) when is_atom(metric), do: {metric, metric}

  defp exburn_descriptor_keys({name, metric}) when is_atom(metric) do
    {name, metric}
  end

  defp exburn_descriptor_keys(descriptor), do: {descriptor, descriptor}

  defp normalize_metrics(metrics) when is_map(metrics) do
    Map.new(metrics, fn {key, value} ->
      {normalize_metric_key(key), scalar_value(value)}
    end)
  end

  defp normalize_metric_key(key) when is_atom(key), do: key
  defp normalize_metric_key("loss"), do: :loss
  defp normalize_metric_key("accuracy"), do: :accuracy
  defp normalize_metric_key("validation_loss"), do: :val_loss
  defp normalize_metric_key("validation_accuracy"), do: :val_accuracy
  defp normalize_metric_key("val_loss"), do: :val_loss
  defp normalize_metric_key("val_accuracy"), do: :val_accuracy

  defp normalize_metric_key("validation_" <> rest) do
    existing_atom_or_string("val_" <> rest)
  end

  defp normalize_metric_key(key) when is_binary(key) do
    existing_atom_or_string(key)
  end

  defp normalize_metric_key(key), do: key

  defp existing_atom_or_string(name) do
    String.to_existing_atom(name)
  rescue
    ArgumentError -> name
  end

  defp scalar_value(%{__struct__: Nx.Tensor} = tensor) do
    if Nx.size(tensor) == 1 do
      Nx.to_number(tensor)
    else
      Nx.to_list(tensor)
    end
  end

  defp scalar_value(value), do: value

  defp state_loss(state) do
    case Map.get(state, :step_state) do
      %{loss: loss} -> scalar_value(loss)
      _other -> metric_value(state.metrics, "loss", :loss, 0.0)
    end
  end

  defp metric_value(metrics, key, alt_key, fallback) do
    value =
      cond do
        Map.has_key?(metrics, key) -> Map.get(metrics, key)
        Map.has_key?(metrics, alt_key) -> Map.get(metrics, alt_key)
        true -> fallback
      end

    scalar_value(value)
  end

  defp invoke_progress(nil, _epoch, _metrics), do: :ok

  defp invoke_progress(progress, epoch, metrics) when is_function(progress, 2) do
    _ = progress.(epoch, metrics)
    :ok
  end

  defp invoke_progress(progress, _epoch, _metrics) do
    raise ArgumentError,
          "progress callback must be a function of arity 2, got: #{inspect(progress)}"
  end

  defp last_metrics([]), do: %{}

  defp last_metrics(history) do
    history
    |> List.last()
    |> Map.delete(:epoch)
  end

  defp normalize_epoch(epoch) when is_integer(epoch), do: epoch
  defp normalize_epoch(_epoch), do: 0

  defp extract_model_state(%{step_state: %{model_state: model_state}}), do: model_state
  defp extract_model_state(state), do: Map.get(state, :step_state)

  defp backend_for(model) do
    cond do
      is_struct(model, ExBurn.Model) -> :exburn
      is_struct(model, Axon) or is_struct(model, Axon.ModelState) -> :axon
      match?({_, _}, model) -> :axon
      true -> :unknown
    end
  end

  defp format_error(reason) when is_atom(reason), do: Atom.to_string(reason)
  defp format_error(reason) when is_binary(reason), do: reason
  defp format_error(reason), do: Exception.message(reason)
end
