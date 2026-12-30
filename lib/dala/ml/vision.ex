defmodule Dala.ML.Vision do
  @compile {:no_warn_undefined, [Axon, Nx]}

  @moduledoc """
  Vision training pipeline for Dala ML.

  Provides image dataset loading from class directories or explicit labeled
  pairs, pluggable image decoding (pre-decoded Nx tensors, PPM P3/P6, raw pixel
  binaries with explicit shape, or a custom decoder callback), deterministic
  preprocessing and augmentations, batch collation, and an Axon CNN classifier
  preset.

  Class-folder discovery is deterministic: class directories and file paths are
  sorted lexicographically. `pairs_from_directory/2` exposes the resolved
  `{path, class_name}` pairs and class list for higher-level workflows that need
  to split data before preprocessing. Dataset metadata stores preprocessing
  settings (`size`, `normalization`, `channels`, `image_shape`) so raw images
  can be encoded identically for validation and inference.

  ## Examples

      {:ok, dataset} =
        Dala.ML.Vision.from_directory("data/images",
          size: {32, 32},
          augment: [horizontal_flip: 0.5],
          seed: 42
        )

      model = Dala.ML.Vision.cnn_classifier(input_shape: {32, 32, 3}, classes: 10)

      Dala.ML.Training.train(model, dataset, epochs: 2, batch_size: 16)
  """

  alias Dala.ML.Dataset

  @imagenet_mean [0.485, 0.456, 0.406]
  @imagenet_std [0.229, 0.224, 0.225]
  @default_size {224, 224}
  @training_augment_defaults [
    horizontal_flip: 0.5,
    random_crop: 0.5,
    crop_scale: {0.8, 1.0},
    brightness: 0.1,
    contrast: {0.9, 1.1}
  ]

  @doc """
  Loads an image classification dataset from a directory of class folders.

  Immediate subdirectories are class names (sorted lexicographically) and files
  inside each class directory are discovered in sorted order.

  ## Options

  - `:decoder` — Function `(path_or_binary -> {:ok, tensor} | {:error, reason})`
  - `:size` — Target `{height, width}` (default: `{224, 224}`; `nil` keeps size)
  - `:normalization` — `:minmax` (default), `:imagenet`, `:standard`, `{mean, std}`, or `nil`
  - `:channels` — `:last` (default, NHWC) or `:first` (NCHW)
  - `:augment` — `false`/`nil` (default), `true`, or augmentation keyword list
  - `:seed` — Seed for deterministic augmentations (default: 0)
  - `:image_shape` — Shape for raw pixel binary sources
  - `:image_extensions` — Optional list of allowed file extensions (e.g. `[".ppm"]`)
  """
  @spec from_directory(Path.t(), keyword()) :: {:ok, Dataset.t()} | {:error, term()}
  def from_directory(root, opts \\ []) when is_binary(root) do
    with {:ok, pairs, classes} <- pairs_from_directory(root, opts) do
      pair_opts = Keyword.put(opts, :classes, classes)

      case from_pairs(pairs, pair_opts) do
        {:ok, dataset} ->
          metadata = Map.put(dataset.metadata, :source, root)
          {:ok, %{dataset | metadata: metadata}}

        {:error, _} = error ->
          error
      end
    end
  end

  @doc """
  Resolves an image class directory into deterministic `{path, class_name}` pairs.

  Returns `{:ok, pairs, classes}` where `classes` are the sorted class names and
  `pairs` preserve sorted class and file order. Options:

  - `:image_extensions` — Optional list of allowed file extensions (e.g. `[".ppm"]`)
  """
  @spec pairs_from_directory(Path.t(), keyword()) ::
          {:ok, [{String.t(), String.t()}], [String.t()]} | {:error, term()}
  def pairs_from_directory(root, opts \\ []) when is_binary(root) do
    cond do
      not File.dir?(root) ->
        {:error, "image directory not found: #{root}"}

      true ->
        classes = class_directories(root)

        if classes == [] do
          {:error, "image directory is empty: #{root}"}
        else
          pairs = collect_directory_pairs(root, classes, opts)

          if pairs == [] do
            {:error, "no images found in directory: #{root}"}
          else
            {:ok, pairs, classes}
          end
        end
    end
  end

  @doc """
  Loads an image dataset from an explicit list of `{source, label}` pairs.

  Sources can be Nx tensors, file paths, PPM binaries, raw pixel binaries (with
  `:image_shape`), or values handled by a `:decoder` callback. Sample order is
  preserved.

  ## Options

  Accepts the same preprocessing and decoding options as `from_directory/2`,
  plus `:classes` for explicit class names and `:image_shape`.
  """
  @spec from_pairs(Enumerable.t(), keyword()) :: {:ok, Dataset.t()} | {:error, term()}
  def from_pairs(pairs, opts \\ []) do
    pairs = Enum.to_list(pairs)

    if pairs == [] do
      {:error, "cannot build an image dataset from an empty pair list"}
    else
      with {:ok, classes, label_to_index, label_ids} <- resolve_labels(pairs, opts),
           {:ok, prepared} <- prepare_pairs(pairs, label_ids, opts) do
        {images, labels} = Enum.unzip(prepared)
        inputs = Nx.stack(images)
        targets = Nx.tensor(labels, type: :s64)
        input_shape = inputs |> Nx.shape() |> Tuple.delete_at(0)

        metadata = %{
          modality: :vision,
          task: :classification,
          classes: classes,
          label_to_index: label_to_index,
          input_shape: input_shape,
          image_shape: Keyword.get(opts, :image_shape),
          channels: Keyword.get(opts, :channels, :last),
          normalization: Keyword.get(opts, :normalization, :minmax),
          size: Keyword.get(opts, :size, @default_size)
        }

        {:ok, Dataset.new(inputs, targets, metadata)}
      end
    end
  end

  @doc """
  Decodes an image source into an RGB tensor.

  Default decoding supports already-decoded Nx tensors, PPM (P3/P6) binaries or
  files, and raw pixel binaries when `:image_shape` is provided. Other formats
  require a `:decoder` callback.
  """
  @spec decode(term(), keyword()) :: {:ok, Nx.Tensor.t()} | {:error, term()}
  def decode(source, opts \\ [])

  def decode(%{__struct__: Nx.Tensor} = tensor, _opts) do
    {:ok, ensure_rgb!(tensor)}
  rescue
    e in ArgumentError -> {:error, Exception.message(e)}
  end

  def decode(source, opts) do
    case Keyword.get(opts, :decoder) do
      nil ->
        decode_default(source, opts)

      decoder when is_function(decoder, 1) ->
        decode_with_callback(decoder, source)

      other ->
        {:error, "invalid :decoder option: #{inspect(other)}"}
    end
  end

  @doc """
  Preprocesses a single image `{H, W, C}` or batch `{N, H, W, C}` tensor.

  Converts pixel values to f32 in `[0, 1]`, resizes when `:size` is set,
  applies normalization, and converts channel layout when `:channels` is
  `:first`.
  """
  @spec preprocess(Nx.Tensor.t(), keyword()) :: Nx.Tensor.t()
  def preprocess(%{__struct__: Nx.Tensor} = tensor, opts \\ []) do
    case Nx.shape(tensor) do
      {_n, _h, _w, _c} ->
        preprocess_batch(tensor, opts)

      {_h, _w, _c} ->
        preprocess_image(tensor, opts)

      shape ->
        raise ArgumentError, "expected an image or batch tensor, got shape: #{inspect(shape)}"
    end
  end

  @doc """
  Applies deterministic image augmentations to a single `{H, W, C}` tensor.

  ## Options

  - `:seed` — Base seed (default: 0)
  - `:index` — Sample index mixed into the seed (default: 0)
  - `:horizontal_flip` — Flip probability (default: 0.5)
  - `:random_crop` — Crop probability (default: 0.0)
  - `:crop_scale` — `{min, max}` crop scale range (default: `{0.8, 1.0}`)
  - `:brightness` — Maximum absolute brightness delta (default: 0.0)
  - `:contrast` — `{min, max}` contrast multiplier range (default: `{1.0, 1.0}`)
  """
  @spec augment(Nx.Tensor.t(), keyword()) :: Nx.Tensor.t()
  def augment(%{__struct__: Nx.Tensor} = image, opts \\ []) do
    case Nx.shape(image) do
      {_h, _w, _c} ->
        seed = Keyword.get(opts, :seed, 0)
        index = Keyword.get(opts, :index, 0)
        state = rng_state(seed, index)

        image
        |> maybe_flip(Keyword.get(opts, :horizontal_flip, 0.5), state)
        |> continue_augment(opts)

      shape ->
        raise ArgumentError, "augment/2 expects an {H, W, C} tensor, got shape: #{inspect(shape)}"
    end
  end

  @doc """
  Returns a stream of `{inputs, targets}` batches from a vision dataset.
  """
  @spec to_batches(Dataset.t(), keyword()) :: Enumerable.t()
  def to_batches(%Dataset{} = dataset, opts \\ []) do
    Dataset.batch(dataset, opts)
  end

  @doc """
  Builds an Axon CNN image-classification model graph.

  The final layer outputs class logits.

  ## Options

  - `:input_shape` — `{height, width, channels}` (default: `{32, 32, 3}`)
  - `:classes` — Number of output classes (required)
  - `:channels` — `:last` (default) or `:first`
  - `:filters` — List of conv filter counts (default: `[16, 32]`)
  - `:hidden_units` — Optional dense hidden layer size
  - `:dropout` — Dropout rate before the output layer (default: 0.2)
  """
  @spec cnn_classifier(keyword()) :: Axon.t() | {:error, :axon_not_available}
  def cnn_classifier(opts \\ []) do
    if not Code.ensure_loaded?(Axon) do
      {:error, :axon_not_available}
    else
      build_cnn_classifier(opts)
    end
  end

  # ── Dataset loading ──────────────────────────────────────────────

  defp class_directories(root) do
    root
    |> File.ls!()
    |> Enum.reject(&String.starts_with?(&1, "."))
    |> Enum.filter(&File.dir?(Path.join(root, &1)))
    |> Enum.sort()
  end

  defp collect_directory_pairs(root, classes, opts) do
    extensions = Keyword.get(opts, :image_extensions)

    classes
    |> Enum.flat_map(fn class ->
      class_dir = Path.join(root, class)

      class_dir
      |> discover_files()
      |> Enum.filter(&allowed_image_file?(&1, extensions))
      |> Enum.map(fn path -> {path, class} end)
    end)
  end

  defp discover_files(dir) do
    dir
    |> Path.join("**/*")
    |> Path.wildcard()
    |> Enum.filter(&File.regular?/1)
    |> Enum.sort()
  end

  defp allowed_image_file?(path, nil) do
    not String.starts_with?(Path.basename(path), ".")
  end

  defp allowed_image_file?(path, extensions) when is_list(extensions) do
    ext = path |> Path.extname() |> String.downcase()
    Enum.any?(extensions, fn allowed -> String.downcase(allowed) == ext end)
  end

  defp resolve_labels(pairs, opts) do
    raw_labels = Enum.map(pairs, fn {_source, label} -> label end)

    case Keyword.get(opts, :classes) do
      classes when is_list(classes) and classes != [] ->
        resolve_explicit_labels(raw_labels, classes)

      nil ->
        resolve_inferred_labels(raw_labels)

      other ->
        {:error, "invalid :classes option: #{inspect(other)}"}
    end
  end

  defp resolve_explicit_labels(raw_labels, classes) do
    classes = Enum.map(classes, &to_string/1)
    label_to_index = classes |> Enum.with_index() |> Map.new()

    raw_labels
    |> Enum.reduce_while({:ok, []}, fn label, {:ok, acc} ->
      case explicit_label_id(label, classes, label_to_index) do
        {:ok, id} -> {:cont, {:ok, [id | acc]}}
        {:error, _} = error -> {:halt, error}
      end
    end)
    |> case do
      {:ok, ids} -> {:ok, classes, label_to_index, Enum.reverse(ids)}
      {:error, _} = error -> error
    end
  end

  defp explicit_label_id(label, classes, _label_to_index) when is_integer(label) do
    if label >= 0 and label < length(classes) do
      {:ok, label}
    else
      {:error, "label #{inspect(label)} is out of range for classes #{inspect(classes)}"}
    end
  end

  defp explicit_label_id(label, _classes, label_to_index)
       when is_binary(label) or is_atom(label) do
    key = to_string(label)

    case Map.fetch(label_to_index, key) do
      {:ok, index} -> {:ok, index}
      :error -> {:error, "unknown label #{inspect(label)}"}
    end
  end

  defp explicit_label_id(label, _classes, _label_to_index) do
    {:error, "unsupported label value: #{inspect(label)}"}
  end

  defp resolve_inferred_labels(raw_labels) do
    if Enum.all?(raw_labels, &is_integer/1) do
      sorted = raw_labels |> Enum.uniq() |> Enum.sort()
      classes = Enum.map(sorted, &to_string/1)
      label_to_index = Map.new(sorted, fn label -> {to_string(label), label} end)
      {:ok, classes, label_to_index, raw_labels}
    else
      if Enum.all?(raw_labels, &(is_binary(&1) or is_atom(&1))) do
        sorted = raw_labels |> Enum.map(&to_string/1) |> Enum.uniq() |> Enum.sort()
        classes = sorted
        label_to_index = sorted |> Enum.with_index() |> Map.new()

        ids =
          Enum.map(raw_labels, fn label -> Map.fetch!(label_to_index, to_string(label)) end)

        {:ok, classes, label_to_index, ids}
      else
        {:error, "labels must all be integers or all be strings/atoms"}
      end
    end
  end

  defp prepare_pairs(pairs, label_ids, opts) do
    pairs
    |> Enum.zip(label_ids)
    |> Enum.with_index()
    |> Enum.reduce_while({:ok, []}, fn {{{source, _label}, label_id}, index}, {:ok, acc} ->
      case load_and_prepare(source, opts, index) do
        {:ok, image} ->
          {:cont, {:ok, [{image, label_id} | acc]}}

        {:error, reason} ->
          {:halt, {:error, "failed to load image #{inspect(source)}: #{reason}"}}
      end
    end)
    |> case do
      {:ok, prepared} -> {:ok, Enum.reverse(prepared)}
      {:error, _} = error -> error
    end
  end

  defp load_and_prepare(source, opts, index) do
    with {:ok, decoded} <- decode(source, opts) do
      image = decoded |> to_unit_float() |> maybe_augment(opts, index)
      {:ok, preprocess(image, opts)}
    end
  end

  defp maybe_augment(image, opts, index) do
    seed = Keyword.get(opts, :seed, 0)

    augment_opts =
      case Keyword.get(opts, :augment) do
        false -> nil
        nil -> nil
        true -> Keyword.put(@training_augment_defaults, :seed, seed)
        list when is_list(list) -> list
        other -> raise ArgumentError, "invalid :augment option: #{inspect(other)}"
      end

    case augment_opts do
      nil -> image
      list -> augment(image, Keyword.merge(list, seed: seed, index: index))
    end
  end

  # ── Decoding ─────────────────────────────────────────────────────

  defp decode_default(source, opts) when is_binary(source) do
    cond do
      ppm_binary?(source) ->
        with {:ok, tensor} <- parse_ppm(source), do: {:ok, ensure_rgb!(tensor)}

      File.regular?(source) ->
        with {:ok, contents} <- File.read(source) do
          decode_binary(contents, source, opts)
        else
          {:error, reason} ->
            {:error, "failed to read image #{inspect(source)}: #{format_reason(reason)}"}
        end

      true ->
        decode_binary(source, source, opts)
    end
  end

  defp decode_default(source, _opts) do
    {:error, "unsupported image source: #{inspect(source)}"}
  end

  defp decode_binary(contents, source, opts) do
    cond do
      ppm_binary?(contents) ->
        with {:ok, tensor} <- parse_ppm(contents), do: {:ok, ensure_rgb!(tensor)}

      Keyword.has_key?(opts, :image_shape) ->
        decode_raw(contents, Keyword.fetch!(opts, :image_shape))

      true ->
        {:error,
         "failed to decode image #{inspect(source)}: unsupported format " <>
           "(provide a :decoder callback or :image_shape)"}
    end
  end

  defp decode_raw(binary, shape) do
    shape = if is_list(shape), do: List.to_tuple(shape), else: shape

    case shape do
      {h, w, c} when is_integer(h) and is_integer(w) and is_integer(c) ->
        expected = h * w * c

        if byte_size(binary) == expected do
          tensor = Nx.from_binary(binary, :u8) |> Nx.reshape(shape)
          {:ok, ensure_rgb!(tensor)}
        else
          {:error,
           "raw image byte size #{byte_size(binary)} does not match shape #{inspect(shape)}"}
        end

      _other ->
        {:error, "invalid :image_shape option: #{inspect(shape)}"}
    end
  end

  defp decode_with_callback(decoder, source) do
    try do
      case decoder.(source) do
        {:ok, %{__struct__: Nx.Tensor} = tensor} ->
          {:ok, ensure_rgb!(tensor)}

        %{__struct__: Nx.Tensor} = tensor ->
          {:ok, ensure_rgb!(tensor)}

        {:error, reason} ->
          {:error, "failed to decode image #{inspect(source)}: #{format_reason(reason)}"}

        other ->
          {:error, "decoder returned invalid result for #{inspect(source)}: #{inspect(other)}"}
      end
    rescue
      e -> {:error, "failed to decode image #{inspect(source)}: #{Exception.message(e)}"}
    end
  end

  # ── PPM parsing ──────────────────────────────────────────────────

  defp ppm_binary?(<<"P6", _rest::binary>>), do: true
  defp ppm_binary?(<<"P3", _rest::binary>>), do: true
  defp ppm_binary?(_other), do: false

  defp parse_ppm(<<"P6", rest::binary>>), do: parse_ppm_binary(rest)
  defp parse_ppm(<<"P3", rest::binary>>), do: parse_ppm_ascii(rest)
  defp parse_ppm(_binary), do: {:error, "not a PPM image"}

  defp parse_ppm_binary(rest) do
    with {:ok, width, rest} <- read_ppm_int(rest),
         {:ok, height, rest} <- read_ppm_int(rest),
         {:ok, maxval, rest} <- read_ppm_int(rest),
         {:ok, rest} <- consume_ppm_whitespace(rest) do
      expected = width * height * 3

      if byte_size(rest) < expected do
        {:error, "truncated PPM pixel data"}
      else
        bytes = binary_part(rest, 0, expected)

        tensor =
          bytes
          |> Nx.from_binary(:u8)
          |> scale_ppm_values(maxval)
          |> Nx.reshape({height, width, 3})

        {:ok, tensor}
      end
    end
  end

  defp parse_ppm_ascii(rest) do
    with {:ok, width, rest} <- read_ppm_int(rest),
         {:ok, height, rest} <- read_ppm_int(rest),
         {:ok, maxval, rest} <- read_ppm_int(rest),
         {:ok, values} <- read_ppm_ints(rest, width * height * 3, []) do
      tensor =
        values
        |> Nx.tensor(type: :u8)
        |> scale_ppm_values(maxval)
        |> Nx.reshape({height, width, 3})

      {:ok, tensor}
    end
  end

  defp read_ppm_int(binary) do
    with {:ok, rest} <- skip_ppm_whitespace(binary),
         {:ok, digits, rest} <- take_ppm_digits(rest) do
      {:ok, String.to_integer(digits), rest}
    end
  end

  defp read_ppm_ints(_rest, 0, acc), do: {:ok, Enum.reverse(acc)}

  defp read_ppm_ints(rest, count, acc) do
    with {:ok, value, rest} <- read_ppm_int(rest) do
      read_ppm_ints(rest, count - 1, [value | acc])
    end
  end

  defp skip_ppm_whitespace(<<?#, rest::binary>>) do
    case :binary.match(rest, "\n") do
      {position, _length} ->
        skip_ppm_whitespace(binary_part(rest, position + 1, byte_size(rest) - position - 1))

      :nomatch ->
        {:error, "unterminated PPM comment"}
    end
  end

  defp skip_ppm_whitespace(<<byte, rest::binary>>)
       when byte in [?\s, ?\t, ?\n, ?\r] do
    skip_ppm_whitespace(rest)
  end

  defp skip_ppm_whitespace(binary), do: {:ok, binary}

  defp take_ppm_digits(binary), do: take_ppm_digits(binary, [])

  defp take_ppm_digits(<<byte, rest::binary>>, acc)
       when byte >= ?0 and byte <= ?9 do
    take_ppm_digits(rest, [byte | acc])
  end

  defp take_ppm_digits(_rest, []), do: {:error, "invalid PPM header"}

  defp take_ppm_digits(rest, acc) do
    digits = acc |> Enum.reverse() |> :erlang.list_to_binary()
    {:ok, digits, rest}
  end

  defp consume_ppm_whitespace(<<?\r, ?\n, rest::binary>>), do: {:ok, rest}

  defp consume_ppm_whitespace(<<byte, rest::binary>>)
       when byte in [?\s, ?\t, ?\n, ?\r] do
    {:ok, rest}
  end

  defp consume_ppm_whitespace(_binary), do: {:error, "invalid PPM header"}

  defp scale_ppm_values(tensor, 255), do: tensor

  defp scale_ppm_values(tensor, maxval) when maxval > 0 do
    tensor
    |> Nx.as_type(:f32)
    |> Nx.multiply(255.0 / maxval)
    |> Nx.floor()
    |> Nx.as_type(:u8)
  end

  # ── Image preprocessing and augmentation ─────────────────────────

  defp preprocess_batch(batch, opts) do
    image_opts = Keyword.put(opts, :channels, :last)
    n = Nx.axis_size(batch, 0)

    images =
      for index <- 0..(n - 1) do
        batch
        |> Nx.take(index, axis: 0)
        |> preprocess_image(image_opts)
      end

    result = Nx.stack(images)

    if Keyword.get(opts, :channels, :last) == :first do
      Nx.transpose(result, axes: [0, 3, 1, 2])
    else
      result
    end
  end

  defp preprocess_image(image, opts) do
    size = Keyword.get(opts, :size)
    normalization = Keyword.get(opts, :normalization, :minmax)
    channels = Keyword.get(opts, :channels, :last)

    image = image |> ensure_rgb!() |> to_unit_float()
    image = if size, do: Dala.ML.Preprocess.resize(image, size), else: image
    image = normalize_image(image, normalization)

    if channels == :first do
      Nx.transpose(image, axes: [2, 0, 1])
    else
      image
    end
  end

  defp ensure_rgb!(%{__struct__: Nx.Tensor} = tensor) do
    case Nx.shape(tensor) do
      {_h, _w} ->
        Nx.stack([tensor, tensor, tensor], axis: -1)

      {_h, _w, 1} ->
        Nx.concatenate([tensor, tensor, tensor], axis: 2)

      {_h, _w, 3} ->
        tensor

      {h, w, 4} ->
        Nx.slice(tensor, [0, 0, 0], [h, w, 3])

      shape ->
        raise ArgumentError,
              "expected an {H, W, C} image with 1-4 channels, got shape: #{inspect(shape)}"
    end
  end

  defp to_unit_float(tensor) do
    {type, _bits} = Nx.type(tensor)
    tensor = Nx.as_type(tensor, :f32)

    if type in [:s, :u] do
      Nx.divide(tensor, 255.0)
    else
      tensor
    end
  end

  defp normalize_image(image, nil), do: image
  defp normalize_image(image, :none), do: image
  defp normalize_image(image, :minmax), do: image

  defp normalize_image(image, :imagenet) do
    Dala.ML.Preprocess.normalize(image, {@imagenet_mean, @imagenet_std})
  end

  defp normalize_image(image, :standard) do
    Dala.ML.Preprocess.normalize(image, :standard)
  end

  defp normalize_image(image, {mean, std}) do
    Dala.ML.Preprocess.normalize(image, {mean, std})
  end

  defp normalize_image(_image, other) do
    raise ArgumentError, "unsupported normalization scheme: #{inspect(other)}"
  end

  defp continue_augment({image, state}, opts) do
    {image, state} =
      maybe_crop(
        image,
        Keyword.get(opts, :random_crop, 0.0),
        Keyword.get(opts, :crop_scale, {0.8, 1.0}),
        state
      )

    {image, state} = maybe_brightness(image, Keyword.get(opts, :brightness, 0.0), state)
    {image, _state} = maybe_contrast(image, Keyword.get(opts, :contrast, {1.0, 1.0}), state)
    image
  end

  defp rng_state(seed, index) do
    :rand.seed_s(:exsss, {
      seed + index * 7919,
      seed + index * 104_729 + 1,
      seed + index * 1_299_709 + 2
    })
  end

  defp next_float(state) do
    :rand.uniform_s(state)
  end

  defp next_between(state, min, max) do
    {value, state} = next_float(state)
    {min + value * (max - min), state}
  end

  defp next_offset(state, 0), do: {0, state}

  defp next_offset(state, max_offset) do
    {value, state} = :rand.uniform_s(max_offset + 1, state)
    {value - 1, state}
  end

  defp maybe_flip(image, probability, state) when probability > 0 do
    {roll, state} = next_float(state)

    if roll < probability do
      {Nx.reverse(image, axes: [1]), state}
    else
      {image, state}
    end
  end

  defp maybe_flip(image, _probability, state), do: {image, state}

  defp maybe_crop(image, probability, {min_scale, max_scale}, state) when probability > 0 do
    {roll, state} = next_float(state)

    if roll < probability do
      {scale, state} = next_between(state, min_scale, max_scale)
      {height, width, channels} = Nx.shape(image)
      crop_height = max(1, round(height * scale))
      crop_width = max(1, round(width * scale))
      {top, state} = next_offset(state, height - crop_height)
      {left, state} = next_offset(state, width - crop_width)

      cropped = Nx.slice(image, [top, left, 0], [crop_height, crop_width, channels])

      resized =
        if crop_height == height and crop_width == width do
          cropped
        else
          Dala.ML.Preprocess.resize(cropped, {height, width})
        end

      {resized, state}
    else
      {image, state}
    end
  end

  defp maybe_crop(image, _probability, _scale, state), do: {image, state}

  defp maybe_brightness(image, max_delta, state) when is_number(max_delta) and max_delta > 0 do
    {roll, state} = next_float(state)
    delta = (roll * 2.0 - 1.0) * max_delta

    image =
      image
      |> Nx.as_type(:f32)
      |> Nx.add(delta)
      |> Nx.clip(0.0, 1.0)

    {image, state}
  end

  defp maybe_brightness(image, _max_delta, state), do: {image, state}

  defp maybe_contrast(image, {min, max}, state)
       when is_number(min) and is_number(max) and max > min do
    {factor, state} = next_between(state, min, max)

    image =
      image
      |> Nx.as_type(:f32)
      |> Nx.subtract(0.5)
      |> Nx.multiply(factor)
      |> Nx.add(0.5)
      |> Nx.clip(0.0, 1.0)

    {image, state}
  end

  defp maybe_contrast(image, _contrast, state), do: {image, state}

  # ── Model preset ─────────────────────────────────────────────────

  defp build_cnn_classifier(opts) do
    classes = Keyword.fetch!(opts, :classes)
    input_shape = Keyword.get(opts, :input_shape, {32, 32, 3})
    channels = Keyword.get(opts, :channels, :last)
    filters = Keyword.get(opts, :filters, [16, 32])
    dropout = Keyword.get(opts, :dropout, 0.2)
    hidden_units = Keyword.get(opts, :hidden_units)

    {height, width, channel_count} = normalize_input_shape(input_shape)
    axon_channels = if channels == :first, do: :first, else: :last

    model_input_shape =
      case channels do
        :first -> {nil, channel_count, height, width}
        _other -> {nil, height, width, channel_count}
      end

    input = Axon.input("image", shape: model_input_shape)

    body =
      Enum.reduce(filters, input, fn units, layer ->
        layer
        |> Axon.conv(units,
          kernel_size: {3, 3},
          padding: :same,
          activation: :relu,
          channels: axon_channels
        )
        |> Axon.max_pool(kernel_size: {2, 2}, strides: 2, channels: axon_channels)
      end)
      |> Axon.flatten()

    body =
      if is_integer(hidden_units) and hidden_units > 0 do
        Axon.dense(body, hidden_units, activation: :relu)
      else
        body
      end

    body
    |> Axon.dropout(rate: dropout)
    |> Axon.dense(classes)
  end

  defp normalize_input_shape({height, width, channels})
       when is_integer(height) and is_integer(width) and is_integer(channels) do
    {height, width, channels}
  end

  defp normalize_input_shape(other) do
    raise ArgumentError,
          "expected :input_shape as {height, width, channels}, got: #{inspect(other)}"
  end

  defp format_reason(reason) when is_binary(reason), do: reason
  defp format_reason(reason) when is_atom(reason), do: Atom.to_string(reason)
  defp format_reason(reason), do: inspect(reason)
end
