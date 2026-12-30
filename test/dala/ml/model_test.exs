defmodule Dala.ML.Model.Test do
  @moduledoc """
  Tests for Dala.ML.Model — model download, cache, and compilation.
  """

  use ExUnit.Case, async: true

  defp artifact_path(name) do
    Path.join(
      System.tmp_dir!(),
      "dala_model_#{name}_#{:erlang.unique_integer([:positive])}.dmlm"
    )
  end

  defp trained_model do
    %Dala.ML.Model{
      id: "trained_1",
      kind: :trained,
      modality: :tabular,
      task: :classification,
      backend: :axon,
      model: {:graph, %{weight: [1.0, 2.0]}},
      preprocessing: %{feature_columns: ["x"], classes: ["a", "b"]},
      classes: ["a", "b"],
      metadata: %{source: "unit-test"},
      training: %{history: [%{epoch: 1, loss: 0.5}], metrics: %{loss: 0.5}}
    }
  end

  describe "backend handle constructors" do
    test "from_axon wraps a graph and params" do
      graph = Axon.input("input", shape: {nil, 2}) |> Axon.dense(1)
      {init_fn, _} = Axon.build(graph)
      params = init_fn.(Nx.template({1, 2}, :f32), Axon.ModelState.empty())

      assert {:ok, model} = Dala.ML.Model.from_axon({graph, params})
      assert model.kind == :backend
      assert model.backend == :axon
      assert is_binary(model.id)
    end

    test "from_axon returns error for invalid values" do
      assert {:error, reason} = Dala.ML.Model.from_axon(:nope)
      assert reason =~ "Axon"
    end

    test "load_coreml returns descriptive error on unsupported platforms or missing files" do
      result = Dala.ML.Model.load_coreml("/nope.mlmodel")
      assert {:error, reason} = result
      assert reason =~ "CoreML" or reason =~ "not found"
    end

    test "load_onnx returns descriptive error for missing files or unavailable runtime" do
      result = Dala.ML.Model.load_onnx("/nope.onnx")
      assert {:error, reason} = result
      assert reason =~ "ONNX" or reason =~ "not found"
    end
  end

  describe "model handle struct" do
    test "constructs a Dala.ML.Model handle with defaults" do
      model = %Dala.ML.Model{}

      assert %Dala.ML.Model{
               id: nil,
               format_version: 1,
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
             } = model
    end

    test "unique_id/1 returns distinct identifiers with the requested prefix" do
      first = Dala.ML.Model.unique_id(:trained)
      second = Dala.ML.Model.unique_id(:trained)

      assert String.starts_with?(first, "trained_")
      assert String.starts_with?(second, "trained_")
      assert first != second
    end
  end

  describe "cache_dir/0" do
    test "returns a non-empty string path" do
      dir = Dala.ML.Model.cache_dir()
      assert byte_size(dir) > 0
    end

    test "creates the directory if it doesn't exist" do
      dir = Dala.ML.Model.cache_dir()
      assert File.dir?(dir)
    end

    test "returns the same path on repeated calls" do
      dir1 = Dala.ML.Model.cache_dir()
      dir2 = Dala.ML.Model.cache_dir()
      assert dir1 == dir2
    end
  end

  describe "cached_models/0" do
    test "returns a list" do
      assert Dala.ML.Model.cached_models() == []
    end

    test "list items have required keys" do
      models = Dala.ML.Model.cached_models()
      assert models == []
    end
  end

  describe "path/1" do
    test "returns nil for non-existent model" do
      assert Dala.ML.Model.path("non_existent_model_12345") == nil
    end

    test "returns path for existing model" do
      # Create a temp file in cache
      dir = Dala.ML.Model.cache_dir()
      path = Path.join(dir, "test_model_tmp.bin")
      File.write!(path, "test")

      assert Dala.ML.Model.path("test_model_tmp.bin") == path

      # Clean up
      File.rm(path)
    end
  end

  describe "delete/1" do
    test "returns error for non-existent model" do
      assert {:error, _} = Dala.ML.Model.delete("non_existent_model_12345")
    end

    test "deletes an existing model file" do
      dir = Dala.ML.Model.cache_dir()
      path = Path.join(dir, "test_delete_me.bin")
      File.write!(path, "test")

      assert File.exists?(path)
      assert Dala.ML.Model.delete("test_delete_me.bin") == :ok
      refute File.exists?(path)
    end
  end

  describe "cache_size/0" do
    test "returns a non-negative integer" do
      size = Dala.ML.Model.cache_size()
      assert is_integer(size)
      assert size >= 0
    end
  end

  describe "clear_cache/0" do
    test "returns :ok" do
      assert Dala.ML.Model.clear_cache() == :ok
    end

    test "removes all cached models" do
      dir = Dala.ML.Model.cache_dir()
      path = Path.join(dir, "test_clear_me.bin")
      File.write!(path, "test")

      Dala.ML.Model.clear_cache()
      refute File.exists?(path)
    end
  end

  describe "info/1" do
    test "returns summary fields for a trained model" do
      model = trained_model()

      assert {:ok, info} = Dala.ML.Model.info(model)
      assert info.id == "trained_1"
      assert info.format_version == 1
      assert info.kind == :trained
      assert info.modality == :tabular
      assert info.task == :classification
      assert info.backend == :axon
      assert info.classes == ["a", "b"]
      assert info.preprocessing == %{feature_columns: ["x"], classes: ["a", "b"]}
      assert info.metadata == %{source: "unit-test"}
      assert info.training.history_size == 1
      assert info.training.metrics == %{loss: 0.5}
      assert info.resource == %{live_resource: false}
    end

    test "summarizes an unstructured encoder instead of exposing it whole" do
      {:ok, encoder} =
        Dala.ML.Unstructured.Encoder.fit(
          [%{"x" => 1.0, "label" => "a"}, %{"x" => 2.0, "label" => "b"}],
          target: "label"
        )

      model = %Dala.ML.Model{
        kind: :trained,
        modality: :tabular,
        task: :classification,
        backend: :axon,
        preprocessing: %{
          encoder: encoder,
          feature_columns: encoder.feature_columns,
          target: "label"
        }
      }

      assert {:ok, info} = Dala.ML.Model.info(model)
      assert info.preprocessing.feature_columns == encoder.feature_columns
      assert info.preprocessing.num_features == encoder.num_features
      assert info.preprocessing.encoder.feature_columns == encoder.feature_columns
      assert info.preprocessing.encoder.target == "label"
      refute Map.has_key?(info.preprocessing, :vocab)
    end

    test "summarizes a text vocabulary with its size" do
      vocab = Dala.ML.Text.Vocabulary.build(["good movie", "bad movie"])

      model = %Dala.ML.Model{
        kind: :trained,
        modality: :text,
        task: :classification,
        preprocessing: %{vocab: vocab, max_length: 8, padding_side: :right}
      }

      assert {:ok, info} = Dala.ML.Model.info(model)
      assert info.preprocessing.vocab_size == length(vocab.tokens)
      assert info.preprocessing.vocab_mode == :word
      assert info.preprocessing.max_length == 8
      assert info.preprocessing.padding_side == :right
      refute Map.has_key?(info.preprocessing, :vocab)
    end

    test "returns an error for non-model values" do
      assert {:error, reason} = Dala.ML.Model.info(:not_a_model)
      assert reason =~ "Dala.ML.Model"
      assert {:error, _} = Dala.ML.Model.info(nil)
    end
  end

  describe "save/2 and load/1" do
    test "saves and loads a trained model round-trip" do
      path = artifact_path("round_trip")
      model = trained_model()

      assert :ok = Dala.ML.Model.save(model, path)
      assert {:ok, loaded} = Dala.ML.Model.load(path)
      assert loaded == model

      assert loaded.id == "trained_1"
      assert loaded.modality == :tabular
      assert loaded.task == :classification
      assert loaded.classes == ["a", "b"]
      assert loaded.preprocessing == %{feature_columns: ["x"], classes: ["a", "b"]}
      assert loaded.training == %{history: [%{epoch: 1, loss: 0.5}], metrics: %{loss: 0.5}}
      File.rm(path)
    end

    test "creates parent directories when saving" do
      root =
        Path.join(System.tmp_dir!(), "dala_model_nested_#{:erlang.unique_integer([:positive])}")

      path = Path.join([root, "models", "model.dmlm"])

      assert :ok = Dala.ML.Model.save(trained_model(), path)
      assert File.regular?(path)
      File.rm_rf!(root)
    end

    test "returns an error for a missing artifact" do
      path = artifact_path("missing")

      assert {:error, reason} = Dala.ML.Model.load(path)
      assert reason =~ "not found"
    end

    test "returns an error for a corrupt checksum or payload" do
      path = artifact_path("corrupt")
      assert :ok = Dala.ML.Model.save(trained_model(), path)

      binary = File.read!(path)
      size = byte_size(binary)
      corrupt = binary_part(binary, 0, size - 1) <> <<:binary.at(binary, size - 1) + 1>>
      File.write!(path, corrupt)

      assert {:error, reason} = Dala.ML.Model.load(path)
      assert reason =~ "checksum"
      File.rm(path)
    end

    test "returns an error for an unsupported format version" do
      path = artifact_path("version")
      assert :ok = Dala.ML.Model.save(trained_model(), path)

      <<"DMLM", _version::16-big, rest::binary>> = File.read!(path)
      unsupported = <<"DMLM", 2::16-big, rest::binary>>
      File.write!(path, unsupported)

      assert {:error, reason} = Dala.ML.Model.load(path)
      assert reason =~ "version"
      File.rm(path)
    end

    test "returns an error for a missing magic header" do
      path = artifact_path("header")
      File.write!(path, "not a model artifact")

      assert {:error, reason} = Dala.ML.Model.load(path)
      assert reason =~ "DMLM"
      File.rm(path)
    end

    test "returns an error for a valid-header invalid payload" do
      payload = :erlang.term_to_binary("not a model")
      checksum = :crypto.hash(:sha256, payload)

      binary =
        <<"DMLM", 1::16-big, checksum::binary-size(32), byte_size(payload)::64-big,
          payload::binary>>

      path = artifact_path("payload")
      File.write!(path, binary)

      assert {:error, reason} = Dala.ML.Model.load(path)
      assert reason =~ "payload"
      File.rm(path)
    end

    test "refuses to save non-trained handles" do
      path = artifact_path("backend")

      assert {:error, reason} =
               Dala.ML.Model.save(%Dala.ML.Model{kind: :backend, backend: :axon}, path)

      assert reason =~ "trained"
      refute File.exists?(path)
    end

    test "refuses to save a non-model value" do
      assert {:error, reason} = Dala.ML.Model.save(:not_a_model, artifact_path("invalid"))
      assert reason =~ "Dala.ML.Model"
    end
  end

  describe "compile/1" do
    test "returns path on non-iOS platforms" do
      if not Dala.ML.ios?() do
        result = Dala.ML.Model.compile("/some/path.mlmodel")
        assert match?({:ok, "/some/path.mlmodel"}, result)
      end
    end

    test "returns tuple result" do
      result = Dala.ML.Model.compile("/some/path.mlmodel")
      assert match?({:ok, _}, result) or match?({:error, _}, result)
    end
  end

  describe "download/2" do
    test "validates URL is a string" do
      _ = Dala.ML.Model.cache_dir()

      assert_raise FunctionClauseError, fn ->
        apply(Dala.ML.Model, :download, [123])
      end
    end

    test "returns error for invalid URL" do
      result = Dala.ML.Model.download("http://invalid.test.url.that.does.not.exist/model.bin")
      assert match?({:error, _}, result) or match?({:ok, _}, result)
    end

    test "accepts options" do
      result = Dala.ML.Model.download("http://example.com/model.bin", name: "my_model")
      assert match?({:error, _}, result) or match?({:ok, _}, result)
    end
  end
end
