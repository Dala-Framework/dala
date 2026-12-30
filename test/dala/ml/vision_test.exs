defmodule Dala.ML.Vision.Test do
  use ExUnit.Case, async: true

  alias Dala.ML.Dataset
  alias Dala.ML.Training
  alias Dala.ML.Vision

  defp tmp_dir(name) do
    dir =
      Path.join(System.tmp_dir!(), "dala_vision_#{name}_#{:erlang.unique_integer([:positive])}")

    File.mkdir_p!(dir)
    ExUnit.Callbacks.on_exit(fn -> File.rm_rf(dir) end)
    dir
  end

  defp ppm_p6(width, height, pixels) do
    "P6\n#{width} #{height}\n255\n" <> :erlang.list_to_binary(List.flatten(pixels))
  end

  defp write_ppm(path, pixels) do
    File.mkdir_p!(Path.dirname(path))
    File.write!(path, ppm_p6(1, 1, pixels))
  end

  defp image_tensor(r, g, b) do
    Nx.tensor([[[r, g, b]]], type: :u8)
  end

  describe "from_directory/2" do
    test "pairs_from_directory/2 resolves deterministic sorted pairs and classes" do
      root = tmp_dir("pairs")
      write_ppm(Path.join([root, "dog", "dog1.ppm"]), [0, 0, 255])
      write_ppm(Path.join([root, "cat", "cat2.ppm"]), [128, 0, 0])
      write_ppm(Path.join([root, "cat", "cat1.ppm"]), [255, 0, 0])

      assert {:ok, pairs, classes} = Vision.pairs_from_directory(root)
      assert classes == ["cat", "dog"]
      assert Enum.map(pairs, fn {_path, class} -> class end) == ["cat", "cat", "dog"]

      assert Enum.map(pairs, fn {path, _class} -> Path.basename(path) end) == [
               "cat1.ppm",
               "cat2.ppm",
               "dog1.ppm"
             ]
    end

    test "discovers sorted class folders and files" do
      root = tmp_dir("classes")
      write_ppm(Path.join([root, "dog", "dog1.ppm"]), [0, 0, 255])
      write_ppm(Path.join([root, "cat", "cat1.ppm"]), [255, 0, 0])
      write_ppm(Path.join([root, "cat", "cat2.ppm"]), [128, 0, 0])

      assert {:ok, dataset} =
               Vision.from_directory(root, size: {1, 1}, normalization: nil)

      assert dataset.metadata.modality == :vision
      assert dataset.metadata.task == :classification
      assert dataset.metadata.classes == ["cat", "dog"]
      assert dataset.metadata.label_to_index == %{"cat" => 0, "dog" => 1}
      assert dataset.metadata.source == root
      assert dataset.metadata.image_shape == nil
      assert dataset.metadata.size == {1, 1}
      assert dataset.metadata.normalization == nil
      assert dataset.metadata.channels == :last
      assert Nx.to_list(dataset.targets) == [0, 0, 1]
      assert Nx.shape(dataset.inputs) == {3, 1, 1, 3}

      [first, _second, third] = Nx.to_list(dataset.inputs)
      assert first == [[[1.0, 0.0, 0.0]]]
      assert third == [[[0.0, 0.0, 1.0]]]
    end

    test "returns error for missing directory" do
      assert {:error, reason} = Vision.from_directory("/non/existent/images")
      assert reason =~ "not found"
    end

    test "returns error for empty directory" do
      root = tmp_dir("empty")
      assert {:error, reason} = Vision.from_directory(root)
      assert reason =~ "empty"
    end

    test "returns error when class folders contain no images" do
      root = tmp_dir("no_images")
      File.mkdir_p!(Path.join(root, "cat"))

      assert {:error, reason} = Vision.from_directory(root)
      assert reason =~ "no images found"
    end
  end

  describe "from_pairs/2 labels and ordering" do
    test "preserves supplied order and maps string labels to sorted classes" do
      red = image_tensor(255, 0, 0)
      green = image_tensor(0, 255, 0)

      assert {:ok, dataset} =
               Vision.from_pairs(
                 [{red, "b"}, {green, "a"}, {red, "b"}],
                 size: {1, 1},
                 normalization: nil
               )

      assert dataset.metadata.classes == ["a", "b"]
      assert Nx.to_list(dataset.targets) == [1, 0, 1]

      [first, second, _third] = Nx.to_list(dataset.inputs)
      assert first == [[[1.0, 0.0, 0.0]]]
      assert second == [[[0.0, 1.0, 0.0]]]
    end

    test "preserves integer label values and explicit classes" do
      red = image_tensor(255, 0, 0)
      blue = image_tensor(0, 0, 255)

      assert {:ok, dataset} =
               Vision.from_pairs([{red, 0}, {blue, 1}],
                 classes: ["red", "blue"],
                 size: {1, 1},
                 normalization: nil
               )

      assert dataset.metadata.classes == ["red", "blue"]
      assert dataset.metadata.label_to_index == %{"red" => 0, "blue" => 1}
      assert Nx.to_list(dataset.targets) == [0, 1]
    end

    test "returns error for empty pair list" do
      assert {:error, reason} = Vision.from_pairs([])
      assert reason =~ "empty"
    end

    test "returns error for unknown label" do
      red = image_tensor(255, 0, 0)

      assert {:error, reason} =
               Vision.from_pairs([{red, "unknown"}], classes: ["red", "blue"])

      assert reason =~ "unknown label"
    end
  end

  describe "decoding" do
    test "decodes PPM P6 binary images" do
      data = "P6\n2 1\n255\n" <> <<255, 0, 0, 0, 255, 0>>

      assert {:ok, tensor} = Vision.decode(data)
      assert Nx.shape(tensor) == {1, 2, 3}
      assert Nx.to_list(tensor) == [[[255, 0, 0], [0, 255, 0]]]
    end

    test "decodes PPM P3 ASCII images" do
      data = "P3\n2 1\n255\n255 0 0 0 255 0"

      assert {:ok, tensor} = Vision.decode(data)
      assert Nx.shape(tensor) == {1, 2, 3}
      assert Nx.to_list(tensor) == [[[255, 0, 0], [0, 255, 0]]]
    end

    test "decodes raw pixel binaries with :image_shape" do
      assert {:ok, tensor} = Vision.decode(<<1, 2, 3>>, image_shape: {1, 1, 3})
      assert Nx.shape(tensor) == {1, 1, 3}
      assert Nx.to_list(tensor) == [[[1, 2, 3]]]
    end

    test "returns error when raw binary size does not match shape" do
      assert {:error, reason} = Vision.decode(<<1, 2>>, image_shape: {1, 1, 3})
      assert reason =~ "byte size"
    end

    test "uses the decoder callback for file paths" do
      parent = self()

      decoder = fn source ->
        send(parent, {:decoded, source})
        {:ok, image_tensor(255, 0, 0)}
      end

      assert {:ok, dataset} =
               Vision.from_pairs([{"fake.jpg", 0}],
                 decoder: decoder,
                 size: {1, 1},
                 normalization: nil
               )

      assert_receive {:decoded, "fake.jpg"}
      assert Nx.shape(dataset.inputs) == {1, 1, 1, 3}
      assert Nx.to_list(dataset.inputs) == [[[[1.0, 0.0, 0.0]]]]
    end

    test "uses pre-decoded tensors without invoking the decoder" do
      parent = self()

      decoder = fn source ->
        send(parent, {:decoder_called, source})

        {:ok, Nx.tensor([[[0, 0, 0]]], type: :u8)}
      end

      red = image_tensor(255, 0, 0)

      assert {:ok, dataset} =
               Vision.from_pairs([{red, 0}],
                 decoder: decoder,
                 size: {1, 1},
                 normalization: nil
               )

      refute_receive {:decoder_called, _}
      assert Nx.to_list(dataset.inputs) == [[[[1.0, 0.0, 0.0]]]]
    end

    test "returns an error identifying the failing source on decode failure" do
      assert {:error, reason} = Vision.from_pairs([{"missing_image.bin", 0}])
      assert reason =~ "missing_image.bin"
      assert reason =~ "failed to decode"
    end

    test "converts grayscale, single-channel, and RGBA tensors to RGB" do
      grayscale = Nx.tensor([[10, 20], [30, 40]], type: :u8)
      single = Nx.tensor([[[10], [20]], [[30], [40]]], type: :u8)
      rgba = Nx.tensor([[[1, 2, 3, 4], [5, 6, 7, 8]]], type: :u8)

      assert {:ok, gray_rgb} = Vision.decode(grayscale)
      assert Nx.shape(gray_rgb) == {2, 2, 3}

      assert {:ok, single_rgb} = Vision.decode(single)
      assert Nx.shape(single_rgb) == {2, 2, 3}

      assert {:ok, rgba_rgb} = Vision.decode(rgba)
      assert Nx.shape(rgba_rgb) == {1, 2, 3}
      assert Nx.to_list(rgba_rgb) == [[[1, 2, 3], [5, 6, 7]]]
    end
  end

  describe "preprocess/2" do
    test "resizes an arbitrary image to the target size" do
      image = Nx.iota({2, 4, 3}, type: :u8)

      result = Vision.preprocess(image, size: {3, 2}, normalization: nil)
      assert Nx.shape(result) == {3, 2, 3}
      assert Nx.type(result) == {:f, 32}
    end

    test "scales to [0, 1] and applies ImageNet normalization" do
      image = Nx.tensor([[[255, 255, 255]]], type: :u8)

      result = Vision.preprocess(image, size: nil, normalization: :imagenet)
      [r, g, b] = Nx.to_list(result) |> List.flatten()

      assert_in_delta r, (1.0 - 0.485) / 0.229, 1.0e-4
      assert_in_delta g, (1.0 - 0.456) / 0.224, 1.0e-4
      assert_in_delta b, (1.0 - 0.406) / 0.225, 1.0e-4
    end

    test "converts a NHWC batch to NCHW channel layout" do
      batch =
        Nx.tensor([
          [[[1.0, 2.0, 3.0], [4.0, 5.0, 6.0]]],
          [[[7.0, 8.0, 9.0], [10.0, 11.0, 12.0]]]
        ])

      result = Vision.preprocess(batch, size: nil, normalization: nil, channels: :first)
      expected = Nx.transpose(batch, axes: [0, 3, 1, 2])

      assert Nx.shape(result) == {2, 3, 1, 2}
      assert Nx.to_list(result) == Nx.to_list(expected)
    end

    test "converts a single image to NCHW when requested" do
      image = Nx.iota({2, 3, 3}, type: :f32)
      result = Vision.preprocess(image, size: nil, normalization: nil, channels: :first)

      assert Nx.shape(result) == {3, 2, 3}
      assert Nx.to_list(result) == Nx.to_list(Nx.transpose(image, axes: [2, 0, 1]))
    end

    test "minmax normalization returns pixels in [0, 1]" do
      image = Nx.tensor([[[0, 128, 255]]], type: :u8)
      result = Vision.preprocess(image, size: nil, normalization: :minmax)
      values = Nx.to_list(result) |> List.flatten()

      assert Enum.all?(values, &(&1 >= 0.0 and &1 <= 1.0))

      assert [0.0, 128.0 / 255.0, 1.0]
             |> Enum.zip(values)
             |> Enum.all?(fn {a, b} -> abs(a - b) < 1.0e-5 end)
    end
  end

  describe "augment/2" do
    test "is reproducible with the same seed" do
      image = Nx.iota({4, 4, 3}, type: :f32) |> Nx.divide(48.0)

      opts = [
        horizontal_flip: 0.5,
        random_crop: 0.5,
        crop_scale: {0.8, 1.0},
        brightness: 0.1,
        contrast: {0.9, 1.1},
        seed: 123,
        index: 2
      ]

      first = Vision.augment(image, opts)
      second = Vision.augment(image, opts)

      assert Nx.to_list(first) == Nx.to_list(second)
    end

    test "horizontal flip with probability 1.0 mirrors the image" do
      image = Nx.iota({2, 3, 3}, type: :f32)

      result =
        Vision.augment(image,
          horizontal_flip: 1.0,
          random_crop: 0.0,
          brightness: 0.0,
          contrast: {1.0, 1.0},
          seed: 7
        )

      assert Nx.to_list(result) == Nx.to_list(Nx.reverse(image, axes: [1]))
    end

    test "returns the image unchanged when all augmentations are disabled" do
      image = Nx.iota({3, 4, 3}, type: :f32) |> Nx.divide(36.0)

      result =
        Vision.augment(image,
          horizontal_flip: 0.0,
          random_crop: 0.0,
          brightness: 0.0,
          contrast: {1.0, 1.0},
          seed: 5
        )

      assert Nx.to_list(result) == Nx.to_list(image)
    end

    test "random crop resizes back to the original shape" do
      image = Nx.iota({4, 4, 3}, type: :f32) |> Nx.divide(48.0)

      result =
        Vision.augment(image,
          horizontal_flip: 0.0,
          random_crop: 1.0,
          crop_scale: {0.5, 0.75},
          brightness: 0.0,
          contrast: {1.0, 1.0},
          seed: 11
        )

      assert Nx.shape(result) == {4, 4, 3}
    end

    test "brightness and contrast keep values within [0, 1]" do
      image = Nx.broadcast(Nx.tensor(0.5, type: :f32), {2, 2, 3})

      result =
        Vision.augment(image,
          horizontal_flip: 0.0,
          random_crop: 0.0,
          brightness: 0.2,
          contrast: {0.8, 1.2},
          seed: 3
        )

      values = Nx.to_list(result) |> List.flatten()
      assert Enum.all?(values, &(&1 >= 0.0 and &1 <= 1.0))
    end
  end

  describe "batching" do
    test "from_pairs batches images and labels" do
      images =
        for i <- 1..8 do
          image_tensor(i * 10, 0, 0)
        end

      pairs = Enum.map(images, fn image -> {image, 0} end)

      assert {:ok, dataset} =
               Vision.from_pairs(pairs, size: {1, 1}, normalization: nil)

      assert %Dataset{} = dataset
      assert Nx.shape(dataset.inputs) == {8, 1, 1, 3}
      assert Nx.shape(dataset.targets) == {8}
    end

    test "channels :first produces NCHW batches" do
      red = image_tensor(255, 0, 0)
      blue = image_tensor(0, 0, 255)

      assert {:ok, dataset} =
               Vision.from_pairs([{red, 0}, {blue, 1}],
                 size: {1, 1},
                 normalization: nil,
                 channels: :first
               )

      assert Nx.shape(dataset.inputs) == {2, 3, 1, 1}
      assert dataset.metadata.input_shape == {3, 1, 1}
    end

    test "to_batches yields mini-batches" do
      pairs =
        for i <- 1..5 do
          {image_tensor(i * 10, 0, 0), rem(i, 2)}
        end

      {:ok, dataset} = Vision.from_pairs(pairs, size: {1, 1}, normalization: nil)

      sizes =
        dataset
        |> Vision.to_batches(batch_size: 2)
        |> Enum.map(fn {inputs, targets} ->
          assert Nx.axis_size(inputs, 0) == Nx.axis_size(targets, 0)
          Nx.axis_size(inputs, 0)
        end)

      assert sizes == [2, 2, 1]
    end
  end

  describe "cnn_classifier/1" do
    test "builds a model producing class logits" do
      model = Vision.cnn_classifier(input_shape: {4, 4, 3}, classes: 3, filters: [4, 8])
      assert %Axon{} = model

      {init_fn, _predict_fn} = Axon.build(model)
      params = init_fn.(Nx.template({2, 4, 4, 3}, :f32), %{})
      input = Nx.broadcast(Nx.tensor(0.5, type: :f32), {2, 4, 4, 3})
      output = Axon.predict(model, params, input)

      assert Nx.shape(output) == {2, 3}
    end

    test "supports channels :first" do
      model =
        Vision.cnn_classifier(input_shape: {4, 4, 3}, classes: 2, channels: :first, filters: [4])

      {init_fn, _predict_fn} = Axon.build(model)
      params = init_fn.(Nx.template({1, 3, 4, 4}, :f32), %{})
      input = Nx.broadcast(Nx.tensor(0.5, type: :f32), {1, 3, 4, 4})
      output = Axon.predict(model, params, input)

      assert Nx.shape(output) == {1, 2}
    end

    test "trains end-to-end on an image dataset for one epoch" do
      pairs = [
        {Nx.tensor([[[255, 0, 0], [255, 0, 0]], [[255, 0, 0], [255, 0, 0]]], type: :u8), 0},
        {Nx.tensor([[[0, 0, 255], [0, 0, 255]], [[0, 0, 255], [0, 0, 255]]], type: :u8), 1},
        {Nx.tensor([[[255, 128, 0], [255, 128, 0]], [[255, 128, 0], [255, 128, 0]]], type: :u8),
         0},
        {Nx.tensor([[[0, 128, 255], [0, 128, 255]], [[0, 128, 255], [0, 128, 255]]], type: :u8),
         1}
      ]

      assert {:ok, dataset} =
               Vision.from_pairs(pairs, size: {2, 2}, normalization: nil, augment: false)

      model =
        Vision.cnn_classifier(input_shape: {2, 2, 3}, classes: 2, filters: [4], dropout: 0.1)

      result = Training.train(model, dataset, epochs: 1, batch_size: 4, task: :classification)

      assert {:ok, %{backend: :axon, history: [entry], metrics: metrics}} = result
      assert entry.epoch == 1
      assert is_number(entry.loss)
      assert is_number(metrics.loss)
    end

    test "disabled augmentation produces identical datasets for different seeds" do
      pairs = [
        {image_tensor(255, 0, 0), 0},
        {image_tensor(0, 0, 255), 1}
      ]

      {:ok, first} =
        Vision.from_pairs(pairs, size: {1, 1}, normalization: nil, augment: false, seed: 1)

      {:ok, second} =
        Vision.from_pairs(pairs, size: {1, 1}, normalization: nil, augment: false, seed: 2)

      assert Nx.to_list(first.inputs) == Nx.to_list(second.inputs)
    end
  end
end
