defmodule Dala.ML.Text do
  @compile {:no_warn_undefined, [Axon, Nx]}

  @moduledoc """
  Text training pipeline for Dala ML.

  Provides vocabulary construction and persistence, tokenization, fixed-length
  sequence encoding with padding/truncation/masks, labeled text dataset loading
  from pairs, CSV, or JSONL, and an Axon text-classification model preset.

  Dataset metadata stores the vocabulary and full sequence-encoding settings
  (`max_length`, `padding_side`, `truncation_side`, `pad_id`, `unk_id`) so raw
  text can be encoded identically for validation and inference. `from_pairs/2`,
  `from_csv/2`, and `from_jsonl/2` accept `:classes` or `:label_to_index` to
  reuse a training label mapping when building validation or prediction data.

  ## Examples

      vocab = Dala.ML.Text.Vocabulary.build(["the cat sat", "the dog sat"])

      tensor = Dala.ML.Text.encode_batch(["the cat", "the dog"], vocab, max_length: 8)
      #=> #Nx.Tensor<s64[2][8]>

      {:ok, dataset} =
        Dala.ML.Text.from_pairs([{"good movie", "pos"}, {"bad movie", "neg"}], max_length: 8)

      model =
        Dala.ML.Text.classifier_model(vocab_size: length(vocab.tokens), classes: 2, max_length: 8)
  """

  alias Dala.ML.Dataset
  alias Dala.ML.Text.Vocabulary

  @vocabulary_option_keys [
    :mode,
    :lower,
    :punctuation,
    :max_vocab_size,
    :min_frequency,
    :specials
  ]
  @encoding_option_keys [:max_length, :padding_side, :truncation_side, :pad_id, :unk_id]

  @doc """
  Builds a vocabulary from a corpus (delegates to `Dala.ML.Text.Vocabulary.build/2`).
  """
  @spec build_vocabulary(Enumerable.t() | String.t(), keyword()) :: Vocabulary.t()
  def build_vocabulary(corpus, opts \\ []), do: Vocabulary.build(corpus, opts)

  @doc """
  Encodes one text into a list of token identifiers with optional truncation.

  ## Options

  - `:max_length` — Maximum sequence length (nil keeps all tokens)
  - `:truncation_side` — `:right` (default, keep prefix) or `:left` (keep suffix)
  - `:unk_id` — Override unknown token id
  """
  @spec encode_sequence(String.t(), Vocabulary.t(), keyword()) :: [non_neg_integer()]
  def encode_sequence(text, %Vocabulary{} = vocab, opts \\ []) when is_binary(text) do
    ids = Vocabulary.encode(text, vocab, opts)
    max_length = Keyword.get(opts, :max_length)
    truncation_side = Keyword.get(opts, :truncation_side, :right)
    validate_side!(truncation_side, :truncation_side)
    truncate_ids(ids, max_length, truncation_side)
  end

  @doc """
  Encodes a list of texts into a fixed-length integer tensor `{N, max_length}`.

  ## Options

  - `:max_length` — Sequence length (default: 64)
  - `:padding_side` — `:right` (default) or `:left`
  - `:truncation_side` — `:right` (default) or `:left`
  - `:pad_id` — Override padding token id
  - `:unk_id` — Override unknown token id
  """
  @spec encode_batch([String.t()], Vocabulary.t(), keyword()) :: Nx.Tensor.t()
  def encode_batch(texts, %Vocabulary{} = vocab, opts \\ []) do
    {rows, _mask_rows, _lengths} = encode_rows(texts, vocab, opts)
    max_length = Keyword.get(opts, :max_length, 64)
    rows_to_tensor(rows, max_length)
  end

  @doc """
  Encodes texts and returns ids, attention masks, and original lengths.

  Returns `%{ids: tensor, mask: tensor, lengths: [integer]}` where mask entries
  are `1` for real tokens and `0` for padding.
  """
  @spec encode_batch_with_mask([String.t()], Vocabulary.t(), keyword()) :: map()
  def encode_batch_with_mask(texts, %Vocabulary{} = vocab, opts \\ []) do
    {rows, mask_rows, lengths} = encode_rows(texts, vocab, opts)
    max_length = Keyword.get(opts, :max_length, 64)

    %{
      ids: rows_to_tensor(rows, max_length),
      mask: rows_to_tensor(mask_rows, max_length),
      lengths: lengths
    }
  end

  @doc """
  Builds a labeled text classification dataset from `{text, label}` pairs.
  """
  @spec from_pairs([{String.t(), term()}]) :: {:ok, Dataset.t()} | {:error, term()}
  def from_pairs(pairs), do: from_pairs(pairs, [])

  @spec from_pairs([{String.t(), term()}], keyword()) :: {:ok, Dataset.t()} | {:error, term()}

  def from_pairs(pairs, %Vocabulary{} = vocab) do
    from_pairs(pairs, vocab, [])
  end

  def from_pairs(pairs, opts) when is_list(opts) do
    with {:ok, normalized} <- validate_pairs(pairs) do
      build_dataset(normalized, opts, explicit_vocab(opts), nil)
    end
  end

  @doc """
  Builds a labeled text dataset from `{text, label}` pairs with an explicit
  vocabulary or vocabulary options.
  """
  @spec from_pairs([{String.t(), term()}], Vocabulary.t() | keyword(), keyword()) ::
          {:ok, Dataset.t()} | {:error, term()}
  def from_pairs(pairs, %Vocabulary{} = vocab, opts) when is_list(opts) do
    with {:ok, normalized} <- validate_pairs(pairs) do
      build_dataset(normalized, opts, vocab, nil)
    end
  end

  def from_pairs(pairs, vocab_opts, opts) when is_list(vocab_opts) and is_list(opts) do
    with {:ok, normalized} <- validate_pairs(pairs) do
      build_dataset(normalized, opts, nil, vocab_opts)
    end
  end

  @doc """
  Builds a labeled text dataset from CSV file contents or a file path.

  ## Options

  - `:text_field` — Text column name (default: `"text"`)
  - `:label_field` — Label column name (default: `"label"`)
  - `:vocab` / `:vocab_opts` — Prebuilt vocabulary or vocabulary build options
  - `:max_length`, `:padding_side`, `:truncation_side` — Sequence encoding options
  """
  @spec from_csv(Path.t() | binary()) :: {:ok, Dataset.t()} | {:error, term()}
  def from_csv(input), do: from_csv(input, [])

  @spec from_csv(Path.t() | binary(), keyword()) :: {:ok, Dataset.t()} | {:error, term()}

  def from_csv(input, %Vocabulary{} = vocab) do
    from_csv(input, vocab, [])
  end

  def from_csv(input, opts) when is_list(opts) do
    with {:ok, pairs} <- csv_pairs(input, opts) do
      build_dataset(pairs, opts, explicit_vocab(opts), nil)
    end
  end

  @doc """
  Builds a labeled text dataset from CSV input with an explicit vocabulary or
  vocabulary options.
  """
  @spec from_csv(Path.t() | binary(), Vocabulary.t() | keyword(), keyword()) ::
          {:ok, Dataset.t()} | {:error, term()}
  def from_csv(input, %Vocabulary{} = vocab, opts) when is_list(opts) do
    with {:ok, pairs} <- csv_pairs(input, opts) do
      build_dataset(pairs, opts, vocab, nil)
    end
  end

  def from_csv(input, vocab_opts, opts) when is_list(vocab_opts) and is_list(opts) do
    with {:ok, pairs} <- csv_pairs(input, opts) do
      build_dataset(pairs, opts, nil, vocab_opts)
    end
  end

  @doc """
  Builds a labeled text dataset from JSONL file contents or a file path.

  Blank lines are ignored and each non-blank line must be a JSON object with the
  configured text and label fields.

  ## Options

  - `:text_field` — Text field name (default: `"text"`)
  - `:label_field` — Label field name (default: `"label"`)
  - `:vocab` / `:vocab_opts` — Prebuilt vocabulary or vocabulary build options
  - `:max_length`, `:padding_side`, `:truncation_side` — Sequence encoding options
  """
  @spec from_jsonl(Path.t() | binary()) :: {:ok, Dataset.t()} | {:error, term()}
  def from_jsonl(input), do: from_jsonl(input, [])

  @spec from_jsonl(Path.t() | binary(), keyword()) :: {:ok, Dataset.t()} | {:error, term()}

  def from_jsonl(input, %Vocabulary{} = vocab) do
    from_jsonl(input, vocab, [])
  end

  def from_jsonl(input, opts) when is_list(opts) do
    with {:ok, pairs} <- jsonl_pairs(input, opts) do
      build_dataset(pairs, opts, explicit_vocab(opts), nil)
    end
  end

  @doc """
  Builds a labeled text dataset from JSONL input with an explicit vocabulary or
  vocabulary options.
  """
  @spec from_jsonl(Path.t() | binary(), Vocabulary.t() | keyword(), keyword()) ::
          {:ok, Dataset.t()} | {:error, term()}
  def from_jsonl(input, %Vocabulary{} = vocab, opts) when is_list(opts) do
    with {:ok, pairs} <- jsonl_pairs(input, opts) do
      build_dataset(pairs, opts, vocab, nil)
    end
  end

  def from_jsonl(input, vocab_opts, opts) when is_list(vocab_opts) and is_list(opts) do
    with {:ok, pairs} <- jsonl_pairs(input, opts) do
      build_dataset(pairs, opts, nil, vocab_opts)
    end
  end

  @doc """
  Builds an Axon text-classification model graph.

  The graph takes `{batch, max_length}` integer token ids and outputs class
  logits. It embeds tokens, pools over the sequence axis, and applies a dense
  output head.

  ## Options

  - `:vocab_size` — Vocabulary size (required)
  - `:embedding_dim` — Embedding dimension (default: 64)
  - `:max_length` — Sequence length (default: 64)
  - `:classes` — Number of output classes (required)
  - `:pooling` — `:mean` (default) or `:max`
  - `:hidden_units` — Optional dense hidden layer size
  - `:dropout` — Dropout rate (default: 0.2)
  """
  @spec classifier_model(keyword()) :: Axon.t() | {:error, :axon_not_available}
  def classifier_model(opts \\ []) do
    if not Code.ensure_loaded?(Axon) do
      {:error, :axon_not_available}
    else
      build_classifier_model(opts)
    end
  end

  # ── Dataset helpers ──────────────────────────────────────────────

  defp explicit_vocab(opts) do
    case Keyword.get(opts, :vocab) do
      %Vocabulary{} = vocab -> vocab
      nil -> nil
      other -> raise ArgumentError, "invalid :vocab option: #{inspect(other)}"
    end
  end

  defp validate_pairs(pairs) do
    pairs = Enum.to_list(pairs)

    if pairs == [] do
      {:error, "cannot build a text dataset from an empty pair list"}
    else
      pairs
      |> Enum.with_index(1)
      |> Enum.reduce_while({:ok, []}, fn {pair, index}, {:ok, acc} ->
        case normalize_pair(pair, index) do
          {:ok, normalized} -> {:cont, {:ok, [normalized | acc]}}
          {:error, _} = error -> {:halt, error}
        end
      end)
      |> case do
        {:ok, normalized} -> {:ok, Enum.reverse(normalized)}
        {:error, _} = error -> error
      end
    end
  end

  defp normalize_pair({text, label}, index) when is_binary(text) and is_binary(label) do
    if String.trim(text) == "" or String.trim(label) == "" do
      {:error, "text pair #{index} has an empty text or label value"}
    else
      {:ok, {text, label}}
    end
  end

  defp normalize_pair({text, label}, _index)
       when is_binary(text) and is_atom(label) and not is_nil(label) do
    {:ok, {text, to_string(label)}}
  end

  defp normalize_pair({text, label}, _index) when is_binary(text) and is_number(label) do
    {:ok, {text, to_string(label)}}
  end

  defp normalize_pair(pair, index) do
    {:error, "text pair #{index} must be {text, label}, got: #{inspect(pair)}"}
  end

  defp build_dataset(pairs, opts, explicit_vocab, vocab_opts_override) do
    try do
      texts = Enum.map(pairs, fn {text, _label} -> text end)
      labels = Enum.map(pairs, fn {_text, label} -> label end)

      vocab =
        explicit_vocab ||
          build_vocab_from_texts(texts, opts, vocab_opts_override)

      with {:ok, classes, label_to_index} <- resolve_classes(labels, opts),
           {:ok, target_ids} <- encode_labels(labels, label_to_index) do
        max_length = Keyword.get(opts, :max_length, 64)
        encoding_opts = encoding_options(opts, max_length)
        ids = encode_batch(texts, vocab, encoding_opts)
        targets = Nx.tensor(target_ids, type: :s64)

        metadata = %{
          modality: :text,
          task: :classification,
          vocab: vocab,
          classes: classes,
          label_to_index: label_to_index,
          max_length: max_length,
          padding_side: Keyword.get(encoding_opts, :padding_side, :right),
          truncation_side: Keyword.get(encoding_opts, :truncation_side, :right),
          pad_id: Keyword.get(encoding_opts, :pad_id, Vocabulary.pad_id(vocab)),
          unk_id: Keyword.get(encoding_opts, :unk_id, Vocabulary.unk_id(vocab))
        }

        {:ok, Dataset.new(ids, targets, metadata)}
      else
        {:error, _} = error -> error
      end
    rescue
      e -> {:error, Exception.message(e)}
    end
  end

  defp resolve_classes(labels, opts) do
    cond do
      Keyword.has_key?(opts, :label_to_index) ->
        label_to_index = normalize_label_to_index(Keyword.get(opts, :label_to_index))

        classes =
          label_to_index |> Enum.sort_by(fn {_label, id} -> id end) |> Enum.map(&elem(&1, 0))

        {:ok, classes, label_to_index}

      Keyword.has_key?(opts, :classes) ->
        classes =
          opts
          |> Keyword.get(:classes)
          |> Enum.map(&normalize_label/1)
          |> Enum.uniq()

        if classes == [] do
          {:error, "classes must not be empty"}
        else
          {:ok, classes, classes |> Enum.with_index() |> Map.new()}
        end

      true ->
        classes = labels |> Enum.uniq() |> Enum.sort()
        {:ok, classes, classes |> Enum.with_index() |> Map.new()}
    end
  end

  defp normalize_label_to_index(label_to_index) when is_map(label_to_index) do
    Map.new(label_to_index, fn {label, id} -> {normalize_label(label), id} end)
  end

  defp normalize_label_to_index(label_to_index) when is_list(label_to_index) do
    Map.new(label_to_index, fn {label, id} -> {normalize_label(label), id} end)
  end

  defp normalize_label(label) when is_binary(label), do: label
  defp normalize_label(label) when is_atom(label) and not is_nil(label), do: to_string(label)
  defp normalize_label(label) when is_number(label), do: to_string(label)
  defp normalize_label(label), do: inspect(label)

  defp encode_labels(labels, label_to_index) do
    labels
    |> Enum.with_index(1)
    |> Enum.reduce_while({:ok, []}, fn {label, index}, {:ok, acc} ->
      case Map.fetch(label_to_index, label) do
        {:ok, id} ->
          {:cont, {:ok, [id | acc]}}

        :error ->
          {:halt,
           {:error,
            "unknown label #{inspect(label)} at pair #{index}; expected one of #{inspect(Map.keys(label_to_index) |> Enum.sort())}"}}
      end
    end)
    |> case do
      {:ok, ids} -> {:ok, Enum.reverse(ids)}
      {:error, _} = error -> error
    end
  end

  defp build_vocab_from_texts(texts, opts, vocab_opts_override) do
    vocab_opts =
      opts
      |> Keyword.take(@vocabulary_option_keys)
      |> Keyword.merge(Keyword.get(opts, :vocab_opts, []))
      |> Keyword.merge(vocab_opts_override || [])

    Vocabulary.build(texts, vocab_opts)
  end

  defp encoding_options(opts, max_length) do
    opts
    |> Keyword.take(@encoding_option_keys)
    |> Keyword.put(:max_length, max_length)
  end

  # ── Sequence encoding ────────────────────────────────────────────

  defp encode_rows(texts, vocab, opts) do
    texts = Enum.to_list(texts)
    max_length = Keyword.get(opts, :max_length, 64)
    padding_side = Keyword.get(opts, :padding_side, :right)
    truncation_side = Keyword.get(opts, :truncation_side, :right)
    pad_id = Keyword.get(opts, :pad_id, Vocabulary.pad_id(vocab))

    validate_max_length!(max_length)
    validate_side!(padding_side, :padding_side)
    validate_side!(truncation_side, :truncation_side)

    results =
      Enum.map(texts, fn text ->
        unless is_binary(text) do
          raise ArgumentError, "texts must be strings, got: #{inspect(text)}"
        end

        ids = encode_sequence(text, vocab, Keyword.put(opts, :truncation_side, truncation_side))
        valid_length = length(ids)
        padding_length = max_length - valid_length
        padding = List.duplicate(pad_id, padding_length)

        padded_ids =
          case padding_side do
            :left -> padding ++ ids
            :right -> ids ++ padding
          end

        mask_ones = List.duplicate(1, valid_length)
        mask_zeros = List.duplicate(0, padding_length)

        mask =
          case padding_side do
            :left -> mask_zeros ++ mask_ones
            :right -> mask_ones ++ mask_zeros
          end

        {padded_ids, mask, valid_length}
      end)

    {rows, masks, lengths} =
      Enum.reduce(results, {[], [], []}, fn {row, mask, length}, {rows, masks, lengths} ->
        {[row | rows], [mask | masks], [length | lengths]}
      end)

    {Enum.reverse(rows), Enum.reverse(masks), Enum.reverse(lengths)}
  end

  defp rows_to_tensor([], max_length) do
    Nx.tensor([], type: :s64) |> Nx.reshape({0, max_length})
  end

  defp rows_to_tensor(rows, _max_length), do: Nx.tensor(rows, type: :s64)

  defp truncate_ids(ids, nil, _side), do: ids

  defp truncate_ids(ids, max_length, side) do
    validate_max_length!(max_length)

    if length(ids) <= max_length do
      ids
    else
      case side do
        :left -> Enum.take(ids, -max_length)
        :right -> Enum.take(ids, max_length)
      end
    end
  end

  defp validate_max_length!(max_length) do
    if not (is_integer(max_length) and max_length > 0) do
      raise ArgumentError, ":max_length must be a positive integer, got: #{inspect(max_length)}"
    end
  end

  defp validate_side!(side, _name) when side in [:left, :right], do: :ok

  defp validate_side!(side, name) do
    raise ArgumentError, "#{name} must be :left or :right, got: #{inspect(side)}"
  end

  # ── CSV / JSONL ingestion ────────────────────────────────────────

  defp read_input(input) when is_binary(input) do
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

  defp read_input(other) do
    {:error, "expected a file path or binary contents, got: #{inspect(other)}"}
  end

  defp csv_pairs(input, opts) do
    with {:ok, contents} <- read_input(input),
         {:ok, parsed} <- Dala.ML.CSV.parse(contents) do
      text_field = Keyword.get(opts, :text_field, "text") |> to_string()
      label_field = Keyword.get(opts, :label_field, "label") |> to_string()

      with {:ok, text_index} <- find_header(parsed.headers, text_field, "text"),
           {:ok, label_index} <- find_header(parsed.headers, label_field, "label") do
        pairs =
          parsed.rows
          |> Enum.with_index(2)
          |> Enum.reduce_while({:ok, []}, fn {row, row_number}, {:ok, acc} ->
            text = Enum.at(row, text_index)
            label = Enum.at(row, label_index)

            case csv_row_pair(text, label, row_number, text_field, label_field) do
              {:ok, pair} -> {:cont, {:ok, [pair | acc]}}
              {:error, _} = error -> {:halt, error}
            end
          end)

        case pairs do
          {:ok, []} -> {:error, "CSV contains no data rows"}
          {:ok, pairs} -> {:ok, Enum.reverse(pairs)}
          {:error, _} = error -> error
        end
      end
    else
      {:error, %Jason.DecodeError{} = _} -> {:error, "Invalid CSV input"}
      {:error, reason} -> {:error, "CSV parse error: #{reason}"}
    end
  end

  defp find_header(headers, field, kind) do
    case Enum.find_index(headers, &(&1 == field)) do
      nil -> {:error, "CSV missing required #{kind} column #{inspect(field)}"}
      index -> {:ok, index}
    end
  end

  defp csv_row_pair(text, label, row_number, text_field, label_field) do
    cond do
      not is_binary(text) or String.trim(text) == "" ->
        {:error, "CSV row #{row_number} missing text field #{inspect(text_field)}"}

      not is_binary(label) or String.trim(label) == "" ->
        {:error, "CSV row #{row_number} missing label field #{inspect(label_field)}"}

      true ->
        {:ok, {text, label}}
    end
  end

  defp jsonl_pairs(input, opts) do
    with {:ok, contents} <- read_input(input) do
      text_field = Keyword.get(opts, :text_field, "text") |> to_string()
      label_field = Keyword.get(opts, :label_field, "label") |> to_string()

      contents
      |> String.split("\n")
      |> Enum.with_index(1)
      |> Enum.reduce_while({:ok, []}, fn {line, line_number}, {:ok, acc} ->
        case parse_jsonl_line(line, line_number, text_field, label_field) do
          :skip -> {:cont, {:ok, acc}}
          {:ok, pair} -> {:cont, {:ok, [pair | acc]}}
          {:error, _} = error -> {:halt, error}
        end
      end)
      |> case do
        {:ok, []} -> {:error, "JSONL contains no records"}
        {:ok, pairs} -> {:ok, Enum.reverse(pairs)}
        {:error, _} = error -> error
      end
    end
  end

  defp parse_jsonl_line(line, line_number, text_field, label_field) do
    if String.trim(line) == "" do
      :skip
    else
      with {:ok, decoded} <- decode_json_line(line, line_number),
           :ok <- ensure_json_object(decoded, line_number),
           {:ok, pair} <- extract_json_pair(decoded, line_number, text_field, label_field) do
        {:ok, pair}
      end
    end
  end

  defp decode_json_line(line, line_number) do
    case Jason.decode(line) do
      {:ok, decoded} ->
        {:ok, decoded}

      {:error, error} ->
        {:error, "invalid JSON on line #{line_number}: #{Exception.message(error)}"}
    end
  end

  defp ensure_json_object(%{} = _decoded, _line_number), do: :ok

  defp ensure_json_object(_decoded, line_number) do
    {:error, "JSONL line #{line_number} must be a JSON object"}
  end

  defp extract_json_pair(decoded, line_number, text_field, label_field) do
    text = Map.get(decoded, text_field)
    label = Map.get(decoded, label_field)

    cond do
      not is_binary(text) or String.trim(text) == "" ->
        {:error, "JSONL line #{line_number} missing text field #{inspect(text_field)}"}

      is_nil(label) ->
        {:error, "JSONL line #{line_number} missing label field #{inspect(label_field)}"}

      true ->
        {:ok, {text, label_to_string(label)}}
    end
  end

  defp label_to_string(label) when is_binary(label), do: label
  defp label_to_string(label) when is_number(label), do: to_string(label)
  defp label_to_string(label) when is_atom(label), do: to_string(label)
  defp label_to_string(label), do: inspect(label)

  # ── Model preset ─────────────────────────────────────────────────

  defp build_classifier_model(opts) do
    vocab_size = Keyword.fetch!(opts, :vocab_size)
    embedding_dim = Keyword.get(opts, :embedding_dim, 64)
    max_length = Keyword.get(opts, :max_length, 64)
    classes = Keyword.fetch!(opts, :classes)
    pooling = Keyword.get(opts, :pooling, :mean)
    hidden_units = Keyword.get(opts, :hidden_units)
    dropout = Keyword.get(opts, :dropout, 0.2)

    input = Axon.input("tokens", shape: {nil, max_length})
    embedded = Axon.embedding(input, vocab_size, embedding_dim)

    pooled =
      case pooling do
        :mean ->
          Axon.nx(embedded, fn tensor -> Nx.mean(tensor, axes: [1]) end)

        :max ->
          Axon.nx(embedded, fn tensor -> Nx.reduce_max(tensor, axes: [1]) end)

        other ->
          raise ArgumentError, "unsupported pooling strategy: #{inspect(other)}"
      end

    pooled =
      if is_integer(hidden_units) and hidden_units > 0 do
        Axon.dense(pooled, hidden_units, activation: :relu)
      else
        pooled
      end

    pooled
    |> Axon.dropout(rate: dropout)
    |> Axon.dense(classes)
  end

  defp format_reason(reason) when is_binary(reason), do: reason
  defp format_reason(reason) when is_atom(reason), do: Atom.to_string(reason)
  defp format_reason(reason), do: inspect(reason)
end
