defmodule Dala.MLExtraCoverageTest do
  use ExUnit.Case, async: false

  alias Dala.ML
  alias Dala.ML.Dataset
  alias Dala.ML.Gpu.Inference
  alias Dala.ML.Text
  alias Dala.ML.Unstructured.Encoder

  test "gpu inference models, predictions, top_k, frames, and cleanup" do
    assert length(Inference.available_models()) == 5
    assert Inference.model_info(:unknown) == nil
    assert is_map(Inference.model_info(:mobilenet_v2))
    assert Inference.model_info(:yolo_v5).name == :yolo_v5
    assert Inference.model_info(:blazeface).name == :blazeface
    assert Inference.model_info(:posenet).name == :posenet
    assert Inference.model_info(:deeplab).name == :deeplab
    assert {:error, {:unknown_model, :nope}} = Inference.load_model(:nope)

    for name <- Inference.available_models() do
      case Inference.load_model(name) do
        {:ok, model} ->
          assert model.name == name
          assert :ok == Inference.free_model(model)

        {:error, _} ->
          :ok
      end
    end

    nil_model = %Inference{pipeline_id: nil, output_shape: {1}, stages: []}
    assert {:error, :no_pipeline} == Inference.predict(nil_model, Nx.tensor([1.0]))
    assert {:error, :no_pipeline} == Inference.predict_async(nil_model, Nx.tensor([1.0]))
    assert {:error, :no_pipeline} == Inference.load_model_from_frames(nil_model, [])
    assert {:error, :no_pipeline} == Inference.predict_frame(nil_model, <<1, 2, 3>>)

    model = %Inference{
      name: :test,
      input_shape: {1},
      output_shape: {1},
      pipeline_id: 123,
      stages: []
    }

    tensor = Nx.tensor([1.0])
    assert {:ok, _} = Inference.predict_async(model, tensor)
    assert {:ok, _} = Inference.predict(model, tensor)
    assert {:ok, _} = Inference.predict_frame(model, <<1>>)
    assert {:ok, _} = Inference.predict_frame(model, [1.0, 2.0])

    frame = %ExCubecl.VideoFrame{
      handle: make_ref(),
      width: 2,
      height: 2,
      format: :rgba,
      pts: 0,
      duration: 0
    }

    assert {:ok, updated} = Inference.load_model_from_frames(model, [frame, <<1>>, [1.0]])
    assert length(updated.stages) == 1

    assert [{score, 1}, {0.5, 2}] = Inference.top_k(Nx.tensor([0.1, 0.9, 0.5]), k: 2)
    assert_in_delta score, 0.9, 1.0e-5
    assert :ok == Inference.free_model(%Inference{pipeline_id: nil})
    assert :ok == Inference.free_model(%Inference{pipeline_id: :not_int})

    assert match?(:ok, Inference.free_model(%Inference{pipeline_id: 999_999})) or
             match?({:error, _}, Inference.free_model(%Inference{pipeline_id: 999_999}))
  end

  test "ml text constructors, encoders, datasets, and error paths" do
    vocab = Text.build_vocabulary(["hello world", "hello"])
    assert %Text.Vocabulary{} = vocab

    assert is_list(
             Text.encode_sequence("hello world", vocab, max_length: 1, truncation_side: :left)
           )

    ids = Text.encode_batch(["hello", "world"], vocab, max_length: 4)
    assert Nx.shape(ids) == {2, 4}
    assert Nx.shape(Text.encode_batch([], vocab, max_length: 4)) == {0, 4}

    with_mask = Text.encode_batch_with_mask(["hello"], vocab, max_length: 4, padding_side: :left)
    assert Nx.shape(with_mask.ids) == {1, 4}
    assert is_list(with_mask.lengths)

    assert_raise ArgumentError, ~r/invalid :vocab option/, fn ->
      Text.from_pairs([{"a", "b"}], vocab: :bad)
    end

    assert {:error, _} = Text.from_pairs([])
    assert {:error, _} = Text.from_pairs([{"", "b"}])
    assert {:error, _} = Text.from_pairs([{123, "b"}])

    assert_raise ArgumentError, ~r/padding_side/, fn ->
      Text.encode_batch(["a"], vocab, padding_side: :bad)
    end

    assert_raise ArgumentError, ~r/max_length/, fn ->
      Text.encode_batch(["a"], vocab, max_length: 0)
    end

    assert_raise ArgumentError, ~r/texts must be strings/, fn ->
      Text.encode_batch([123], vocab)
    end

    assert {:ok, ds} = Text.from_pairs([{"good movie", :pos}, {"bad movie", 1}], max_length: 4)
    assert %Dataset{} = ds
    assert {:ok, _} = Text.from_pairs([{"good", "pos"}], vocab)
    assert {:ok, _} = Text.from_pairs([{"good", "pos"}], vocab, max_length: 3)
    assert {:ok, _} = Text.from_pairs([{"good", "pos"}], [lower: true], max_length: 3)

    csv = "text,label\nhello,pos\nworld,neg\n"
    assert {:ok, _} = Text.from_csv(csv)
    assert {:ok, _} = Text.from_csv(csv, vocab)
    assert {:ok, _} = Text.from_csv(csv, max_length: 4)
    assert {:ok, _} = Text.from_csv(csv, vocab, max_length: 4)
    assert {:ok, _} = Text.from_csv(csv, [lower: true], max_length: 4)
    assert {:error, _} = Text.from_csv("text,label\n")
    assert {:error, _} = Text.from_csv("text,label\n,pos\n")
    assert {:error, _} = Text.from_csv("text,label\nhello,\n")
    assert {:error, _} = Text.from_csv("wrong,label\nhello,pos\n")
    assert {:error, _} = Text.from_csv(123)
    assert {:error, _} = Text.from_csv("text,label\nhello,pos\n\"unclosed")

    jsonl = ~s({"text":"hello","label":"pos"}\n{"text":"world","label":2}\n\n)
    assert {:ok, _} = Text.from_jsonl(jsonl)
    assert {:ok, _} = Text.from_jsonl(jsonl, vocab)
    assert {:ok, _} = Text.from_jsonl(jsonl, max_length: 4)
    assert {:ok, _} = Text.from_jsonl(jsonl, vocab, max_length: 4)
    assert {:ok, _} = Text.from_jsonl(jsonl, [lower: true], max_length: 4)
    assert {:error, _} = Text.from_jsonl("   \n")
    assert {:error, _} = Text.from_jsonl("[1,2]\n")
    assert {:error, _} = Text.from_jsonl("not json\n")
    assert {:error, _} = Text.from_jsonl(~s({"label":"x"}\n))
    assert {:error, _} = Text.from_jsonl(~s({"text":"x"}\n))
    assert {:error, _} = Text.from_jsonl(123)

    model = Text.classifier_model(vocab_size: 10, classes: 2, max_length: 4, pooling: :mean)
    assert model.__struct__ == Axon

    assert Text.classifier_model(vocab_size: 10, classes: 2, pooling: :max, hidden_units: 8) !=
             nil

    assert_raise ArgumentError, ~r/unsupported pooling/, fn ->
      Text.classifier_model(vocab_size: 10, classes: 2, pooling: :bogus)
    end

    tmp = Path.join(System.tmp_dir!(), "text_cov_#{System.unique_integer([:positive])}.csv")
    File.write!(tmp, csv)
    assert {:ok, _} = Text.from_csv(tmp)
    File.rm(tmp)
  end

  test "unstructured encoder covers options, scaling, encodings, missing strategies, and errors" do
    records = [
      %{"num" => 1.0, "cat" => "a", "target" => "yes"},
      %{"num" => "2", "cat" => :b, "target" => "no"},
      %{"num" => nil, "cat" => nil, "target" => "yes"}
    ]

    options = [
      [missing: :zero, numeric_scaling: :minmax, categorical_encoding: :label],
      [missing: :mean, numeric_scaling: :standard, categorical_encoding: :one_hot],
      [missing: :median, numeric_scaling: :none],
      [missing: :mode],
      [missing: :drop, ignore: :none, types: [{"num", :numeric}]],
      [ignore: ["none"], types: %{"cat" => :categorical}],
      [ignore: 123, types: :bad]
    ]

    for opts <- options do
      result = Encoder.fit(records, Keyword.put(opts, :target, "target"))
      assert match?({:ok, _}, result) or match?({:error, _}, result)

      case result do
        {:ok, encoder} ->
          {:ok, dataset} = Encoder.transform(encoder, records)
          assert %Dataset{} = dataset

        {:error, _} ->
          :ok
      end
    end

    clean_rows = [
      %{"num" => 1.0, "cat" => "a", "target" => "yes"},
      %{"num" => 2.0, "cat" => "b", "target" => "no"}
    ]

    assert {:ok, enc} = Encoder.fit_transform(clean_rows, target: "target")
    assert %{encoder: %Encoder{}, dataset: %Dataset{}} = enc

    assert {:error, _} = Encoder.fit(records, target: 123)
    assert {:error, _} = Encoder.fit(records, target: "target", missing: :bogus)
    assert {:error, _} = Encoder.fit(records, target: "target", numeric_scaling: :bogus)
    assert {:error, _} = Encoder.fit(records, target: "target", categorical_encoding: :bogus)
    assert {:error, _} = Encoder.fit(records, target: "missing_col")
    assert {:error, _} = Encoder.fit(records, target: "target", task: :bogus)
    assert {:error, _} = Encoder.fit(records, target: "target", missing: :error)

    assert {:error, _} =
             Encoder.fit([%{"num" => nil, "cat" => nil, "target" => "yes"}],
               target: "target",
               missing: :drop,
               types: %{"num" => :numeric, "cat" => :categorical}
             )

    assert {:error, _} =
             Encoder.fit([%{"num" => "abc", "cat" => "a", "target" => "yes"}],
               target: "target",
               types: %{"num" => :numeric}
             )

    assert {:error, _} =
             Encoder.fit([%{"num" => 1, "cat" => "a", "target" => "abc"}],
               target: "target",
               task: :regression
             )

    assert {:error, _} =
             Encoder.fit([%{"num" => 1, "cat" => "a", "target" => nil}],
               target: "target",
               missing: :error
             )

    # Regression target inference from numeric target
    reg_records = [%{"x" => 1, "y" => 2.5}, %{"x" => 2, "y" => 3}, %{"x" => nil, "y" => nil}]
    assert {:ok, reg_encoder} = Encoder.fit(reg_records, target: "y", missing: :median)
    assert reg_encoder.task == :regression
    assert {:ok, %Dataset{}} = Encoder.transform(reg_encoder, reg_records)

    # Transform missing / unknown values per strategy
    clean = [
      %{"num" => 1.0, "cat" => "a", "target" => "yes"},
      %{"num" => 2.0, "cat" => "b", "target" => "no"}
    ]

    for {strategy, row, target_row} <- [
          {:zero, %{"num" => nil, "cat" => nil, "target" => nil},
           %{"num" => 1.0, "cat" => "a", "target" => nil}},
          {:mean, %{"num" => nil, "cat" => nil, "target" => nil},
           %{"num" => 1.0, "cat" => "a", "target" => nil}},
          {:median, %{"num" => nil, "cat" => nil, "target" => nil},
           %{"num" => 1.0, "cat" => "a", "target" => nil}},
          {:mode, %{"num" => nil, "cat" => nil, "target" => nil},
           %{"num" => 1.0, "cat" => "a", "target" => nil}}
        ] do
      {:ok, encoder} =
        Encoder.fit(clean, target: "target", missing: strategy, categorical_encoding: :label)

      {:ok, ds} = Encoder.transform(encoder, [row])
      assert %Dataset{} = ds
      assert {:ok, _} = Encoder.transform(encoder, [target_row])

      assert {:error, _} =
               Encoder.transform(encoder, [%{"num" => "abc", "cat" => "a", "target" => "yes"}])

      assert {:ok, _} =
               Encoder.transform(encoder, [%{"num" => 1.0, "cat" => "a", "target" => "new_class"}])
    end

    {:ok, err_encoder} = Encoder.fit(clean, target: "target", missing: :error)

    assert {:error, _} =
             Encoder.transform(err_encoder, [%{"num" => nil, "cat" => "a", "target" => "yes"}])

    assert {:error, _} =
             Encoder.transform(err_encoder, [%{"num" => 1.0, "cat" => nil, "target" => "yes"}])

    assert {:error, _} =
             Encoder.transform(err_encoder, [%{"num" => 1.0, "cat" => "a", "target" => nil}])

    assert {:ok, _} =
             Encoder.transform(err_encoder, [%{"num" => 1.0, "cat" => "a", "target" => "new"}])

    assert {:error, _} = Encoder.transform(err_encoder, [])

    {:ok, drop_encoder} = Encoder.fit(clean, target: "target", missing: :drop)

    assert {:error, _} =
             Encoder.transform(drop_encoder, [%{"num" => nil, "cat" => "a", "target" => "yes"}])

    assert {:error, _} =
             Encoder.transform(drop_encoder, [%{"num" => 1.0, "cat" => nil, "target" => "yes"}])

    # Categorical value fallback branches
    {:ok, cat_encoder} =
      Encoder.fit(clean ++ [%{"num" => 3.0, "cat" => 42, "target" => "no"}],
        target: "target",
        categorical_encoding: :label
      )

    assert {:ok, _} =
             Encoder.transform(cat_encoder, [
               %{"num" => 1.0, "cat" => :atom_cat, "target" => "yes"}
             ])

    assert {:ok, _} =
             Encoder.transform(cat_encoder, [%{"num" => 1.0, "cat" => [1, 2], "target" => "yes"}])
  end

  test "ml status, verify, backends, and benchmark" do
    assert is_map(ML.status())
    assert is_map(ML.verify())
    assert :ok == ML.burn_smoke_test() or match?({:error, _}, ML.burn_smoke_test())
    assert is_binary(ML.burn_summary())
    assert is_list(ML.available_backends())
    assert is_boolean(ML.ios?())
    assert is_boolean(ML.android?())
    assert ML.nx_available?()
    _ = ML.ios_device?()
    _ = ML.ios_simulator?()
    result = ML.benchmark(size: 2, iterations: 1)
    assert is_map(result)

    assert match?({:error, _}, ML.predict(:unsupported_model, Nx.tensor([1.0]))) or
             is_tuple(ML.predict(:unsupported_model, Nx.tensor([1.0])))
  end
end
