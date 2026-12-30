defmodule Dala.ML.Unstructured do
  @compile {:no_warn_undefined, [Axon]}

  @moduledoc """
  Unstructured/tabular training pipeline for Dala ML.

  Ingests heterogeneous record collections from maps, CSV, JSON, and JSONL,
  infers column schemas, fits feature encoders on training data only, splits
  records deterministically, and builds simple tabular classification or
  regression MLP presets.

  ## Examples

      {:ok, records} =
        Dala.ML.Unstructured.from_csv("data.csv")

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

      Dala.ML.Training.train(model, prepared.train, epochs: 2)
  """

  alias Dala.ML.Dataset
  alias Dala.ML.Unstructured.Encoder

  @type schema_entry :: %{
          name: String.t(),
          type: :numeric | :categorical | :unknown,
          missing: non_neg_integer(),
          role: :feature | :target | :ignored
        }

  @doc """
  Normalizes a list of map records into string-keyed maps.

  Returns `{:ok, records}` or `{:error, reason}` for empty or invalid input.
  """
  @spec from_maps([map()], keyword()) :: {:ok, [map()]} | {:error, term()}
  def from_maps(records, _opts \\ []) do
    cond do
      not is_list(records) ->
        {:error, "expected a list of map records, got: #{inspect(records)}"}

      records == [] ->
        {:error, "cannot ingest an empty record list"}

      true ->
        normalize_records(records)
    end
  end

  @doc """
  Ingests CSV contents or a CSV file path into string-keyed record maps.

  The CSV must include a header row.
  """
  @spec from_csv(Path.t() | binary(), keyword()) :: {:ok, [map()]} | {:error, term()}
  def from_csv(input, opts \\ []) do
    with {:ok, contents} <- read_input(input),
         {:ok, parsed} <- parse_csv(contents, opts) do
      records =
        parsed.rows
        |> Enum.map(fn row -> parsed.headers |> Enum.zip(row) |> Map.new() end)

      if records == [] do
        {:error, "CSV contains no data rows"}
      else
        {:ok, records}
      end
    end
  end

  @doc """
  Ingests a JSON array of record objects from contents or a file path.
  """
  @spec from_json(Path.t() | binary(), keyword()) :: {:ok, [map()]} | {:error, term()}
  def from_json(input, _opts \\ []) do
    with {:ok, contents} <- read_input(input),
         {:ok, decoded} <- decode_json(contents),
         :ok <- ensure_json_array(decoded),
         {:ok, records} <- normalize_json_records(decoded) do
      {:ok, records}
    end
  end

  @doc """
  Ingests newline-delimited JSON objects from contents or a file path.

  Blank lines are ignored and errors include the failing line number.
  """
  @spec from_jsonl(Path.t() | binary(), keyword()) :: {:ok, [map()]} | {:error, term()}
  def from_jsonl(input, _opts \\ []) do
    with {:ok, contents} <- read_input(input) do
      contents
      |> String.split("\n")
      |> Enum.with_index(1)
      |> Enum.reduce_while({:ok, []}, fn {line, line_number}, {:ok, acc} ->
        case parse_jsonl_record(line, line_number) do
          :skip -> {:cont, {:ok, acc}}
          {:ok, record} -> {:cont, {:ok, [record | acc]}}
          {:error, _} = error -> {:halt, error}
        end
      end)
      |> case do
        {:ok, []} -> {:error, "JSONL contains no records"}
        {:ok, records} -> {:ok, Enum.reverse(records)}
        {:error, _} = error -> error
      end
    end
  end

  @doc """
  Infers an ordered schema from records.

  Returns `{:ok, schema}` where each entry has `:name`, `:type` (`:numeric`,
  `:categorical`, or `:unknown`), `:missing`, and `:role` (`:feature`,
  `:target`, or `:ignored`). `nil` and empty-string values count as missing.

  ## Options

  - `:target` — Target column name
  - `:ignore` — Column name or list of columns to ignore
  - `:types` — Map of column name to explicit `:numeric` or `:categorical` type
  """
  @spec infer_schema([map()], keyword()) :: {:ok, [schema_entry()]} | {:error, term()}
  def infer_schema(records, opts \\ []) do
    with {:ok, records} <- validate_records(records),
         {:ok, schema_opts} <- normalize_schema_opts(opts) do
      columns =
        records
        |> Enum.flat_map(fn record -> Map.keys(record) end)
        |> Enum.uniq()
        |> Enum.sort()

      entries =
        Enum.map(columns, fn column ->
          values = Enum.map(records, fn record -> Map.get(record, column) end)
          missing = Enum.count(values, &missing_value?/1)

          type =
            Map.get(schema_opts.types, column) ||
              infer_column_type(values)

          %{
            name: column,
            type: type,
            missing: missing,
            role: column_role(column, schema_opts)
          }
        end)

      {:ok, entries}
    end
  end

  @doc """
  Splits records deterministically into train, validation, and test subsets.

  Returns `%{train: list, validation: list | nil, test: list | nil}`.

  ## Options

  - `:val_split` — Fraction for validation (default: 0.2)
  - `:test_split` — Fraction for test (default: 0.0)
  - `:shuffle` — Shuffle before splitting (default: true)
  - `:seed` — Seed for deterministic splits (default: 0)
  """
  @spec split([map()], keyword()) :: %{
          train: [map()],
          validation: [map()] | nil,
          test: [map()] | nil
        }
  def split(records, opts \\ []) do
    records = Enum.to_list(records)
    val_split = Keyword.get(opts, :val_split, 0.2)
    test_split = Keyword.get(opts, :test_split, 0.0)
    shuffle? = Keyword.get(opts, :shuffle, true)
    seed = Keyword.get(opts, :seed, 0)

    validate_fraction!(:val_split, val_split)
    validate_fraction!(:test_split, test_split)

    if val_split + test_split > 1.0 do
      raise ArgumentError, "val_split + test_split must be <= 1.0"
    end

    n = length(records)
    indices = if shuffle?, do: Dataset.shuffled_indices(n, seed), else: sequential_indices(n)
    n_val = min(round(n * val_split), n)
    n_test = min(round(n * test_split), n - n_val)
    n_train = n - n_val - n_test
    {train_indices, rest} = Enum.split(indices, n_train)
    {val_indices, test_indices} = Enum.split(rest, n_val)

    %{
      train: take_records(records, train_indices),
      validation: subset_or_nil(records, val_indices),
      test: subset_or_nil(records, test_indices)
    }
  end

  @doc """
  Fits an encoder on the training split and transforms all splits.

  Returns `{:ok, prepared}` with `:train`, `:validation`, `:test`, `:encoder`,
  `:schema`, and `:metadata`.
  """
  @spec prepare([map()], keyword()) :: {:ok, map()} | {:error, term()}
  def prepare(records, opts \\ []) do
    with {:ok, normalized} <- from_maps(records) do
      split = split(normalized, opts)

      with {:ok, encoder} <- Encoder.fit(split.train, opts),
           {:ok, train_dataset} <- Encoder.transform(encoder, split.train),
           {:ok, validation_dataset} <- transform_optional(encoder, split.validation),
           {:ok, test_dataset} <- transform_optional(encoder, split.test) do
        metadata = %{
          task: encoder.task,
          classes: encoder.classes,
          label_to_index: encoder.label_to_index,
          feature_columns: encoder.feature_columns,
          num_features: encoder.num_features,
          split_counts: %{
            train: length(split.train),
            validation: length(split.validation || []),
            test: length(split.test || [])
          }
        }

        {:ok,
         %{
           train: train_dataset,
           validation: validation_dataset,
           test: test_dataset,
           encoder: encoder,
           schema: encoder.schema,
           metadata: metadata
         }}
      end
    end
  end

  @doc """
  Builds an Axon MLP model graph for tabular classification.

  Outputs class logits. Options: `:input_size`, `:classes` (required),
  `:hidden_sizes` (default `[64, 32]`), `:dropout` (default 0.2).
  """
  @spec classifier_model(keyword()) :: Axon.t() | {:error, :axon_not_available}
  def classifier_model(opts \\ []) do
    if not Code.ensure_loaded?(Axon) do
      {:error, :axon_not_available}
    else
      classes = Keyword.fetch!(opts, :classes)
      opts |> build_mlp() |> Axon.dense(classes)
    end
  end

  @doc """
  Builds an Axon MLP model graph for tabular regression.

  Outputs a single numeric prediction per sample. Options: `:input_size`
  (required), `:hidden_sizes` (default `[64, 32]`), `:dropout` (default 0.2).
  """
  @spec regression_model(keyword()) :: Axon.t() | {:error, :axon_not_available}
  def regression_model(opts \\ []) do
    if not Code.ensure_loaded?(Axon) do
      {:error, :axon_not_available}
    else
      opts |> build_mlp() |> Axon.dense(1)
    end
  end

  # ── Internal helpers shared with Encoder ─────────────────────────

  @doc false
  @spec missing_value?(term()) :: boolean()
  def missing_value?(nil), do: true
  def missing_value?(""), do: true
  def missing_value?(_value), do: false

  # ── Ingestion helpers ────────────────────────────────────────────

  defp validate_records(records) do
    cond do
      not is_list(records) ->
        {:error, "expected a list of map records, got: #{inspect(records)}"}

      records == [] ->
        {:error, "cannot infer schema from empty records"}

      true ->
        normalize_records(records)
    end
  end

  defp normalize_records(records) do
    records
    |> Enum.with_index(1)
    |> Enum.reduce_while({:ok, []}, fn {record, index}, {:ok, acc} ->
      if is_map(record) do
        normalized =
          Map.new(record, fn {key, value} ->
            {stringify_key(key), value}
          end)

        {:cont, {:ok, [normalized | acc]}}
      else
        {:halt, {:error, "record #{index} must be a map, got: #{inspect(record)}"}}
      end
    end)
    |> case do
      {:ok, normalized} -> {:ok, Enum.reverse(normalized)}
      {:error, _} = error -> error
    end
  end

  defp stringify_key(key) when is_binary(key), do: key
  defp stringify_key(key) when is_atom(key), do: Atom.to_string(key)
  defp stringify_key(key) when is_number(key), do: to_string(key)
  defp stringify_key(key), do: inspect(key)

  defp normalize_schema_opts(opts) do
    with {:ok, target} <- normalize_target(Keyword.get(opts, :target)),
         {:ok, ignore} <- normalize_ignore(Keyword.get(opts, :ignore, [])),
         {:ok, types} <- normalize_type_overrides(Keyword.get(opts, :types, %{})),
         :ok <- validate_target_not_ignored(target, ignore) do
      {:ok, %{target: target, ignore: ignore, types: types}}
    end
  end

  defp normalize_target(nil), do: {:ok, nil}

  defp normalize_target(value) when is_binary(value) or is_atom(value) do
    {:ok, to_string(value)}
  end

  defp normalize_target(other), do: {:error, "invalid :target option: #{inspect(other)}"}

  defp normalize_ignore(nil), do: {:ok, []}

  defp normalize_ignore(value) when is_binary(value) or is_atom(value) do
    {:ok, [to_string(value)]}
  end

  defp normalize_ignore(list) when is_list(list) do
    if Enum.all?(list, &(is_binary(&1) or is_atom(&1))) do
      {:ok, Enum.map(list, &to_string/1)}
    else
      {:error, "invalid :ignore option: #{inspect(list)}"}
    end
  end

  defp normalize_ignore(other), do: {:error, "invalid :ignore option: #{inspect(other)}"}

  defp normalize_type_overrides(types) when is_map(types) or is_list(types) do
    types = if is_list(types), do: Map.new(types), else: types

    Enum.reduce_while(types, {:ok, %{}}, fn {column, type}, {:ok, acc} ->
      name = to_string(column)

      if type in [:numeric, :categorical] do
        {:cont, {:ok, Map.put(acc, name, type)}}
      else
        {:halt, {:error, "invalid type override for #{inspect(name)}: #{inspect(type)}"}}
      end
    end)
  end

  defp normalize_type_overrides(_types), do: {:error, ":types must be a map or keyword list"}

  defp validate_target_not_ignored(nil, _ignore), do: :ok

  defp validate_target_not_ignored(target, ignore) do
    if target in ignore do
      {:error, "column #{inspect(target)} cannot be both target and ignored"}
    else
      :ok
    end
  end

  defp infer_column_type(values) do
    non_missing = Enum.reject(values, &missing_value?/1)

    cond do
      non_missing == [] -> :unknown
      Enum.all?(non_missing, &is_number/1) -> :numeric
      true -> :categorical
    end
  end

  defp column_role(column, %{target: target, ignore: ignore}) do
    cond do
      column == target -> :target
      column in ignore -> :ignored
      true -> :feature
    end
  end

  @doc false
  @spec read_input(term()) :: {:ok, binary()} | {:error, term()}
  def read_input(input) when is_binary(input) do
    if File.regular?(input) do
      case File.read(input) do
        {:ok, contents} ->
          {:ok, contents}

        {:error, reason} ->
          {:error, "failed to read file #{inspect(input)}: #{format_reason(reason)}"}
      end
    else
      {:ok, input}
    end
  end

  def read_input(other) do
    {:error, "expected a file path or binary contents, got: #{inspect(other)}"}
  end

  defp parse_csv(contents, opts) do
    csv_opts = Keyword.take(opts, [:separator])

    case Dala.ML.CSV.parse(contents, csv_opts) do
      {:ok, parsed} -> {:ok, parsed}
      {:error, reason} -> {:error, "CSV parse error: #{reason}"}
    end
  end

  defp decode_json(contents) do
    case Jason.decode(contents) do
      {:ok, decoded} -> {:ok, decoded}
      {:error, error} -> {:error, "Invalid JSON: #{Exception.message(error)}"}
    end
  end

  defp ensure_json_array(decoded) when is_list(decoded) do
    if decoded == [] do
      {:error, "JSON input contains no records"}
    else
      :ok
    end
  end

  defp ensure_json_array(_decoded), do: {:error, "JSON input must be an array of objects"}

  defp normalize_json_records(list) do
    list
    |> Enum.with_index(1)
    |> Enum.reduce_while({:ok, []}, fn {record, index}, {:ok, acc} ->
      if is_map(record) do
        {:cont, {:ok, [record | acc]}}
      else
        {:halt, {:error, "JSON record #{index} must be an object"}}
      end
    end)
    |> case do
      {:ok, list} -> from_maps(Enum.reverse(list))
      {:error, _} = error -> error
    end
  end

  defp parse_jsonl_record(line, line_number) do
    if String.trim(line) == "" do
      :skip
    else
      case Jason.decode(line) do
        {:ok, %{} = record} ->
          {:ok, Map.new(record, fn {key, value} -> {key, value} end)}

        {:ok, _other} ->
          {:error, "JSONL line #{line_number} must be a JSON object"}

        {:error, error} ->
          {:error, "invalid JSON on line #{line_number}: #{Exception.message(error)}"}
      end
    end
  end

  # ── Split helpers ────────────────────────────────────────────────

  defp validate_fraction!(_name, value) when is_number(value) and value >= 0 and value <= 1,
    do: :ok

  defp validate_fraction!(name, value) do
    raise ArgumentError, "#{name} must be a number between 0 and 1, got: #{inspect(value)}"
  end

  defp sequential_indices(0), do: []
  defp sequential_indices(n), do: Enum.to_list(0..(n - 1))

  defp take_records(records, indices), do: Enum.map(indices, &Enum.at(records, &1))

  defp subset_or_nil(_records, []), do: nil
  defp subset_or_nil(records, indices), do: take_records(records, indices)

  # ── Model presets ────────────────────────────────────────────────

  defp build_mlp(opts) do
    input_size = Keyword.fetch!(opts, :input_size)
    hidden_sizes = Keyword.get(opts, :hidden_sizes, [64, 32])
    dropout = Keyword.get(opts, :dropout, 0.2)

    Enum.reduce(hidden_sizes, Axon.input("features", shape: {nil, input_size}), fn units, acc ->
      acc
      |> Axon.dense(units, activation: :relu)
      |> Axon.dropout(rate: dropout)
    end)
  end

  defp transform_optional(_encoder, nil), do: {:ok, nil}
  defp transform_optional(encoder, records), do: Encoder.transform(encoder, records)

  defp format_reason(reason) when is_binary(reason), do: reason
  defp format_reason(reason) when is_atom(reason), do: Atom.to_string(reason)
  defp format_reason(reason), do: inspect(reason)
end
