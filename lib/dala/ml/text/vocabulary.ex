defmodule Dala.ML.Text.Vocabulary do
  @compile {:no_warn_undefined, [Nx]}

  @moduledoc """
  Token vocabulary for Dala text training.

  Supports word and character tokenization modes, configurable special tokens
  (default: `pad` and `unk`), deterministic frequency-ranked vocabularies, and
  JSON persistence.

  ## Examples

      vocab = Dala.ML.Text.Vocabulary.build(["the cat sat", "the dog sat"])

      Dala.ML.Text.Vocabulary.encode("the cat", vocab)
      #=> [2, 3]

      Dala.ML.Text.Vocabulary.decode([2, 3], vocab)
      #=> "the cat"
  """

  @type t :: %__MODULE__{
          tokens: [String.t()],
          token_to_id: %{String.t() => non_neg_integer()},
          mode: :word | :char,
          lower: boolean(),
          punctuation: :strip | :keep,
          special_tokens: %{atom() => non_neg_integer()}
        }

  defstruct [
    :tokens,
    :token_to_id,
    :mode,
    :lower,
    :punctuation,
    :special_tokens
  ]

  @special_order [:pad, :unk, :bos, :eos]
  @punctuation [
    ".",
    ",",
    "!",
    "?",
    ";",
    ":",
    "'",
    "\"",
    "(",
    ")",
    "[",
    "]",
    "{",
    "}",
    "<",
    ">",
    "/",
    "\\",
    "|",
    "@",
    "#",
    "$",
    "%",
    "^",
    "&",
    "*",
    "+",
    "=",
    "~",
    "`",
    "_",
    "-"
  ]

  @doc """
  Builds a vocabulary from a corpus.

  `corpus` can be a single text string or an enumerable of text strings.

  ## Options

  - `:mode` — `:word` (default) or `:char`
  - `:lower` — Lowercase text (default: `true` for word, `false` for char)
  - `:punctuation` — `:strip` (default for word) or `:keep` (default for char)
  - `:min_frequency` — Minimum token frequency to include (default: 1)
  - `:max_vocab_size` — Maximum number of non-special tokens
  - `:specials` — Map or keyword list of special roles to token strings
    (defaults to `pad: "<pad>", unk: "<unk>"`)
  """
  @spec build(Enumerable.t() | String.t(), keyword()) :: t()
  def build(corpus, opts \\ []) do
    mode = Keyword.get(opts, :mode, :word)
    validate_mode!(mode)

    lower = Keyword.get(opts, :lower, default_lower(mode))
    punctuation = Keyword.get(opts, :punctuation, default_punctuation(mode))
    validate_punctuation!(punctuation)

    min_frequency = Keyword.get(opts, :min_frequency, 1)
    max_vocab_size = Keyword.get(opts, :max_vocab_size)
    specials = normalize_specials(Keyword.get(opts, :specials))
    special_strings = Map.values(specials)
    special_set = MapSet.new(special_strings)

    frequencies =
      corpus
      |> corpus_documents()
      |> Enum.flat_map(fn text ->
        tokenize(text, mode: mode, lower: lower, punctuation: punctuation)
      end)
      |> Enum.reject(&MapSet.member?(special_set, &1))
      |> Enum.frequencies()

    ranked_tokens =
      frequencies
      |> Enum.filter(fn {_token, count} -> count >= min_frequency end)
      |> Enum.sort_by(fn {token, count} -> {-count, token} end)
      |> Enum.map(fn {token, _count} -> token end)
      |> limit_tokens(max_vocab_size)

    roles = special_roles(specials)
    special_pairs = Enum.map(roles, fn role -> {role, Map.fetch!(specials, role)} end)

    special_tokens =
      special_pairs |> Enum.with_index() |> Map.new(fn {{role, _str}, id} -> {role, id} end)

    special_token_list = Enum.map(special_pairs, fn {_role, token} -> token end)
    tokens = special_token_list ++ ranked_tokens
    token_to_id = tokens |> Enum.with_index() |> Map.new()

    %__MODULE__{
      tokens: tokens,
      token_to_id: token_to_id,
      mode: mode,
      lower: lower,
      punctuation: punctuation,
      special_tokens: special_tokens
    }
  end

  @doc """
  Tokenizes text according to a vocabulary's mode and normalization settings.
  """
  @spec tokenize(String.t(), t() | keyword()) :: [String.t()]
  def tokenize(text, %__MODULE__{} = vocab) when is_binary(text) do
    tokenize(text,
      mode: vocab.mode,
      lower: vocab.lower,
      punctuation: vocab.punctuation
    )
  end

  def tokenize(text, opts) when is_binary(text) and is_list(opts) do
    mode = Keyword.get(opts, :mode, :word)
    validate_mode!(mode)
    lower = Keyword.get(opts, :lower, default_lower(mode))
    punctuation = Keyword.get(opts, :punctuation, default_punctuation(mode))
    validate_punctuation!(punctuation)

    text = if lower, do: String.downcase(text), else: text

    case mode do
      :word ->
        text
        |> strip_punctuation(punctuation, " ")
        |> normalize_whitespace()
        |> String.split(" ", trim: true)

      :char ->
        text
        |> strip_punctuation(punctuation, "")
        |> String.graphemes()
    end
  end

  @doc """
  Encodes text into a list of token identifier integers.
  """
  @spec encode(String.t(), t(), keyword()) :: [non_neg_integer()]
  def encode(text, %__MODULE__{} = vocab, opts \\ []) when is_binary(text) do
    unk_id = Keyword.get(opts, :unk_id, unk_id(vocab))

    text
    |> tokenize(vocab)
    |> Enum.map(fn token -> Map.get(vocab.token_to_id, token, unk_id) end)
  end

  @doc """
  Decodes token identifier integers back into text.

  ## Options

  - `:skip_special` — Skip special tokens while decoding (default: true)
  """
  @spec decode([non_neg_integer()] | Nx.Tensor.t(), t(), keyword()) :: String.t()
  def decode(ids, %__MODULE__{} = vocab, opts \\ []) do
    ids = if is_struct(ids, Nx.Tensor), do: Nx.to_list(ids), else: ids
    skip_special = Keyword.get(opts, :skip_special, true)

    special_ids =
      if skip_special, do: MapSet.new(Map.values(vocab.special_tokens)), else: MapSet.new()

    tokens =
      ids
      |> Enum.reject(fn id -> MapSet.member?(special_ids, id) end)
      |> Enum.map(fn id -> Enum.at(vocab.tokens, id) end)
      |> Enum.reject(&is_nil/1)

    case vocab.mode do
      :word -> Enum.join(tokens, " ")
      :char -> Enum.join(tokens, "")
    end
  end

  @doc """
  Returns the padding token identifier.
  """
  @spec pad_id(t()) :: non_neg_integer()
  def pad_id(%__MODULE__{special_tokens: specials}), do: Map.get(specials, :pad, 0)

  @doc """
  Returns the unknown token identifier.
  """
  @spec unk_id(t()) :: non_neg_integer()
  def unk_id(%__MODULE__{special_tokens: specials}), do: Map.get(specials, :unk, 1)

  @doc """
  Saves a vocabulary to a JSON file.
  """
  @spec save(t(), Path.t()) :: :ok | {:error, term()}
  def save(%__MODULE__{} = vocab, path) do
    payload = %{
      "version" => 1,
      "mode" => Atom.to_string(vocab.mode),
      "lower" => vocab.lower,
      "punctuation" => Atom.to_string(vocab.punctuation),
      "tokens" => vocab.tokens,
      "special_tokens" =>
        Map.new(vocab.special_tokens, fn {role, id} -> {Atom.to_string(role), id} end)
    }

    case File.write(path, Jason.encode!(payload)) do
      :ok -> :ok
      {:error, reason} -> {:error, format_reason(reason)}
    end
  rescue
    e -> {:error, Exception.message(e)}
  end

  @doc """
  Loads a vocabulary from a JSON file saved with `save/2`.
  """
  @spec load(Path.t()) :: {:ok, t()} | {:error, term()}
  def load(path) do
    case File.read(path) do
      {:ok, contents} -> decode_vocabulary(contents)
      {:error, reason} -> {:error, format_reason(reason)}
    end
  end

  # ── Private ──────────────────────────────────────────────────────

  defp decode_vocabulary(contents) do
    case Jason.decode(contents) do
      {:ok, data} -> build_from_json(data)
      {:error, error} -> {:error, "Invalid vocabulary file: #{Exception.message(error)}"}
    end
  end

  defp build_from_json(%{
         "version" => 1,
         "mode" => mode,
         "lower" => lower,
         "punctuation" => punctuation,
         "tokens" => tokens,
         "special_tokens" => specials
       })
       when is_boolean(lower) and is_list(tokens) and is_map(specials) do
    with {:ok, parsed_mode} <- parse_mode(mode),
         {:ok, parsed_punctuation} <- parse_punctuation(punctuation),
         :ok <- validate_tokens(tokens),
         {:ok, parsed_specials} <- parse_specials(specials, length(tokens)) do
      token_to_id = tokens |> Enum.with_index() |> Map.new()

      {:ok,
       %__MODULE__{
         tokens: tokens,
         token_to_id: token_to_id,
         mode: parsed_mode,
         lower: lower,
         punctuation: parsed_punctuation,
         special_tokens: parsed_specials
       }}
    end
  end

  defp build_from_json(_data), do: {:error, "Invalid vocabulary file: unexpected schema"}

  defp parse_mode("word"), do: {:ok, :word}
  defp parse_mode("char"), do: {:ok, :char}
  defp parse_mode(other), do: {:error, "Invalid vocabulary file: unknown mode #{inspect(other)}"}

  defp parse_punctuation("strip"), do: {:ok, :strip}
  defp parse_punctuation("keep"), do: {:ok, :keep}

  defp parse_punctuation(other) do
    {:error, "Invalid vocabulary file: unknown punctuation option #{inspect(other)}"}
  end

  defp validate_tokens(tokens) do
    if Enum.all?(tokens, &is_binary/1) do
      :ok
    else
      {:error, "Invalid vocabulary file: tokens must be strings"}
    end
  end

  defp parse_specials(specials, token_count) do
    Enum.reduce_while(specials, {:ok, %{}}, fn {role, id}, {:ok, acc} ->
      with {:ok, role_atom} <- parse_special_role(role),
           :ok <- validate_special_id(id, token_count) do
        {:cont, {:ok, Map.put(acc, role_atom, id)}}
      else
        {:error, _} = error -> {:halt, error}
      end
    end)
    |> case do
      {:ok, parsed} ->
        if Map.has_key?(parsed, :pad) and Map.has_key?(parsed, :unk) do
          {:ok, parsed}
        else
          {:error, "Invalid vocabulary file: missing pad or unk special token"}
        end

      {:error, _} = error ->
        error
    end
  end

  defp parse_special_role("pad"), do: {:ok, :pad}
  defp parse_special_role("unk"), do: {:ok, :unk}
  defp parse_special_role("bos"), do: {:ok, :bos}
  defp parse_special_role("eos"), do: {:ok, :eos}

  defp parse_special_role(other) do
    {:error, "Invalid vocabulary file: unknown special token role #{inspect(other)}"}
  end

  defp validate_special_id(id, token_count) when is_integer(id) and id >= 0 and id < token_count,
    do: :ok

  defp validate_special_id(id, _token_count) do
    {:error, "Invalid vocabulary file: special token id out of range: #{inspect(id)}"}
  end

  defp corpus_documents(corpus) when is_binary(corpus), do: [corpus]

  defp corpus_documents(corpus) do
    corpus
    |> Enum.map(fn
      document when is_binary(document) -> document
      document when is_list(document) -> IO.iodata_to_binary(document)
      document -> to_string(document)
    end)
  end

  defp special_roles(specials) do
    known = Enum.filter(@special_order, &Map.has_key?(specials, &1))

    extra =
      specials
      |> Map.keys()
      |> Enum.reject(&(&1 in @special_order))
      |> Enum.sort()

    known ++ extra
  end

  defp normalize_specials(nil), do: %{pad: "<pad>", unk: "<unk>"}

  defp normalize_specials(specials) when is_list(specials) or is_map(specials) do
    defaults = %{pad: "<pad>", unk: "<unk>"}

    given =
      Map.new(specials, fn {role, token} ->
        unless is_binary(token) do
          raise ArgumentError, "special token for #{inspect(role)} must be a string"
        end

        {role, token}
      end)

    Map.merge(defaults, given)
  end

  defp normalize_specials(other) do
    raise ArgumentError, "invalid :specials option: #{inspect(other)}"
  end

  defp limit_tokens(tokens, nil), do: tokens

  defp limit_tokens(tokens, max) when is_integer(max) and max >= 0 do
    Enum.take(tokens, max)
  end

  defp limit_tokens(_tokens, max) do
    raise ArgumentError, ":max_vocab_size must be a non-negative integer, got: #{inspect(max)}"
  end

  defp default_lower(:word), do: true
  defp default_lower(:char), do: false

  defp default_punctuation(:word), do: :strip
  defp default_punctuation(:char), do: :keep

  defp validate_mode!(mode) when mode in [:word, :char], do: :ok

  defp validate_mode!(mode) do
    raise ArgumentError, "unsupported tokenizer mode: #{inspect(mode)}"
  end

  defp validate_punctuation!(punctuation) when punctuation in [:strip, :keep, true, false],
    do: :ok

  defp validate_punctuation!(punctuation) do
    raise ArgumentError, "unsupported punctuation option: #{inspect(punctuation)}"
  end

  defp strip_punctuation(text, option, replacement) when option in [true, :strip] do
    Enum.reduce(@punctuation, text, fn mark, acc ->
      String.replace(acc, mark, replacement)
    end)
  end

  defp strip_punctuation(text, _option, _replacement), do: text

  defp normalize_whitespace(text) do
    text
    |> String.replace("\r", " ")
    |> String.replace("\n", " ")
    |> String.replace("\t", " ")
  end

  defp format_reason(reason) when is_binary(reason), do: reason
  defp format_reason(reason) when is_atom(reason), do: Atom.to_string(reason)
  defp format_reason(reason), do: inspect(reason)
end
