defmodule Dala.ML.Model do
  @moduledoc """
  Model management and portable model handles for Dala ML.

  Handles model download, caching, compilation, and versioning. Models are
  stored in the app's private directory and can be hot-swapped without app
  restart.

  `%Dala.ML.Model{}` is also the portable handle returned by high-level
  training workflows and used by unified inference. Trained models can be
  saved with `save/2` and restored with `load/1`; the artifact contains the
  fitted preprocessing, class labels, backend model state, and metadata.

  Saved model artifacts are trusted application artifacts. They use a versioned
  binary header, checksum, and safe term decoding to guard against corruption
  and accidental format mismatches, but they are not a sandbox for adversarial
  code execution. Artifacts also require compatible Dala and ML dependency
  versions.

  ## Cache Usage

      # Download a model from URL
      {:ok, model_info} = Dala.ML.Model.download("https://example.com/model.mlmodel")

      # List cached models
      models = Dala.ML.Model.cached_models()

      # Get model path for loading
      path = Dala.ML.Model.path("my_model")

      # Delete a cached model
      :ok = Dala.ML.Model.delete("my_model")
  """

  @models_dir "ml_models"
  @artifact_magic "DMLM"
  @artifact_format_version 1

  @type t :: %__MODULE__{
          id: String.t() | nil,
          format_version: non_neg_integer(),
          kind: :trained | :backend | nil,
          modality: :tabular | :text | :vision | nil,
          task: :classification | :regression | nil,
          backend: :axon | :exburn | :coreml | :onnx | nil,
          model: term(),
          preprocessing: map() | nil,
          classes: [term()] | nil,
          resource: map() | nil,
          metadata: map(),
          training: map()
        }

  defstruct id: nil,
            format_version: @artifact_format_version,
            kind: nil,
            modality: nil,
            task: nil,
            backend: nil,
            model: nil,
            preprocessing: nil,
            classes: nil,
            resource: nil,
            metadata: %{},
            training: %{}

  @doc """
  Generates a unique identifier suitable for a model handle or native resource.
  """
  @spec unique_id(atom() | String.t()) :: String.t()
  def unique_id(prefix \\ "model") do
    suffix = :crypto.strong_rand_bytes(4) |> Base.encode16(case: :lower)
    "#{prefix}_#{System.unique_integer([:positive])}_#{suffix}"
  end

  @doc """
  Returns the directory where models are cached.
  """
  @spec cache_dir() :: String.t()
  def cache_dir do
    dir = Path.join([:code.priv_dir(:dala), @models_dir])
    File.mkdir_p!(dir)
    dir
  end

  @doc """
  Downloads a model from a URL and caches it locally.

  ## Options

  - `:name` — Custom name for the model (defaults to filename from URL)
  - `:checksum` — Expected SHA256 checksum for verification
  - `:force` — Overwrite existing cached model (default: false)
  """
  @spec download(String.t(), keyword()) :: {:ok, map()} | {:error, term()}
  def download(url, opts \\ []) do
    name = Keyword.get(opts, :name, filename_from_url(url))
    dest = Path.join(cache_dir(), name)

    if File.exists?(dest) and not Keyword.get(opts, :force, false) do
      {:ok, %{name: name, path: dest, cached: true}}
    else
      case http_get(url) do
        {:ok, data} ->
          if checksum_valid?(data, opts[:checksum]) do
            File.write!(dest, data)
            {:ok, %{name: name, path: dest, size: byte_size(data), cached: false}}
          else
            {:error, "Checksum mismatch"}
          end

        {:error, reason} ->
          {:error, reason}
      end
    end
  end

  @doc """
  Returns a list of cached model info maps.
  """
  @spec cached_models() :: [map()]
  def cached_models do
    cache_dir()
    |> File.ls!()
    |> Enum.map(fn name ->
      path = Path.join(cache_dir(), name)
      stat = File.stat!(path)

      %{
        name: name,
        path: path,
        size: stat.size,
        modified: stat.mtime
      }
    end)
  end

  @doc """
  Returns the local path for a cached model by name.
  """
  @spec path(String.t()) :: String.t() | nil
  def path(name) do
    p = Path.join(cache_dir(), name)
    if File.exists?(p), do: p, else: nil
  end

  @doc """
  Deletes a cached model.
  """
  @spec delete(String.t()) :: :ok | {:error, term()}
  def delete(name) do
    case path(name) do
      nil -> {:error, "Model not found: #{name}"}
      p -> File.rm(p)
    end
  end

  @doc """
  Clears all cached models.
  """
  @spec clear_cache() :: :ok
  def clear_cache do
    cache_dir()
    |> File.ls!()
    |> Enum.each(&File.rm(Path.join(cache_dir(), &1)))

    :ok
  end

  @doc """
  Returns the total size of all cached models in bytes.
  """
  @spec cache_size() :: non_neg_integer()
  def cache_size do
    cached_models()
    |> Enum.map(& &1.size)
    |> Enum.sum()
  end

  @doc """
  Saves a trained model handle to a portable artifact.

  Only `%Dala.ML.Model{kind: :trained}` handles can be saved. The file contains
  a versioned header, a SHA-256 checksum, and a compressed Erlang term payload.
  The write is performed through a temporary sibling file and renamed into
  place so partial artifacts are not left behind on failure.
  """
  @spec save(t(), Path.t()) :: :ok | {:error, term()}
  def save(%__MODULE__{} = model, path) when is_binary(path) do
    cond do
      model.kind != :trained ->
        {:error, "only trained models can be saved, got kind: #{inspect(model.kind)}"}

      model.format_version != @artifact_format_version ->
        {:error, "Unsupported model format version: #{inspect(model.format_version)}"}

      true ->
        write_artifact(model, path)
    end
  end

  def save(%__MODULE__{}, path) do
    {:error, "model artifact path must be a string, got: #{inspect(path)}"}
  end

  def save(other, _path) do
    {:error, "expected a %Dala.ML.Model{}, got: #{inspect(other)}"}
  end

  @doc """
  Loads a trained model handle from an artifact written by `save/2`.

  Validates the artifact magic, format version, payload size, and SHA-256
  checksum before decoding the payload with `:erlang.binary_to_term/2` in safe
  mode. Any malformed, corrupt, or unsupported artifact returns an error tuple.
  """
  @spec load(Path.t()) :: {:ok, t()} | {:error, term()}
  def load(path) when is_binary(path) do
    case File.read(path) do
      {:ok, binary} ->
        decode_artifact(binary)

      {:error, :enoent} ->
        {:error, "model artifact not found: #{path}"}

      {:error, reason} ->
        {:error, "failed to read model artifact #{path}: #{format_reason(reason)}"}
    end
  end

  def load(path) do
    {:error, "model artifact path must be a string, got: #{inspect(path)}"}
  end

  @doc """
  Wraps an Axon graph/params pair as a backend inference handle.
  """
  @spec from_axon(term(), keyword()) :: {:ok, t()} | {:error, term()}
  def from_axon(source, opts \\ []), do: Dala.ML.Inference.from_axon(source, opts)

  @doc """
  Wraps a compiled ExBurn model as a backend inference handle.
  """
  @spec from_exburn(term(), keyword()) :: {:ok, t()} | {:error, term()}
  def from_exburn(model, opts \\ []), do: Dala.ML.Inference.from_exburn(model, opts)

  @doc """
  Loads a CoreML model file and returns a backend inference handle.
  """
  @spec load_coreml(String.t(), keyword()) :: {:ok, t()} | {:error, term()}
  def load_coreml(path, opts \\ []), do: Dala.ML.Inference.load_coreml(path, opts)

  @doc """
  Loads an ONNX model and returns a backend inference handle.
  """
  @spec load_onnx(String.t() | {:binary, binary()}, keyword()) :: {:ok, t()} | {:error, term()}
  def load_onnx(source, opts \\ []), do: Dala.ML.Inference.load_onnx(source, opts)

  @doc """
  Releases native resources held by a backend model handle.

  CoreML and ONNX handles free their native resources. Pure BEAM handles return
  `:ok`.
  """
  @spec release(term()) :: :ok | {:error, term()}
  def release(model), do: Dala.ML.Inference.release(model)

  @doc """
  Returns a summary map for a model handle.

  The summary includes handle metadata, modality/task information, class labels,
  a preprocessing summary (with model/vocabulary payloads reduced to sizes and
  settings), a training summary, and resource information. Non-model values
  return an error tuple.
  """
  @spec info(term()) :: {:ok, map()} | {:error, term()}
  def info(%__MODULE__{} = model) do
    {:ok,
     %{
       id: model.id,
       format_version: model.format_version,
       kind: model.kind,
       modality: model.modality,
       task: model.task,
       backend: model.backend,
       classes: model.classes,
       preprocessing: summarize_preprocessing(model.preprocessing),
       metadata: model.metadata,
       training: summarize_training(model.training),
       resource: resource_info(model.resource)
     }}
  end

  def info(other) do
    {:error, "expected a %Dala.ML.Model{}, got: #{inspect(other)}"}
  end

  # ---------------------------------------------------------------------------
  # Info helpers
  # ---------------------------------------------------------------------------

  defp summarize_preprocessing(nil), do: nil

  defp summarize_preprocessing(%{} = preprocessing) do
    preprocessing
    |> summarize_encoder()
    |> summarize_vocab()
  end

  defp summarize_preprocessing(other), do: other

  defp summarize_encoder(%{encoder: %{__struct__: Dala.ML.Unstructured.Encoder} = encoder} = prep) do
    summary = %{
      feature_columns: encoder.feature_columns,
      num_features: encoder.num_features,
      target: encoder.target,
      task: encoder.task,
      classes: encoder.classes,
      missing: encoder.missing,
      numeric_scaling: encoder.numeric_scaling,
      categorical_encoding: encoder.categorical_encoding
    }

    prep
    |> Map.put(:encoder, summary)
    |> Map.put_new(:feature_columns, encoder.feature_columns)
    |> Map.put_new(:num_features, encoder.num_features)
    |> Map.put_new(:target, encoder.target)
  end

  defp summarize_encoder(preprocessing), do: preprocessing

  defp summarize_vocab(%{vocab: %{__struct__: Dala.ML.Text.Vocabulary} = vocab} = prep) do
    prep
    |> Map.delete(:vocab)
    |> Map.put(:vocab_size, length(vocab.tokens))
    |> Map.put(:vocab_mode, vocab.mode)
  end

  defp summarize_vocab(preprocessing), do: preprocessing

  defp summarize_training(training) when training == %{}, do: %{}

  defp summarize_training(%{} = training) do
    history = Map.get(training, :history, [])

    training
    |> Map.put_new(:history, history)
    |> Map.put_new(:history_size, length(history))
  end

  defp summarize_training(other), do: other

  defp resource_info(nil), do: %{live_resource: false}

  defp resource_info(%{type: :coreml, identifier: identifier} = resource) do
    %{
      type: :coreml,
      identifier: identifier,
      live_resource: coreml_live?(identifier),
      details: Map.drop(resource, [:type, :identifier])
    }
  end

  defp resource_info(%{type: :onnx, session_id: session_id} = resource) do
    %{
      type: :onnx,
      session_id: session_id,
      live_resource: onnx_live?(),
      details: Map.drop(resource, [:type, :session_id])
    }
  end

  defp resource_info(resource) when is_map(resource) do
    Map.put(resource, :live_resource, Map.get(resource, :live_resource, false))
  end

  defp resource_info(other), do: %{details: other, live_resource: false}

  defp coreml_live?(identifier) do
    Dala.ML.ios?() and Code.ensure_loaded?(Dala.Native) and
      function_exported?(Dala.Native, :coreml_is_model_loaded, 1) and
      Dala.ML.CoreML.loaded?(identifier) == true
  rescue
    _ -> false
  end

  defp onnx_live? do
    case Dala.ML.ONNX.runtime_available?() do
      true -> true
      _other -> false
    end
  rescue
    _ -> false
  end

  # ---------------------------------------------------------------------------
  # Artifact helpers
  # ---------------------------------------------------------------------------

  defp write_artifact(model, path) do
    payload = :erlang.term_to_binary(model, [:compressed])
    checksum = :crypto.hash(:sha256, payload)

    artifact =
      <<
        @artifact_magic,
        @artifact_format_version::16-big,
        checksum::binary-size(32),
        byte_size(payload)::64-big,
        payload::binary
      >>

    parent = Path.dirname(path)
    tmp_path = "#{path}.tmp-#{System.unique_integer([:positive])}"

    with :ok <- File.mkdir_p(parent),
         :ok <- File.write(tmp_path, artifact),
         :ok <- File.rename(tmp_path, path) do
      :ok
    else
      {:error, reason} ->
        File.rm(tmp_path)
        {:error, "failed to write model artifact #{path}: #{format_reason(reason)}"}
    end
  rescue
    e -> {:error, "failed to save model artifact: #{Exception.message(e)}"}
  end

  defp decode_artifact(<<
         @artifact_magic,
         version::16-big,
         checksum::binary-size(32),
         size::64-big,
         payload::binary
       >>) do
    cond do
      version != @artifact_format_version ->
        {:error, "Unsupported model artifact format version: #{version}"}

      byte_size(payload) != size ->
        {:error,
         "Invalid model artifact payload size: expected #{size}, got #{byte_size(payload)}"}

      :crypto.hash(:sha256, payload) != checksum ->
        {:error, "Invalid model artifact checksum"}

      true ->
        decode_payload(payload)
    end
  end

  defp decode_artifact(<<@artifact_magic, _rest::binary>>) do
    {:error, "Invalid model artifact header"}
  end

  defp decode_artifact(_binary) do
    {:error, "Invalid model artifact: missing DMLM header"}
  end

  defp decode_payload(payload) do
    decoded = :erlang.binary_to_term(payload, [:safe])

    case decoded do
      %__MODULE__{kind: :trained} = model ->
        if model.format_version == @artifact_format_version do
          {:ok, model}
        else
          {:error, "Unsupported model format version: #{inspect(model.format_version)}"}
        end

      %__MODULE__{} = model ->
        {:error, "model artifact does not contain a trained model: #{inspect(model.kind)}"}

      other ->
        {:error,
         "Invalid model artifact payload: expected %Dala.ML.Model{}, got: #{inspect(other)}"}
    end
  rescue
    e -> {:error, "Invalid model artifact payload: #{Exception.message(e)}"}
  end

  defp format_reason(reason) when is_binary(reason), do: reason
  defp format_reason(reason) when is_atom(reason), do: Atom.to_string(reason)
  defp format_reason(reason), do: inspect(reason)

  @doc """
  Compiles a CoreML model (.mlmodel → .mlmodelc) for faster loading.

  Only relevant on iOS. On other platforms, returns the path unchanged.
  """
  @spec compile(String.t()) :: {:ok, String.t()} | {:error, term()}
  def compile(model_path) do
    if Dala.ML.ios?() do
      compiled = model_path <> "c"

      case System.cmd("xcrun", ["coremlc", "compile", model_path, compiled]) do
        {_, 0} -> {:ok, compiled}
        {err, _} -> {:error, "CoreML compilation failed: #{err}"}
      end
    else
      {:ok, model_path}
    end
  end

  # ---------------------------------------------------------------------------
  # Private
  # ---------------------------------------------------------------------------

  defp filename_from_url(url) do
    uri = URI.parse(url)
    Path.basename(uri.path) || "model_#{:erlang.unique_integer([:positive])}"
  end

  defp http_get(url) do
    case :httpc.request(:get, {String.to_charlist(url), []}, [], []) do
      {:ok, {{_, 200, _}, _, body}} ->
        {:ok, :erlang.list_to_binary(body)}

      {:ok, {{_, status, _}, _, _}} ->
        {:error, "HTTP #{status}"}

      {:error, reason} ->
        {:error, inspect(reason)}
    end
  end

  defp checksum_valid?(_data, nil), do: true

  defp checksum_valid?(data, expected) do
    actual = :crypto.hash(:sha256, data) |> Base.encode16(case: :lower)
    actual == String.downcase(expected)
  end
end
