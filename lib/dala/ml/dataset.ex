defmodule Dala.ML.Dataset do
  @compile {:no_warn_undefined, [Nx]}

  @moduledoc """
  Modality-agnostic supervised dataset for Dala ML.

  A dataset holds input and target tensors plus optional metadata (for example
  class names, vocabularies, or fitted encoder state). It converts directly to
  the `{inputs, targets}` tuple expected by Axon and ExBurn training.

  ## Examples

      dataset = Dala.ML.Dataset.new(Nx.tensor([[1.0], [2.0]]), Nx.tensor([0, 1]))
      Dala.ML.Dataset.stats(dataset)
      #=> %{num_samples: 2, input_shape: {2, 1}, target_shape: {2}, ...}

      {train, validation} =
        dataset
        |> Dala.ML.Dataset.split(val_split: 0.5, seed: 42)
        |> then(&{&1.train, &1.validation})

      batches = Dala.ML.Dataset.batch(train, batch_size: 1)
      Dala.ML.Dataset.to_tuple(validation)
  """

  @type t :: %__MODULE__{
          inputs: Nx.Tensor.t(),
          targets: Nx.Tensor.t(),
          metadata: map()
        }

  defstruct inputs: nil, targets: nil, metadata: %{}

  @doc """
  Creates a dataset from input and target tensors (or tensor-like lists).

  Both tensors must have a leading sample dimension with equal sizes.
  """
  @spec new(Nx.Tensor.t() | list(), Nx.Tensor.t() | list(), map()) :: t()
  def new(inputs, targets, metadata \\ %{}) when is_map(metadata) do
    inputs = to_tensor(inputs)
    targets = to_tensor(targets)

    validate_sample_count!(inputs, targets)

    %__MODULE__{inputs: inputs, targets: targets, metadata: metadata}
  end

  @doc """
  Builds a dataset by stacking `{input, target}` samples into batched tensors.
  """
  @spec from_samples(Enumerable.t(), keyword()) :: t()
  def from_samples(samples, opts \\ []) do
    metadata = Keyword.get(opts, :metadata, %{})
    samples = Enum.to_list(samples)

    if samples == [] do
      raise ArgumentError, "cannot build a dataset from an empty sample list"
    end

    {inputs, targets} =
      samples
      |> Enum.map(fn
        {%{__struct__: Nx.Tensor} = input, %{__struct__: Nx.Tensor} = target} -> {input, target}
        {input, target} -> {Nx.tensor(input), Nx.tensor(target)}
      end)
      |> Enum.unzip()

    new(Nx.stack(inputs), Nx.stack(targets), metadata)
  end

  @doc """
  Converts a `{inputs, targets}` tuple (or dataset) into a dataset.
  """
  @spec from_tuple(t() | {Nx.Tensor.t(), Nx.Tensor.t()}) :: t()
  def from_tuple(%__MODULE__{} = dataset), do: dataset
  def from_tuple({inputs, targets}), do: new(inputs, targets)

  @doc """
  Converts a dataset into the legacy `{inputs, targets}` tensor tuple.
  """
  @spec to_tuple(t()) :: {Nx.Tensor.t(), Nx.Tensor.t()}
  def to_tuple(%__MODULE__{inputs: inputs, targets: targets}), do: {inputs, targets}

  @doc """
  Returns the number of samples (leading dimension size) in the dataset.
  """
  @spec num_samples(t()) :: non_neg_integer()
  def num_samples(%__MODULE__{inputs: inputs, targets: targets}) do
    min(elem(Nx.shape(inputs), 0), elem(Nx.shape(targets), 0))
  end

  @doc """
  Returns summary statistics for the dataset.
  """
  @spec stats(t()) :: map()
  def stats(%__MODULE__{inputs: inputs, targets: targets}) do
    %{
      num_samples: num_samples(%__MODULE__{inputs: inputs, targets: targets}),
      input_shape: Nx.shape(inputs),
      target_shape: Nx.shape(targets),
      input_type: Nx.type(inputs),
      target_type: Nx.type(targets)
    }
  end

  @doc """
  Applies a function to the input tensor.
  """
  @spec map_inputs(t(), (Nx.Tensor.t() -> Nx.Tensor.t())) :: t()
  def map_inputs(%__MODULE__{} = dataset, fun) when is_function(fun, 1) do
    %{dataset | inputs: fun.(dataset.inputs)}
  end

  @doc """
  Applies a function to the target tensor.
  """
  @spec map_targets(t(), (Nx.Tensor.t() -> Nx.Tensor.t())) :: t()
  def map_targets(%__MODULE__{} = dataset, fun) when is_function(fun, 1) do
    %{dataset | targets: fun.(dataset.targets)}
  end

  @doc """
  Returns a deterministic permutation of sample indices for the given seed.

  Uses a local Fisher-Yates pass over an isolated random state, so it never
  mutates the process-wide `:rand` state.
  """
  @spec shuffled_indices(non_neg_integer(), integer()) :: [non_neg_integer()]
  def shuffled_indices(n, seed) when is_integer(n) and n >= 0 and is_integer(seed) do
    case n do
      0 ->
        []

      1 ->
        [0]

      _ ->
        state = :rand.seed_s(:exsss, {seed, seed + 1, seed + 2})

        {arr, _state} =
          Enum.reduce((n - 1)..1//-1, {Map.new(0..(n - 1), &{&1, &1}), state}, fn i,
                                                                                  {arr, state} ->
            {j, state} = :rand.uniform_s(i + 1, state)
            j = j - 1
            vi = Map.fetch!(arr, i)
            vj = Map.fetch!(arr, j)
            {arr |> Map.put(i, vj) |> Map.put(j, vi), state}
          end)

        Enum.map(0..(n - 1), &Map.fetch!(arr, &1))
    end
  end

  @doc """
  Returns a shuffled copy of the dataset.

  ## Options

  - `:seed` — Integer seed for reproducible shuffling
  """
  @spec shuffle(t(), keyword()) :: t()
  def shuffle(%__MODULE__{} = dataset, opts \\ []) do
    seed = Keyword.get(opts, :seed, default_seed())
    take_indices(dataset, shuffled_indices(num_samples(dataset), seed))
  end

  @doc """
  Splits a dataset into train, validation, and test subsets.

  Returns a map `%{train: dataset, validation: dataset | nil, test: dataset | nil}`
  where empty splits are `nil`.

  ## Options

  - `:val_split` — Fraction of samples for validation (default: 0.2)
  - `:test_split` — Fraction of samples for test (default: 0.0)
  - `:shuffle` — Shuffle before splitting (default: true)
  - `:seed` — Integer seed for deterministic splits (default: 0)
  """
  @spec split(t(), keyword()) :: %{
          train: t() | nil,
          validation: t() | nil,
          test: t() | nil
        }
  def split(%__MODULE__{} = dataset, opts \\ []) do
    val_split = Keyword.get(opts, :val_split, 0.2)
    test_split = Keyword.get(opts, :test_split, 0.0)
    shuffle? = Keyword.get(opts, :shuffle, true)
    seed = Keyword.get(opts, :seed, 0)

    validate_fraction!(:val_split, val_split)
    validate_fraction!(:test_split, test_split)

    if val_split + test_split > 1.0 do
      raise ArgumentError,
            "val_split + test_split must be <= 1.0, got #{val_split} + #{test_split}"
    end

    n = num_samples(dataset)
    indices = if shuffle?, do: shuffled_indices(n, seed), else: sequential_indices(n)

    n_val = min(round(n * val_split), n)
    n_test = min(round(n * test_split), n - n_val)
    n_train = n - n_val - n_test

    {train_indices, rest} = Enum.split(indices, n_train)
    {val_indices, test_indices} = Enum.split(rest, n_val)

    %{
      train: subset_or_nil(dataset, train_indices),
      validation: subset_or_nil(dataset, val_indices),
      test: subset_or_nil(dataset, test_indices)
    }
  end

  @doc """
  Returns a stream of `{inputs, targets}` mini-batches.

  ## Options

  - `:batch_size` — Mini-batch size (default: 32)
  - `:shuffle` — Shuffle indices before batching (default: false)
  - `:drop_last` — Drop the final incomplete batch (default: false)
  - `:seed` — Integer seed used when shuffling
  """
  @spec batch(t(), keyword()) :: Enumerable.t()
  def batch(%__MODULE__{} = dataset, opts \\ []) do
    batch_size = Keyword.get(opts, :batch_size, 32)
    shuffle? = Keyword.get(opts, :shuffle, false)
    drop_last = Keyword.get(opts, :drop_last, false)
    seed = Keyword.get(opts, :seed, default_seed())

    if not is_integer(batch_size) or batch_size <= 0 do
      raise ArgumentError, "batch_size must be a positive integer, got: #{inspect(batch_size)}"
    end

    indices =
      if shuffle? do
        shuffled_indices(num_samples(dataset), seed)
      else
        sequential_indices(num_samples(dataset))
      end

    leftover = if drop_last, do: :discard, else: []

    indices
    |> Stream.chunk_every(batch_size, batch_size, leftover)
    |> Stream.map(fn chunk -> dataset |> take_indices(chunk) |> to_tuple() end)
  end

  @doc """
  Fits a normalization transform on the dataset inputs and returns the
  normalized dataset along with the fitted statistics.

  ## Options

  - `:method` — `:standard` (default), `:minmax`, or `:l2`
  """
  @spec normalize(t(), keyword()) :: {t(), map()}
  def normalize(%__MODULE__{inputs: inputs} = dataset, opts \\ []) do
    method = Keyword.get(opts, :method, :standard)
    {normalized_inputs, stats} = fit_normalize(inputs, method)
    {%{dataset | inputs: normalized_inputs}, stats}
  end

  @doc """
  Applies previously fitted normalization statistics to a dataset or tensor.
  """
  @spec normalize_with_stats(t() | Nx.Tensor.t(), map(), keyword()) :: t() | Nx.Tensor.t()
  def normalize_with_stats(dataset_or_tensor, stats, opts \\ [])

  def normalize_with_stats(%__MODULE__{inputs: inputs} = dataset, stats, _opts) do
    %{dataset | inputs: apply_normalization(inputs, stats)}
  end

  def normalize_with_stats(%{__struct__: Nx.Tensor} = tensor, stats, _opts) do
    apply_normalization(tensor, stats)
  end

  @doc """
  One-hot encodes integer class labels.

  Accepts either a dataset (encoding its targets) or a labels tensor/list. The
  number of classes can be given as an integer or via `:num_classes`; when
  omitted it is inferred from the maximum label plus one.
  """
  @spec one_hot(t() | Nx.Tensor.t() | list(), non_neg_integer() | keyword()) ::
          t() | Nx.Tensor.t()
  def one_hot(%__MODULE__{targets: targets} = dataset, classes) do
    %{dataset | targets: one_hot(targets, classes)}
  end

  def one_hot(labels, num_classes) when is_integer(num_classes) and num_classes > 0 do
    labels = to_tensor(labels)

    labels
    |> Nx.new_axis(-1)
    |> Nx.equal(Nx.iota({num_classes}, type: :s64))
    |> Nx.as_type(:f32)
  end

  def one_hot(labels, opts) when is_list(opts) do
    classes = Keyword.get(opts, :num_classes) || infer_num_classes(labels)
    one_hot(labels, classes)
  end

  # ── Private ──────────────────────────────────────────────────────

  defp to_tensor(%{__struct__: Nx.Tensor} = tensor), do: tensor
  defp to_tensor(other), do: Nx.tensor(other)

  defp validate_sample_count!(inputs, targets) do
    input_shape = Nx.shape(inputs)
    target_shape = Nx.shape(targets)

    if tuple_size(input_shape) == 0 or tuple_size(target_shape) == 0 do
      raise ArgumentError, "dataset inputs and targets must have a leading sample dimension"
    end

    input_n = elem(input_shape, 0)
    target_n = elem(target_shape, 0)

    if input_n != target_n do
      raise ArgumentError,
            "dataset sample count mismatch: inputs have #{input_n}, targets have #{target_n}"
    end
  end

  defp validate_fraction!(name, value) when is_float(value) or is_integer(value) do
    if value < 0 or value > 1 do
      raise ArgumentError, "#{name} must be between 0 and 1, got: #{inspect(value)}"
    end
  end

  defp validate_fraction!(name, value) do
    raise ArgumentError, "#{name} must be a number, got: #{inspect(value)}"
  end

  defp sequential_indices(0), do: []
  defp sequential_indices(n), do: Enum.to_list(0..(n - 1))

  defp default_seed, do: :erlang.unique_integer([:positive])

  defp subset_or_nil(_dataset, []), do: nil
  defp subset_or_nil(dataset, indices), do: take_indices(dataset, indices)

  defp take_indices(%__MODULE__{} = dataset, indices) do
    index_tensor = Nx.tensor(indices, type: :s64)

    %{
      dataset
      | inputs: Nx.take(dataset.inputs, index_tensor),
        targets: Nx.take(dataset.targets, index_tensor)
    }
  end

  defp fit_normalize(tensor, :standard) do
    tensor = Nx.as_type(tensor, :f32)
    mean = Nx.mean(tensor, axes: [0], keep_axes: true)
    std = Nx.standard_deviation(tensor, axes: [0], keep_axes: true)
    safe_std = safe_denominator(std, tensor)

    normalized = Nx.divide(Nx.subtract(tensor, mean), safe_std)
    {normalized, %{method: :standard, mean: mean, std: std}}
  end

  defp fit_normalize(tensor, :minmax) do
    tensor = Nx.as_type(tensor, :f32)
    min = Nx.reduce_min(tensor, axes: [0], keep_axes: true)
    max = Nx.reduce_max(tensor, axes: [0], keep_axes: true)
    range = Nx.subtract(max, min)
    safe_range = safe_denominator(range, tensor)

    normalized = Nx.divide(Nx.subtract(tensor, min), safe_range)
    {normalized, %{method: :minmax, min: min, max: max}}
  end

  defp fit_normalize(tensor, :l2) do
    tensor = Nx.as_type(tensor, :f32)
    norm = Nx.sqrt(Nx.sum(Nx.multiply(tensor, tensor), axes: [-1], keep_axes: true))
    safe_norm = safe_denominator(norm, tensor)

    normalized = Nx.divide(tensor, safe_norm)
    {normalized, %{method: :l2}}
  end

  defp fit_normalize(_tensor, method) do
    raise ArgumentError, "unknown normalization method: #{inspect(method)}"
  end

  defp safe_denominator(value, tensor) do
    Nx.select(Nx.equal(value, 0.0), Nx.tensor(1.0, type: Nx.type(tensor)), value)
  end

  defp apply_normalization(tensor, %{method: :standard, mean: mean, std: std}) do
    tensor = Nx.as_type(tensor, :f32)
    safe_std = Nx.select(Nx.equal(std, 0.0), Nx.tensor(1.0, type: :f32), std)
    Nx.divide(Nx.subtract(tensor, mean), safe_std)
  end

  defp apply_normalization(tensor, %{method: :minmax, min: min, max: max}) do
    tensor = Nx.as_type(tensor, :f32)
    range = Nx.subtract(max, min)
    safe_range = Nx.select(Nx.equal(range, 0.0), Nx.tensor(1.0, type: :f32), range)
    Nx.divide(Nx.subtract(tensor, min), safe_range)
  end

  defp apply_normalization(tensor, %{method: :l2}) do
    tensor = Nx.as_type(tensor, :f32)
    norm = Nx.sqrt(Nx.sum(Nx.multiply(tensor, tensor), axes: [-1], keep_axes: true))
    safe_norm = Nx.select(Nx.equal(norm, 0.0), Nx.tensor(1.0, type: :f32), norm)
    Nx.divide(tensor, safe_norm)
  end

  defp apply_normalization(_tensor, stats) do
    raise ArgumentError, "unsupported normalization stats: #{inspect(stats)}"
  end

  defp infer_num_classes(labels) do
    labels = to_tensor(labels)

    labels
    |> Nx.reduce_max()
    |> Nx.to_number()
    |> round()
    |> Kernel.+(1)
    |> max(1)
  end
end
