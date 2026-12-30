defmodule Dala.ML.Unstructured.Encoder do
  @compile {:no_warn_undefined, [Nx]}

  @moduledoc """
  Fitted feature encoder for unstructured/tabular records.

  The encoder is fit on training records only and applies the same category
  vocabularies, normalization statistics, and imputation values when
  transforming validation or test records.

  `transform_features/2` applies the stored feature plans without requiring a
  target column or encoding targets. It returns a feature tensor suitable for
  inference with a trained model. Missing values are imputed according to the
  fitted strategy; `:error` and `:drop` strategies return an error when a
  prediction record contains missing feature values. Unseen categories map to
  the same deterministic unknown bucket used by `transform/2`.
  """

  alias Dala.ML.Dataset
  alias Dala.ML.Unstructured

  @type t :: %__MODULE__{}

  defstruct [
    :schema,
    :task,
    :features,
    :target_plan,
    :classes,
    :label_to_index,
    :feature_columns,
    :num_features,
    :missing,
    :numeric_scaling,
    :categorical_encoding,
    :types,
    :ignore,
    :target
  ]

  @doc """
  Fits an encoder on training records.

  ## Options

  - `:target` — Target column name (required)
  - `:task` — `:classification` or `:regression` (inferred from target type)
  - `:ignore` — Column name or list of columns to exclude
  - `:types` — Map of column name to explicit `:numeric` or `:categorical`
  - `:missing` — `:error` (default), `:drop`, `:zero`, `:mean`, `:median`, `:mode`
  - `:numeric_scaling` — `:standard` (default), `:minmax`, or `:none`
  - `:categorical_encoding` — `:one_hot` (default) or `:label`
  """
  @spec fit([map()], keyword()) :: {:ok, t()} | {:error, term()}
  def fit(records, opts \\ []) do
    with {:ok, normalized} <- Unstructured.from_maps(records),
         {:ok, schema} <- Unstructured.infer_schema(normalized, opts),
         {:ok, plan_opts} <- plan_options(opts),
         {:ok, target_entry} <- find_target(schema, plan_opts.target),
         {:ok, feature_entries} <- feature_entries(schema),
         {:ok, kept_records} <-
           prepare_records(normalized, schema, plan_opts, feature_entries, target_entry),
         {:ok, task} <- resolve_task(plan_opts.task, target_entry),
         {:ok, feature_plans} <- fit_features(kept_records, feature_entries, plan_opts),
         {:ok, target_plan, classes, label_to_index} <-
           fit_target(kept_records, target_entry, task, plan_opts) do
      feature_columns = feature_column_names(feature_plans)

      {:ok,
       %__MODULE__{
         schema: schema,
         task: task,
         features: feature_plans,
         target_plan: target_plan,
         classes: classes,
         label_to_index: label_to_index,
         feature_columns: feature_columns,
         num_features: length(feature_columns),
         missing: plan_opts.missing,
         numeric_scaling: plan_opts.numeric_scaling,
         categorical_encoding: plan_opts.categorical_encoding,
         types: plan_opts.types,
         ignore: plan_opts.ignore,
         target: plan_opts.target
       }}
    end
  end

  @doc """
  Transforms records using a fitted encoder and returns a dataset.
  """
  @spec transform(t(), [map()]) :: {:ok, Dataset.t()} | {:error, term()}
  def transform(%__MODULE__{} = encoder, records) do
    with {:ok, normalized} <- Unstructured.from_maps(records),
         used_columns = used_columns(encoder),
         {:ok, kept, dropped_count} <-
           prepare_transform_records(normalized, used_columns, encoder.missing),
         {:ok, rows} <- encode_features(kept, encoder),
         {:ok, target_values} <- encode_targets(kept, encoder) do
      if kept == [] do
        {:error, "no rows remaining after dropping missing values"}
      else
        {:ok, build_dataset(rows, target_values, kept, encoder, dropped_count)}
      end
    end
  end

  @doc """
  Encodes feature values without requiring or encoding the target column.

  Returns `{:ok, tensor}` with shape `{num_records, num_features}` and type
  `:f32`, using the same feature-row encoding path as `transform/2`. Missing
  values use the fitted imputation strategy; `:error` and `:drop` return an
  error when a feature value is missing. Unknown categories map to the stored
  unknown/zero-vector encoding.
  """
  @spec transform_features(t(), [map()]) :: {:ok, Nx.Tensor.t()} | {:error, term()}
  def transform_features(%__MODULE__{} = encoder, records) do
    with {:ok, normalized} <- Unstructured.from_maps(records),
         {:ok, rows} <- encode_features(normalized, encoder) do
      tensor =
        rows
        |> Nx.tensor(type: :f32)
        |> Nx.reshape({length(rows), encoder.num_features})

      {:ok, tensor}
    end
  end

  @doc """
  Fits an encoder and transforms the same records.

  Returns `{:ok, %{dataset: dataset, encoder: encoder}}`.
  """
  @spec fit_transform([map()], keyword()) :: {:ok, map()} | {:error, term()}
  def fit_transform(records, opts \\ []) do
    with {:ok, encoder} <- fit(records, opts),
         {:ok, dataset} <- transform(encoder, records) do
      {:ok, %{dataset: dataset, encoder: encoder}}
    end
  end

  # ── Options ──────────────────────────────────────────────────────

  defp plan_options(opts) do
    with {:ok, target} <- normalize_target(Keyword.get(opts, :target)),
         {:ok, missing} <-
           normalize_choice(Keyword.get(opts, :missing, :error), :missing, [
             :error,
             :drop,
             :zero,
             :mean,
             :median,
             :mode
           ]),
         {:ok, scaling} <-
           normalize_choice(
             Keyword.get(opts, :numeric_scaling, :standard),
             :numeric_scaling,
             [:standard, :minmax, :none]
           ),
         {:ok, encoding} <-
           normalize_choice(
             Keyword.get(opts, :categorical_encoding, :one_hot),
             :categorical_encoding,
             [:one_hot, :label]
           ) do
      {:ok,
       %{
         target: target,
         missing: missing,
         numeric_scaling: scaling,
         categorical_encoding: encoding,
         ignore: normalize_ignore(Keyword.get(opts, :ignore, [])),
         types: normalize_types(Keyword.get(opts, :types, %{})),
         task: Keyword.get(opts, :task)
       }}
    end
  end

  defp normalize_target(nil), do: {:error, "missing required :target option"}

  defp normalize_target(value) when is_binary(value) or is_atom(value) do
    {:ok, to_string(value)}
  end

  defp normalize_target(other), do: {:error, "invalid :target option: #{inspect(other)}"}

  defp normalize_choice(value, name, allowed) do
    if Enum.member?(allowed, value) do
      {:ok, value}
    else
      {:error, "invalid #{inspect(name)} option: #{inspect(value)}"}
    end
  end

  defp normalize_ignore(value) when is_binary(value) or is_atom(value), do: [to_string(value)]

  defp normalize_ignore(value) when is_list(value), do: Enum.map(value, &to_string/1)
  defp normalize_ignore(_value), do: []

  defp normalize_types(types) when is_map(types) or is_list(types) do
    types = if is_list(types), do: Map.new(types), else: types

    Map.new(types, fn {column, type} -> {to_string(column), type} end)
  end

  defp normalize_types(_types), do: %{}

  defp find_target(schema, target) do
    case Enum.find(schema, fn entry -> entry.name == target end) do
      nil -> {:error, "target column #{inspect(target)} not found in records"}
      entry -> {:ok, entry}
    end
  end

  defp feature_entries(schema) do
    entries =
      Enum.filter(schema, fn entry ->
        entry.role == :feature and entry.type in [:numeric, :categorical]
      end)

    {:ok, entries}
  end

  defp resolve_task(nil, %{type: :numeric}), do: {:ok, :regression}
  defp resolve_task(nil, _entry), do: {:ok, :classification}
  defp resolve_task(task, _entry) when task in [:classification, :regression], do: {:ok, task}

  defp resolve_task(task, _entry) do
    {:error, "invalid :task option: #{inspect(task)}"}
  end

  # ── Fit ──────────────────────────────────────────────────────────

  defp prepare_records(records, _schema, plan_opts, feature_entries, target_entry) do
    used_columns = Enum.map(feature_entries, & &1.name) ++ [target_entry.name]

    case plan_opts.missing do
      :drop ->
        kept =
          Enum.filter(records, fn record ->
            not Enum.any?(used_columns, fn column ->
              Unstructured.missing_value?(Map.get(record, column))
            end)
          end)

        if kept == [] do
          {:error, "all records were dropped due to missing values"}
        else
          {:ok, kept}
        end

      :error ->
        validate_no_missing(records, used_columns, "record")

      _other ->
        {:ok, records}
    end
  end

  defp prepare_transform_records(records, used_columns, :drop) do
    kept =
      Enum.filter(records, fn record ->
        not Enum.any?(used_columns, fn column ->
          Unstructured.missing_value?(Map.get(record, column))
        end)
      end)

    if kept == [] do
      {:error, "no rows remaining after dropping missing values"}
    else
      {:ok, kept, length(records) - length(kept)}
    end
  end

  defp prepare_transform_records(records, used_columns, :error) do
    with {:ok, records} <- validate_no_missing(records, used_columns, "record") do
      {:ok, records, 0}
    end
  end

  defp prepare_transform_records(records, _used_columns, _missing) do
    {:ok, records, 0}
  end

  defp validate_no_missing(records, columns, label) do
    result =
      records
      |> Enum.with_index(1)
      |> Enum.reduce_while({:ok, records}, fn {record, index}, {:ok, acc} ->
        case Enum.find(columns, &Unstructured.missing_value?(Map.get(record, &1))) do
          nil ->
            {:cont, {:ok, acc}}

          column ->
            {:halt, {:error, "missing value in column #{inspect(column)} at #{label} #{index}"}}
        end
      end)

    result
  end

  defp fit_features(records, feature_entries, plan_opts) do
    feature_entries
    |> Enum.reduce_while({:ok, []}, fn entry, {:ok, acc} ->
      values = Enum.map(records, fn record -> Map.get(record, entry.name) end)

      result =
        case entry.type do
          :numeric -> fit_numeric_feature(entry.name, values, plan_opts)
          :categorical -> fit_categorical_feature(entry.name, values, plan_opts)
        end

      case result do
        {:ok, plan} -> {:cont, {:ok, [plan | acc]}}
        {:error, _} = error -> {:halt, error}
      end
    end)
    |> case do
      {:ok, plans} -> {:ok, Enum.reverse(plans)}
      {:error, _} = error -> error
    end
  end

  defp fit_numeric_feature(name, values, plan_opts) do
    non_missing = Enum.reject(values, &Unstructured.missing_value?/1)

    with {:ok, numbers} <- coerce_numbers(non_missing, name) do
      impute = numeric_impute(plan_opts.missing, numbers)
      stats = numeric_stats(numbers)

      {:ok,
       %{
         kind: :numeric,
         name: name,
         impute: impute,
         scaling: plan_opts.numeric_scaling,
         mean: stats.mean,
         std: stats.std,
         min: stats.min,
         max: stats.max,
         range: stats.range
       }}
    end
  end

  defp fit_categorical_feature(name, values, plan_opts) do
    non_missing = Enum.reject(values, &Unstructured.missing_value?/1)
    strings = Enum.map(non_missing, &categorical_string/1) |> Enum.uniq() |> Enum.sort()
    category_to_index = strings |> Enum.with_index() |> Map.new()

    impute =
      case plan_opts.missing do
        :zero -> :unknown
        strategy when strategy in [:mode, :mean, :median] -> mode(strings) || :unknown
        _other -> :unknown
      end

    {:ok,
     %{
       kind: :categorical,
       name: name,
       categories: strings,
       category_to_index: category_to_index,
       encoding: plan_opts.categorical_encoding,
       impute: impute
     }}
  end

  defp fit_target(records, entry, task, plan_opts) do
    values = Enum.map(records, fn record -> Map.get(record, entry.name) end)

    case task do
      :classification -> fit_classification_target(entry.name, values, plan_opts)
      :regression -> fit_regression_target(entry.name, values, plan_opts)
    end
  end

  defp fit_classification_target(name, values, plan_opts) do
    non_missing = Enum.reject(values, &Unstructured.missing_value?/1)
    strings = Enum.map(non_missing, &categorical_string/1)
    has_missing = length(non_missing) != length(values)

    impute =
      case plan_opts.missing do
        :zero -> "<unknown>"
        strategy when strategy in [:mode, :mean, :median] -> mode(strings) || "<unknown>"
        _other -> nil
      end

    classes =
      (strings ++ if(has_missing and impute != nil, do: [impute], else: []))
      |> Enum.uniq()
      |> Enum.sort()

    if classes == [] do
      {:error, "target column #{inspect(name)} has no non-missing values"}
    else
      label_to_index = classes |> Enum.with_index() |> Map.new()

      target_plan = %{
        kind: :classification,
        name: name,
        classes: classes,
        label_to_index: label_to_index,
        impute: impute
      }

      {:ok, target_plan, classes, label_to_index}
    end
  end

  defp fit_regression_target(name, values, plan_opts) do
    non_missing = Enum.reject(values, &Unstructured.missing_value?/1)

    with {:ok, numbers} <- coerce_numbers(non_missing, name) do
      impute =
        case plan_opts.missing do
          :zero -> 0.0
          :mean -> mean(numbers)
          :median -> median(numbers)
          :mode -> mode(numbers) || 0.0
          _other -> 0.0
        end

      target_plan = %{kind: :regression, name: name, impute: impute}
      {:ok, target_plan, nil, nil}
    end
  end

  # ── Transform ────────────────────────────────────────────────────

  defp encode_features(records, encoder) do
    records
    |> Enum.with_index(1)
    |> Enum.reduce_while({:ok, []}, fn {record, index}, {:ok, acc} ->
      case encode_feature_row(record, encoder, index) do
        {:ok, row} -> {:cont, {:ok, [row | acc]}}
        {:error, _} = error -> {:halt, error}
      end
    end)
    |> case do
      {:ok, rows} -> {:ok, Enum.reverse(rows)}
      {:error, _} = error -> error
    end
  end

  defp encode_feature_row(record, encoder, index) do
    Enum.reduce_while(encoder.features, {:ok, []}, fn plan, {:ok, acc} ->
      case encode_feature(plan, record, encoder, index) do
        {:ok, values} -> {:cont, {:ok, acc ++ values}}
        {:error, _} = error -> {:halt, error}
      end
    end)
  end

  defp encode_feature(%{kind: :numeric} = plan, record, encoder, index) do
    raw = Map.get(record, plan.name)

    with {:ok, number} <- resolve_numeric(raw, plan, encoder.missing, plan.name, index) do
      {:ok, [scale_numeric(plan, number)]}
    end
  end

  defp encode_feature(%{kind: :categorical} = plan, record, encoder, index) do
    raw = Map.get(record, plan.name)

    with {:ok, category} <- resolve_categorical(raw, plan, encoder.missing, plan.name, index) do
      {:ok, encode_category(plan, category)}
    end
  end

  defp resolve_numeric(raw, plan, missing, name, index) do
    cond do
      not Unstructured.missing_value?(raw) ->
        case coerce_number(raw) do
          {:ok, number} ->
            {:ok, number}

          {:error, _} ->
            {:error,
             "non-numeric value #{inspect(raw)} in column #{inspect(name)} at record #{index}"}
        end

      missing == :error ->
        {:error, "missing value in column #{inspect(name)} at record #{index}"}

      missing == :drop ->
        {:error, "missing value in column #{inspect(name)} at record #{index}"}

      true ->
        {:ok, plan.impute}
    end
  end

  defp resolve_categorical(raw, plan, missing, name, index) do
    cond do
      not Unstructured.missing_value?(raw) ->
        {:ok, categorical_string(raw)}

      missing == :error ->
        {:error, "missing value in column #{inspect(name)} at record #{index}"}

      missing == :drop ->
        {:error, "missing value in column #{inspect(name)} at record #{index}"}

      true ->
        {:ok, plan.impute}
    end
  end

  defp encode_category(%{encoding: :one_hot} = plan, category) do
    case Map.fetch(plan.category_to_index, category) do
      {:ok, index} ->
        zeros = List.duplicate(0.0, length(plan.categories))
        List.replace_at(zeros, index, 1.0)

      :error ->
        List.duplicate(0.0, length(plan.categories))
    end
  end

  defp encode_category(%{encoding: :label} = plan, category) do
    case Map.fetch(plan.category_to_index, category) do
      {:ok, index} -> [index * 1.0]
      :error -> [length(plan.categories) * 1.0]
    end
  end

  defp encode_target(record, %{task: :classification} = encoder, index) do
    plan = encoder.target_plan
    raw = Map.get(record, plan.name)

    label =
      if Unstructured.missing_value?(raw) do
        case encoder.missing do
          :zero -> plan.impute || "<unknown>"
          :mode -> plan.impute
          :mean -> plan.impute
          :median -> plan.impute
          :error -> nil
          :drop -> nil
        end
      else
        categorical_string(raw)
      end

    cond do
      label == nil ->
        {:error, "missing target value in column #{inspect(plan.name)} at record #{index}"}

      Map.has_key?(plan.label_to_index, label) ->
        {:ok, Map.fetch!(plan.label_to_index, label)}

      true ->
        {:ok, length(plan.classes)}
    end
  end

  defp encode_target(record, %{task: :regression} = encoder, index) do
    plan = encoder.target_plan
    raw = Map.get(record, plan.name)

    if Unstructured.missing_value?(raw) do
      if encoder.missing in [:error, :drop] do
        {:error, "missing target value in column #{inspect(plan.name)} at record #{index}"}
      else
        {:ok, plan.impute}
      end
    else
      case coerce_number(raw) do
        {:ok, number} -> {:ok, number}
        {:error, _} -> {:error, "non-numeric target value #{inspect(raw)} at record #{index}"}
      end
    end
  end

  defp encode_targets(kept, encoder) do
    kept
    |> Enum.with_index(1)
    |> Enum.reduce_while({:ok, []}, fn {record, index}, {:ok, acc} ->
      case encode_target(record, encoder, index) do
        {:ok, value} -> {:cont, {:ok, [value | acc]}}
        {:error, _} = error -> {:halt, error}
      end
    end)
    |> case do
      {:ok, target_values} -> {:ok, Enum.reverse(target_values)}
      {:error, _} = error -> error
    end
  end

  defp build_dataset(rows, target_values, kept, encoder, dropped_count) do
    inputs = Nx.tensor(rows, type: :f32)

    target_tensor =
      case encoder.task do
        :classification ->
          Nx.tensor(target_values, type: :s64)

        :regression ->
          Nx.tensor(target_values, type: :f32) |> Nx.new_axis(-1)
      end

    metadata = %{
      modality: :unstructured,
      task: encoder.task,
      classes: encoder.classes,
      label_to_index: encoder.label_to_index,
      feature_columns: encoder.feature_columns,
      num_features: encoder.num_features,
      dropped_rows: dropped_count,
      kept_rows: length(kept)
    }

    Dataset.new(inputs, target_tensor, metadata)
  end

  # ── Feature encoding helpers ─────────────────────────────────────

  defp used_columns(encoder) do
    Enum.map(encoder.features, & &1.name) ++ [encoder.target_plan.name]
  end

  defp feature_column_names(plans) do
    Enum.flat_map(plans, fn
      %{kind: :numeric, name: name} ->
        [name]

      %{kind: :categorical, name: name, encoding: :label} ->
        [name]

      %{kind: :categorical, name: name, encoding: :one_hot, categories: categories} ->
        Enum.map(categories, fn category -> "#{name}=#{category}" end)
    end)
  end

  defp scale_numeric(%{scaling: :none}, value), do: value * 1.0

  defp scale_numeric(%{scaling: :standard} = plan, value) do
    (value - plan.mean) / plan.std
  end

  defp scale_numeric(%{scaling: :minmax} = plan, value) do
    (value - plan.min) / plan.range
  end

  defp numeric_stats(numbers) do
    mean_value = mean(numbers)
    min_value = if numbers == [], do: 0.0, else: Enum.min(numbers)
    max_value = if numbers == [], do: 0.0, else: Enum.max(numbers)
    range = max_value - min_value
    safe_range = if range == 0, do: 1.0, else: range
    std_value = standard_deviation(numbers, mean_value)
    safe_std = if std_value == 0, do: 1.0, else: std_value

    %{mean: mean_value, std: safe_std, min: min_value, max: max_value, range: safe_range}
  end

  defp numeric_impute(:zero, _numbers), do: 0.0
  defp numeric_impute(:mean, numbers), do: mean(numbers)
  defp numeric_impute(:median, numbers), do: median(numbers)
  defp numeric_impute(:mode, numbers), do: mode(numbers) || 0.0
  defp numeric_impute(_strategy, _numbers), do: 0.0

  defp mean([]), do: 0.0
  defp mean(numbers), do: Enum.sum(numbers) / length(numbers)

  defp median([]), do: 0.0

  defp median(numbers) do
    sorted = Enum.sort(numbers)
    count = length(sorted)
    middle = div(count, 2)

    if rem(count, 2) == 1 do
      Enum.at(sorted, middle) * 1.0
    else
      (Enum.at(sorted, middle - 1) + Enum.at(sorted, middle)) / 2.0
    end
  end

  defp standard_deviation(numbers, mean_value) do
    if numbers == [] do
      0.0
    else
      variance =
        numbers
        |> Enum.map(fn number -> (number - mean_value) * (number - mean_value) end)
        |> Enum.sum()
        |> Kernel./(length(numbers))

      :math.sqrt(variance)
    end
  end

  defp mode([]), do: nil

  defp mode(values) do
    values
    |> Enum.frequencies()
    |> Enum.sort_by(fn {value, count} -> {-count, value} end)
    |> Enum.map(&elem(&1, 0))
    |> List.first()
  end

  defp coerce_numbers(values, name) do
    values
    |> Enum.reduce_while({:ok, []}, fn value, {:ok, acc} ->
      case coerce_number(value) do
        {:ok, number} ->
          {:cont, {:ok, [number | acc]}}

        {:error, _} ->
          {:halt,
           {:error, "column #{inspect(name)} contains non-numeric value #{inspect(value)}"}}
      end
    end)
    |> case do
      {:ok, numbers} -> {:ok, Enum.reverse(numbers)}
      {:error, _} = error -> error
    end
  end

  defp coerce_number(value) when is_number(value), do: {:ok, value * 1.0}

  defp coerce_number(value) when is_binary(value) do
    trimmed = String.trim(value)

    case Float.parse(trimmed) do
      {number, ""} ->
        {:ok, number}

      _other ->
        case Integer.parse(trimmed) do
          {number, ""} -> {:ok, number * 1.0}
          _other -> {:error, "not a number"}
        end
    end
  end

  defp coerce_number(_value), do: {:error, "not a number"}

  defp categorical_string(value) when is_binary(value), do: value
  defp categorical_string(value) when is_atom(value), do: Atom.to_string(value)
  defp categorical_string(value) when is_number(value), do: to_string(value)
  defp categorical_string(value), do: inspect(value)
end
