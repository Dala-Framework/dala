defmodule Dala.ML.PipelineTest do
  use ExUnit.Case, async: true

  alias Dala.ML

  defp tabular_records do
    [
      %{"x" => 0.0, "y" => 0.0, "label" => "a"},
      %{"x" => 0.1, "y" => 0.1, "label" => "a"},
      %{"x" => 1.0, "y" => 1.0, "label" => "b"},
      %{"x" => 1.1, "y" => 1.1, "label" => "b"}
    ]
  end

  defp vision_pairs do
    red = Nx.broadcast(255, {8, 8, 3}) |> Nx.as_type(:u8)

    blue =
      Nx.broadcast(0, {8, 8, 3})
      |> Nx.put_slice([0, 0, 2], Nx.broadcast(255, {8, 8, 1}))
      |> Nx.as_type(:u8)

    [{red, "red"}, {blue, "blue"}, {red, "red"}, {blue, "blue"}]
  end

  test "tabular fit/predict/evaluate/save/load round-trip" do
    assert {:ok, model} =
             ML.fit_tabular(tabular_records(),
               target: "label",
               epochs: 1,
               batch_size: 2,
               val_split: 0.25,
               seed: 7
             )

    assert {:ok, pred} = ML.predict(model, %{"x" => 0.05, "y" => 0.05})
    assert pred.label in ["a", "b"]
    assert is_float(pred.confidence)
    assert is_map(pred.scores)

    assert {:ok, [p1, p2]} =
             ML.predict_batch(model, [%{"x" => 0.0, "y" => 0.0}, %{"x" => 1.0, "y" => 1.0}])

    assert is_binary(p1.label)
    assert is_binary(p2.label)

    assert {:ok, metrics} = ML.evaluate(model, tabular_records())
    assert is_number(metrics.accuracy)

    path = Path.join(System.tmp_dir!(), "dala_tabular_#{System.unique_integer([:positive])}.dmlm")
    assert :ok = ML.save(model, path)
    assert {:ok, loaded} = ML.load(path)
    assert {:ok, pred2} = ML.predict(loaded, %{"x" => 0.05, "y" => 0.05})
    assert pred2.label == pred.label
    File.rm(path)
  end

  test "unified fit detects tabular modality" do
    assert {:ok, model} =
             ML.fit(tabular_records(), target: "label", epochs: 1, batch_size: 2, seed: 1)

    assert model.modality == :tabular
  end

  test "text fit/predict/evaluate/save/load round-trip" do
    pairs = [
      {"good movie", "pos"},
      {"bad movie", "neg"},
      {"great film", "pos"},
      {"awful film", "neg"}
    ]

    assert {:ok, model} = ML.fit_text(pairs, epochs: 1, batch_size: 2, max_length: 6, seed: 3)
    assert model.modality == :text
    assert model.preprocessing.max_length == 6

    assert {:ok, pred} = ML.predict(model, "good film")
    assert pred.label in ["pos", "neg"]
    assert is_map(pred.scores)

    assert {:ok, metrics} = ML.evaluate(model, pairs)
    assert is_number(metrics.accuracy)

    path = Path.join(System.tmp_dir!(), "dala_text_#{System.unique_integer([:positive])}.dmlm")
    assert :ok = ML.save(model, path)
    assert {:ok, loaded} = ML.load(path)
    assert {:ok, pred2} = ML.predict(loaded, "good film")
    assert pred2.label == pred.label
    File.rm(path)
  end

  test "vision fit/predict/evaluate/save/load round-trip" do
    assert {:ok, model} =
             ML.fit_vision(vision_pairs(),
               epochs: 1,
               batch_size: 2,
               size: {8, 8},
               normalization: :minmax,
               channels: :last,
               seed: 2
             )

    assert model.modality == :vision
    assert model.classes == ["blue", "red"] or model.classes == ["red", "blue"]

    red = Nx.broadcast(255, {8, 8, 3}) |> Nx.as_type(:u8)
    assert {:ok, pred} = ML.predict(model, red)
    assert pred.label in model.classes

    assert {:ok, metrics} = ML.evaluate(model, vision_pairs())
    assert is_number(metrics.accuracy)

    path = Path.join(System.tmp_dir!(), "dala_vision_#{System.unique_integer([:positive])}.dmlm")
    assert :ok = ML.save(model, path)
    assert {:ok, loaded} = ML.load(path)
    assert {:ok, pred2} = ML.predict(loaded, red)
    assert pred2.label == pred.label
    File.rm(path)
  end

  test "fit returns descriptive errors for invalid inputs" do
    assert {:error, reason} = ML.fit_tabular([], target: "label")
    assert is_binary(reason)

    assert {:error, reason} = ML.fit_text([], epochs: 1)
    assert is_binary(reason)

    assert {:error, reason} = ML.fit("not a directory")
    assert reason =~ "ambiguous" or is_binary(reason)
  end
end
