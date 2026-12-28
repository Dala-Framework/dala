defmodule Dala.MLVisionTrainingCoverageTest do
  use ExUnit.Case, async: false

  alias Dala.ML.Dataset
  alias Dala.ML.Training
  alias Dala.ML.Vision

  defp tmp_dir(prefix) do
    Path.join(System.tmp_dir!(), "#{prefix}_#{System.unique_integer([:positive])}")
  end

  test "vision directory discovery, extension filters, and decode paths" do
    root = tmp_dir("vision_cov")
    File.mkdir_p!(Path.join(root, "cat"))
    File.mkdir_p!(Path.join(root, "dog"))
    ppm = "P3\n1 1\n255\n255 0 0\n"
    File.write!(Path.join(root, "cat/a.ppm"), ppm)
    File.write!(Path.join(root, "cat/ignore.txt"), "not image")
    File.write!(Path.join(root, "cat/.hidden.ppm"), ppm)
    File.write!(Path.join(root, "dog/b.PPM"), ppm)

    try do
      assert {:ok, %Dataset{} = ds} =
               Vision.from_directory(root, image_extensions: [".ppm"], augment: true, seed: 3)

      assert ds.metadata.source == root

      assert {:ok, %Dataset{}} =
               Vision.from_directory(root,
                 image_extensions: [".ppm"],
                 augment: [horizontal_flip: 0.0],
                 seed: 1
               )

      assert {:error, _} = Vision.from_directory(Path.join(root, "missing"))
      assert {:error, _} = Vision.from_directory(tmp_dir("vision_empty"))
      File.mkdir_p!(Path.join(root, "empty_class"))
      assert {:error, _} = Vision.from_directory(root, image_extensions: [".jpg"])

      bad_root = tmp_dir("vision_bad")
      File.mkdir_p!(Path.join(bad_root, "cat"))
      File.write!(Path.join(bad_root, "cat/bad.ppm"), "not an image")
      assert {:error, msg} = Vision.from_directory(bad_root)
      assert msg =~ "failed to load image"
      File.rm_rf!(bad_root)
    after
      File.rm_rf!(root)
    end
  end

  test "vision decode, PPM edge cases, callback errors, and preprocess/augment branches" do
    assert {:error, "cannot build an image dataset from an empty pair list"} =
             Vision.from_pairs([])

    assert {:error, _} = Vision.from_pairs([{"x", :a}], classes: "not_a_list")
    assert {:error, _} = Vision.from_pairs([{"x", 5}], classes: ["cat"])
    assert {:error, _} = Vision.from_pairs([{"x", "unknown"}], classes: ["cat"])
    assert {:error, _} = Vision.from_pairs([{"x", %{bad: 1}}], classes: ["cat"])
    assert {:error, _} = Vision.from_pairs([{"x", 1}, {"y", "a"}])

    assert {:error, _} = Vision.decode("x", decoder: :not_fun)
    assert {:error, _} = Vision.decode(123)
    assert {:error, _} = Vision.decode(<<1, 2, 3>>)
    assert {:error, _} = Vision.decode(<<1, 2, 3>>, image_shape: :bad)
    assert {:error, _} = Vision.decode(Nx.tensor([1, 2, 3], type: :u8))

    assert {:error, _} = Vision.decode("x", decoder: fn _ -> {:error, :enoent} end)
    assert {:error, _} = Vision.decode("x", decoder: fn _ -> {:error, "bad"} end)
    assert {:error, _} = Vision.decode("x", decoder: fn _ -> {:error, {1, 2}} end)
    assert {:error, _} = Vision.decode("x", decoder: fn _ -> :invalid end)
    assert {:error, _} = Vision.decode("x", decoder: fn _ -> raise "decoder boom" end)

    # PPM with comment, CRLF whitespace, non-255 maxval
    p3 = "P3\n# a comment\n1 1\n15\n15 0 7\n"
    assert {:ok, img} = Vision.decode(p3)
    assert Nx.shape(img) == {1, 1, 3}

    p6_crlf = "P3\r\n1 1\r\n255\r\n1 2 3\r\n"
    assert {:ok, _} = Vision.decode(p6_crlf)
    assert {:error, _} = Vision.decode("P6 1 1 255X123")
    assert {:error, _} = Vision.decode("P6 #unterminated")
    assert {:error, _} = Vision.decode("P6 abc")
    assert {:error, _} = Vision.decode("P6 1 1 2 3")

    assert_raise ArgumentError, ~r/expected an image or batch/, fn ->
      Vision.preprocess(Nx.tensor([1, 2, 3]))
    end

    assert_raise ArgumentError, ~r/augment\/2 expects/, fn ->
      Vision.augment(Nx.tensor([1, 2, 3]))
    end

    tensor = Nx.tensor([[[[10, 20, 30], [40, 50, 60]]]], type: :u8)
    assert Nx.shape(Vision.preprocess(tensor, normalization: :none)) == {1, 1, 2, 3}
    assert Nx.shape(Vision.preprocess(tensor, normalization: :minmax)) == {1, 1, 2, 3}
    assert Nx.shape(Vision.preprocess(tensor, normalization: nil)) == {1, 1, 2, 3}
    assert Nx.shape(Vision.preprocess(tensor, normalization: :imagenet)) == {1, 1, 2, 3}
    assert Nx.shape(Vision.preprocess(tensor, normalization: :standard)) == {1, 1, 2, 3}

    assert Nx.shape(Vision.preprocess(tensor, normalization: {[0.5, 0.5, 0.5], [0.5, 0.5, 0.5]})) ==
             {1, 1, 2, 3}

    assert Nx.shape(Vision.preprocess(tensor, channels: :first)) == {1, 3, 1, 2}

    assert_raise ArgumentError, ~r/unsupported normalization/, fn ->
      Vision.preprocess(tensor, normalization: :bad)
    end

    single = Nx.tensor([[[10, 20, 30], [40, 50, 60]]], type: :u8)

    augmented =
      Vision.augment(single, random_crop: 1.0, crop_scale: {1.0, 1.0}, contrast: {1.0, 1.0})

    assert Nx.shape(augmented) == {1, 2, 3}

    assert_raise ArgumentError, ~r/invalid :augment option/, fn ->
      Vision.from_pairs([{Nx.tensor([[[1, 2, 3]]], type: :u8), "cat"}], augment: :bad)
    end

    # cnn_classifier branches
    assert Vision.cnn_classifier(
             classes: 2,
             input_shape: {8, 8, 3},
             hidden_units: 4,
             channels: :first
           ) != nil

    assert_raise ArgumentError, ~r/expected :input_shape/, fn ->
      Vision.cnn_classifier(classes: 2, input_shape: :bad)
    end
  end

  test "training checkpoint validation, save errors, and metric/error branches" do
    tmp = tmp_dir("training_cov")
    File.mkdir_p!(tmp)

    try do
      for {payload, expected_prefix} <- [
            {%{version: 2}, "Unsupported checkpoint version"},
            {%{}, "Invalid checkpoint format"},
            {%{version: 1, backend: :axon, model: :m, metadata: :not_map},
             "Invalid checkpoint format"}
          ] do
        path = Path.join(tmp, "cp_#{System.unique_integer([:positive])}.bin")
        File.write!(path, :erlang.term_to_binary(payload))
        assert {:error, msg} = Training.load_checkpoint(path)
        assert msg =~ expected_prefix
      end

      bad_cp = Path.join(tmp, "bad.bin")
      File.write!(bad_cp, "not valid term")
      assert {:error, msg} = Training.load_checkpoint(bad_cp)
      assert msg =~ "Invalid checkpoint"
      assert {:error, _} = Training.load_checkpoint(Path.join(tmp, "missing.bin"))

      assert {:error, _} = Training.save_checkpoint(tmp, :model, %{})
      assert {:error, _} = Training.save_checkpoint(Path.join(tmp, "no_such_dir/x"), :model, %{})
      assert {:error, _} = Training.save_params(:params, Path.join(tmp, "no_such_dir/x"))

      assert {:error, _} = Training.train(:unsupported, {Nx.tensor([[1.0]]), Nx.tensor([1])})
      assert {:error, _} = Training.fine_tune(:bad, %{}, {Nx.tensor([[1.0]]), Nx.tensor([1])})
      assert {:error, _} = Training.evaluate(:bad, %{}, {Nx.tensor([[1.0]]), Nx.tensor([1])})

      graph = Axon.input("input", shape: {nil, 2}) |> Axon.dense(2)
      {init_fn, _} = Axon.build(graph)
      params = init_fn.(Nx.template({2, 2}, :f32), %{})

      assert {:error, _} =
               Training.evaluate(graph, params, {Nx.tensor([[1.0, 2.0]]), Nx.tensor([0])},
                 metrics: [:unknown_metric]
               )

      assert {:error, _} =
               Training.train(graph, {Nx.tensor([[1.0, 2.0]]), Nx.tensor([0])},
                 epochs: 1,
                 progress: :not_fun
               )
    after
      File.rm_rf!(tmp)
    end
  end
end
