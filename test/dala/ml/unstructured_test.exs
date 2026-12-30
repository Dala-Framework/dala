defmodule Dala.ML.Unstructured.Test do
  use ExUnit.Case, async: true

  alias Dala.ML.Dataset
  alias Dala.ML.Training
  alias Dala.ML.Unstructured
  alias Dala.ML.Unstructured.Encoder

  defp tmp_path(name) do
    Path.join(
      System.tmp_dir!(),
      "dala_unstructured_#{name}_#{:erlang.unique_integer([:positive])}"
    )
  end

  defp classification_records do
    [
      %{"age" => 20, "city" => "NY", "label" => "yes"},
      %{"age" => 30, "city" => "LA", "label" => "no"},
      %{"age" => 40, "city" => "NY", "label" => "yes"}
    ]
  end

  defp regression_records do
    [
      %{"x" => 1.0, "y" => 2.0, "target" => 3.0},
      %{"x" => 2.0, "y" => 4.0, "target" => 6.0},
      %{"x" => 3.0, "y" => 6.0, "target" => 9.0},
      %{"x" => 4.0, "y" => 8.0, "target" => 12.0}
    ]
  end

  describe "ingestion" do
    test "from_maps normalizes keys and preserves order" do
      records = [%{age: 20, name: "alice"}, %{age: 30, name: "bob"}]

      assert {:ok, normalized} = Unstructured.from_maps(records)
      assert normalized == [%{"age" => 20, "name" => "alice"}, %{"age" => 30, "name" => "bob"}]
    end

    test "from_maps returns errors for empty or invalid records" do
      assert {:error, reason} = Unstructured.from_maps([])
      assert reason =~ "empty"

      assert {:error, reason} = Unstructured.from_maps([%{"a" => 1}, "not a map"])
      assert reason =~ "record 2"
    end

    test "from_csv parses quoted commas, escapes, and multiline fields" do
      csv =
        "name,note,id\n\"Smith, John\",\"line one\nline two\",1\n\"She said \"\"hi\"\"\",plain,2\n"

      assert {:ok, records} = Unstructured.from_csv(csv)
      assert length(records) == 2
      assert Enum.at(records, 0)["name"] == "Smith, John"
      assert Enum.at(records, 0)["note"] == "line one\nline two"
      assert Enum.at(records, 1)["name"] == "She said \"hi\""
      assert Enum.at(records, 1)["id"] == "2"
    end

    test "from_csv accepts a file path" do
      path = tmp_path("data") <> ".csv"
      File.write!(path, "a,b\n1,2\n3,4\n")
      on_exit(fn -> File.rm(path) end)

      assert {:ok, [%{"a" => "1", "b" => "2"}, %{"a" => "3", "b" => "4"}]} =
               Unstructured.from_csv(path)
    end

    test "from_csv returns errors for malformed CSV" do
      assert {:error, reason} = Unstructured.from_csv("a,b\n1\n")
      assert reason =~ "CSV parse error"
      assert reason =~ "row 2"

      assert {:error, reason} = Unstructured.from_csv("")
      assert reason =~ "missing header row"

      assert {:error, reason} = Unstructured.from_csv("a,b\n")
      assert reason =~ "no data rows"
    end

    test "from_json loads an array of objects" do
      json = ~s([{"name":"alice","age":30},{"name":"bob","age":25}])

      assert {:ok, [%{"name" => "alice", "age" => 30}, %{"name" => "bob", "age" => 25}]} =
               Unstructured.from_json(json)
    end

    test "from_json returns errors for invalid shapes" do
      assert {:error, reason} = Unstructured.from_json(~s({"name":"alice"}))
      assert reason =~ "array of objects"

      assert {:error, reason} = Unstructured.from_json(~s([{"a":1}, 2]))
      assert reason =~ "record 2"

      assert {:error, reason} = Unstructured.from_json("[]")
      assert reason =~ "no records"

      assert {:error, reason} = Unstructured.from_json("{bad json")
      assert reason =~ "Invalid JSON"
    end

    test "from_jsonl skips blank lines and loads records" do
      jsonl = ~s({"a":1}\n\n{"a":2}\n)

      assert {:ok, [%{"a" => 1}, %{"a" => 2}]} = Unstructured.from_jsonl(jsonl)
    end

    test "from_jsonl reports invalid JSON and non-objects with line numbers" do
      assert {:error, reason} = Unstructured.from_jsonl(~s({"a":1}\nnot json\n))
      assert reason =~ "line 2"
      assert reason =~ "invalid JSON"

      assert {:error, reason} = Unstructured.from_jsonl(~s({"a":1}\n[1,2]\n))
      assert reason =~ "line 2"
      assert reason =~ "must be a JSON object"

      assert {:error, reason} = Unstructured.from_jsonl("\n\n")
      assert reason =~ "no records"
    end
  end

  describe "infer_schema/2" do
    test "infers numeric, categorical, and unknown columns with missing counts" do
      records = [
        %{"age" => 30, "name" => "alice", "note" => nil},
        %{"age" => 25, "name" => "bob", "note" => ""},
        %{"age" => nil, "name" => "carol", "note" => "x"}
      ]

      assert {:ok, schema} = Unstructured.infer_schema(records)

      assert schema == [
               %{name: "age", type: :numeric, missing: 1, role: :feature},
               %{name: "name", type: :categorical, missing: 0, role: :feature},
               %{name: "note", type: :categorical, missing: 2, role: :feature}
             ]

      all_missing = [%{"empty" => nil}, %{"empty" => ""}]

      assert {:ok, [%{name: "empty", type: :unknown, missing: 2}]} =
               Unstructured.infer_schema(all_missing)
    end

    test "treats mixed numeric and string columns as categorical" do
      records = [%{"value" => 1}, %{"value" => "two"}]

      assert {:ok, [%{name: "value", type: :categorical}]} =
               Unstructured.infer_schema(records)
    end

    test "supports target, ignore, and type overrides" do
      records = [
        %{"id" => 1, "code" => 10, "label" => "a"},
        %{"id" => 2, "code" => 20, "label" => "b"}
      ]

      assert {:ok, schema} =
               Unstructured.infer_schema(records,
                 target: "label",
                 ignore: ["id"],
                 types: %{"code" => :categorical}
               )

      assert schema == [
               %{name: "code", type: :categorical, missing: 0, role: :feature},
               %{name: "id", type: :numeric, missing: 0, role: :ignored},
               %{name: "label", type: :categorical, missing: 0, role: :target}
             ]
    end

    test "returns errors for invalid schema options" do
      records = [%{"a" => 1}]

      assert {:error, reason} = Unstructured.infer_schema(records, types: %{"a" => :bogus})
      assert reason =~ "invalid type override"

      assert {:error, reason} = Unstructured.infer_schema(records, target: "a", ignore: ["a"])
      assert reason =~ "both target and ignored"

      assert {:error, reason} = Unstructured.infer_schema([])
      assert reason =~ "empty"
    end
  end

  describe "Encoder fit/transform" do
    test "fits on training data with scaled numerics and category metadata" do
      records = classification_records()
      assert {:ok, encoder} = Encoder.fit(records, target: "label")

      assert encoder.task == :classification
      assert encoder.classes == ["no", "yes"]
      assert encoder.num_features == 3
      assert encoder.feature_columns == ["age", "city=LA", "city=NY"]
    end

    test "transform scales numerics and one-hot encodes categories" do
      records = classification_records()
      {:ok, encoder} = Encoder.fit(records, target: "label")

      assert {:ok, dataset} = Encoder.transform(encoder, records)
      assert %Dataset{} = dataset
      assert Nx.shape(dataset.inputs) == {3, 3}
      assert Nx.type(dataset.inputs) == {:f, 32}
      assert Nx.shape(dataset.targets) == {3}
      assert Nx.to_list(dataset.targets) == [1, 0, 1]
      assert dataset.metadata.task == :classification
      assert dataset.metadata.classes == ["no", "yes"]
      assert dataset.metadata.dropped_rows == 0
      assert dataset.metadata.kept_rows == 3

      [row0, row1, _row2] = Nx.to_list(dataset.inputs)
      assert_in_delta Enum.at(row0, 0), (20 - 30) / :math.sqrt(200 / 3), 1.0e-4
      assert Enum.at(row0, 1) == 0.0
      assert Enum.at(row0, 2) == 1.0
      assert Enum.at(row1, 1) == 1.0
      assert Enum.at(row1, 2) == 0.0
    end

    test "reuses training statistics and handles unseen categories" do
      train = [
        %{"age" => 10, "city" => "A", "label" => "x"},
        %{"age" => 20, "city" => "B", "label" => "y"}
      ]

      validation = [%{"age" => 30, "city" => "C", "label" => "x"}]

      assert {:ok, encoder} = Encoder.fit(train, target: "label", numeric_scaling: :standard)
      assert {:ok, dataset} = Encoder.transform(encoder, validation)

      [row] = Nx.to_list(dataset.inputs)
      assert_in_delta Enum.at(row, 0), (30 - 15) / 5.0, 1.0e-4
      assert Enum.at(row, 1) == 0.0
      assert Enum.at(row, 2) == 0.0
    end

    test "transform_features/2 encodes feature rows without a target column" do
      records = classification_records()
      {:ok, encoder} = Encoder.fit(records, target: "label")

      feature_records = [
        %{"age" => 20, "city" => "NY"},
        %{"age" => 30, "city" => "LA"},
        %{"age" => 40, "city" => "NY"}
      ]

      assert {:ok, features} = Encoder.transform_features(encoder, feature_records)
      assert Nx.shape(features) == {3, 3}
      assert Nx.type(features) == {:f, 32}

      assert {:ok, dataset} = Encoder.transform(encoder, records)
      assert Nx.to_list(features) == Nx.to_list(dataset.inputs)
    end

    test "transform_features/2 imputes missing values and handles unseen categories" do
      train = [
        %{"age" => 10, "city" => "A", "label" => "x"},
        %{"age" => 20, "city" => "B", "label" => "y"},
        %{"age" => 30, "city" => "A", "label" => "x"}
      ]

      assert {:ok, encoder} =
               Encoder.fit(train,
                 target: "label",
                 missing: :mean,
                 numeric_scaling: :none,
                 categorical_encoding: :label
               )

      assert {:ok, features} =
               Encoder.transform_features(encoder, [%{"age" => nil, "city" => "unseen"}])

      [row] = Nx.to_list(features)
      assert_in_delta Enum.at(row, 0), 20.0, 1.0e-6
      assert Enum.at(row, 1) == 2.0
    end

    test "transform_features/2 returns errors for missing values with :error or :drop" do
      records = [
        %{"age" => 10, "city" => "A", "label" => "x"},
        %{"age" => 20, "city" => "B", "label" => "y"}
      ]

      for strategy <- [:error, :drop] do
        assert {:ok, encoder} = Encoder.fit(records, target: "label", missing: strategy)

        assert {:error, reason} =
                 Encoder.transform_features(encoder, [%{"age" => nil, "city" => "A"}])

        assert reason =~ "missing value"
      end
    end

    test "transform_features/2 validates records and empty input" do
      {:ok, encoder} = Encoder.fit(classification_records(), target: "label")

      assert {:error, _} = Encoder.transform_features(encoder, [])
      assert {:error, _} = Encoder.transform_features(encoder, [%{"age" => "bad"}])
    end

    test "supports label encoding and unknown category bucket" do
      records = [
        %{"age" => 10, "city" => "A", "label" => "x"},
        %{"age" => 20, "city" => "B", "label" => "y"}
      ]

      assert {:ok, encoder} =
               Encoder.fit(records,
                 target: "label",
                 categorical_encoding: :label,
                 numeric_scaling: :none
               )

      assert encoder.num_features == 2
      assert encoder.feature_columns == ["age", "city"]

      assert {:ok, dataset} =
               Encoder.transform(encoder, [%{"age" => 5, "city" => "unknown", "label" => "x"}])

      [row] = Nx.to_list(dataset.inputs)
      assert Enum.at(row, 1) == 2.0
    end

    test "one-hot encodes three known categories into three indicator columns" do
      records =
        for city <- ["A", "B", "C"] do
          %{"city" => city, "label" => "x"}
        end

      assert {:ok, encoder} = Encoder.fit(records, target: "label")
      assert encoder.num_features == 3
      assert encoder.feature_columns == ["city=A", "city=B", "city=C"]

      assert {:ok, dataset} = Encoder.transform(encoder, records)
      assert Nx.to_list(dataset.inputs) == [[1.0, 0.0, 0.0], [0.0, 1.0, 0.0], [0.0, 0.0, 1.0]]
    end

    test "missing :error strategy returns errors on missing values" do
      records = [
        %{"age" => 10, "city" => "A", "label" => "x"},
        %{"age" => nil, "city" => "B", "label" => "y"}
      ]

      assert {:error, reason} = Encoder.fit(records, target: "label")
      assert reason =~ "missing value"

      clean = [%{"age" => 10, "city" => "A", "label" => "x"}]
      assert {:ok, encoder} = Encoder.fit(clean, target: "label")

      assert {:error, reason} =
               Encoder.transform(encoder, [%{"age" => nil, "city" => "A", "label" => "x"}])

      assert reason =~ "missing value"
    end

    test "missing :drop strategy drops incomplete rows at fit and transform" do
      fit_records = [
        %{"age" => 10, "city" => "A", "label" => "x"},
        %{"age" => nil, "city" => "B", "label" => "y"}
      ]

      assert {:ok, encoder} = Encoder.fit(fit_records, target: "label", missing: :drop)
      assert encoder.num_features == 2

      transform_records = [
        %{"age" => 12, "city" => "A", "label" => "x"},
        %{"age" => nil, "city" => "B", "label" => "y"}
      ]

      assert {:ok, dataset} = Encoder.transform(encoder, transform_records)
      assert Nx.shape(dataset.inputs) == {1, 2}
      assert dataset.metadata.dropped_rows == 1
      assert dataset.metadata.kept_rows == 1

      all_incomplete = [
        %{"age" => 10, "city" => "A", "label" => nil},
        %{"age" => nil, "city" => nil, "label" => "x"}
      ]

      assert {:error, reason} =
               Encoder.fit(all_incomplete, target: "label", missing: :drop)

      assert reason =~ "all records were dropped"
    end

    test "missing :zero, :mean, :median, and :mode strategies impute values" do
      fit_records = [
        %{"age" => 10, "city" => "A", "label" => "x"},
        %{"age" => 20, "city" => "A", "label" => "y"},
        %{"age" => 30, "city" => "B", "label" => "x"},
        %{"age" => nil, "city" => nil, "label" => "x"}
      ]

      for strategy <- [:zero, :mean, :median, :mode] do
        assert {:ok, encoder} =
                 Encoder.fit(fit_records,
                   target: "label",
                   missing: strategy,
                   numeric_scaling: :none,
                   categorical_encoding: :label
                 )

        assert {:ok, dataset} =
                 Encoder.transform(encoder, [%{"age" => nil, "city" => nil, "label" => "x"}])

        [row] = Nx.to_list(dataset.inputs)

        case strategy do
          :zero ->
            assert Enum.at(row, 0) == 0.0
            assert Enum.at(row, 1) == 2.0

          :mean ->
            assert Enum.at(row, 0) == 20.0

          :median ->
            assert Enum.at(row, 0) == 20.0

          :mode ->
            assert Enum.at(row, 0) == 10.0
            assert Enum.at(row, 1) == 0.0
        end
      end
    end

    test "fit_transform returns dataset and encoder" do
      assert {:ok, %{dataset: dataset, encoder: %Encoder{}}} =
               Encoder.fit_transform(classification_records(), target: "label")

      assert Nx.shape(dataset.inputs) == {3, 3}
    end

    test "supports regression targets with float output shape" do
      assert {:ok, encoder} =
               Encoder.fit(regression_records(), target: "target", task: :regression)

      assert encoder.task == :regression
      assert encoder.classes == nil

      assert {:ok, dataset} = Encoder.transform(encoder, regression_records())
      assert Nx.shape(dataset.targets) == {4, 1}
      assert Nx.type(dataset.targets) == {:f, 32}
      assert dataset.metadata.task == :regression
    end

    test "returns errors for missing target and invalid options" do
      records = classification_records()

      assert {:error, reason} = Encoder.fit(records, [])
      assert reason =~ "target"

      assert {:error, reason} = Encoder.fit(records, target: "missing")
      assert reason =~ "not found"

      assert {:error, reason} = Encoder.fit(records, target: "label", missing: :bogus)
      assert reason =~ "missing"

      assert {:error, reason} = Encoder.fit(records, target: "label", task: :bogus)
      assert reason =~ "task"
    end
  end

  describe "split/2 and prepare/2" do
    test "split is deterministic with a seed and preserves all records" do
      records = for i <- 0..9, do: %{"id" => i}

      first = Unstructured.split(records, val_split: 0.2, test_split: 0.2, seed: 42)
      second = Unstructured.split(records, val_split: 0.2, test_split: 0.2, seed: 42)

      assert length(first.train) == 6
      assert length(first.validation) == 2
      assert length(first.test) == 2
      assert first == second

      ids =
        Enum.map(first.train ++ first.validation ++ first.test, & &1["id"])
        |> Enum.sort()

      assert ids == Enum.to_list(0..9)

      other = Unstructured.split(records, val_split: 0.2, test_split: 0.2, seed: 7)
      refute other.train == first.train
    end

    test "split without shuffle preserves order and returns nil for empty splits" do
      records = for i <- 0..4, do: %{"id" => i}
      split = Unstructured.split(records, val_split: 0.2, shuffle: false)

      assert Enum.map(split.train, & &1["id"]) == [0, 1, 2, 3]
      assert Enum.map(split.validation, & &1["id"]) == [4]
      assert split.test == nil
    end

    test "prepare fits on training only and transforms validation/test" do
      records = [
        %{"age" => 10, "city" => "A", "label" => "x"},
        %{"age" => 20, "city" => "A", "label" => "y"},
        %{"age" => 30, "city" => "A", "label" => "x"},
        %{"age" => 40, "city" => "A", "label" => "y"},
        %{"age" => 50, "city" => "Z", "label" => "x"}
      ]

      assert {:ok, prepared} =
               Unstructured.prepare(records,
                 target: "label",
                 val_split: 0.2,
                 test_split: 0.0,
                 shuffle: false,
                 seed: 0
               )

      assert %Dataset{} = prepared.train
      assert %Dataset{} = prepared.validation
      assert prepared.test == nil
      assert %Encoder{} = prepared.encoder
      assert prepared.metadata.num_features == 2
      assert prepared.metadata.classes == ["x", "y"]
      assert prepared.encoder.feature_columns == ["age", "city=A"]
      refute "city=Z" in prepared.encoder.feature_columns

      [row] = Nx.to_list(prepared.validation.inputs)
      assert Enum.at(row, 1) == 0.0

      {inputs, targets} = Dataset.to_tuple(prepared.train)
      assert Nx.shape(inputs) == {4, 2}
      assert Nx.shape(targets) == {4}
    end
  end

  describe "model presets and end-to-end training" do
    test "classifier_model/1 produces class logits" do
      model = Unstructured.classifier_model(input_size: 12, classes: 4, hidden_sizes: [8])
      assert %Axon{} = model

      {init_fn, _predict_fn} = Axon.build(model)
      params = init_fn.(Nx.template({2, 12}, :f32), %{})
      input = Nx.broadcast(Nx.tensor(1.0, type: :f32), {2, 12})
      output = Axon.predict(model, params, input)

      assert Nx.shape(output) == {2, 4}
    end

    test "regression_model/1 produces one numeric prediction per sample" do
      model = Unstructured.regression_model(input_size: 12, hidden_sizes: [8])
      assert %Axon{} = model

      {init_fn, _predict_fn} = Axon.build(model)
      params = init_fn.(Nx.template({2, 12}, :f32), %{})
      input = Nx.broadcast(Nx.tensor(1.0, type: :f32), {2, 12})
      output = Axon.predict(model, params, input)

      assert Nx.shape(output) == {2, 1}
    end

    test "trains a tabular classifier end-to-end for one epoch" do
      records = classification_records() ++ classification_records()

      assert {:ok, prepared} =
               Unstructured.prepare(records, target: "label", val_split: 0.0, shuffle: false)

      model =
        Unstructured.classifier_model(
          input_size: prepared.metadata.num_features,
          classes: length(prepared.metadata.classes)
        )

      result =
        Training.train(model, prepared.train, epochs: 1, batch_size: 6, task: :classification)

      assert {:ok, %{backend: :axon, history: [entry], metrics: metrics}} = result
      assert entry.epoch == 1
      assert is_number(entry.loss)
      assert is_number(metrics.loss)
    end

    test "trains a tabular regressor end-to-end for one epoch" do
      assert {:ok, prepared} =
               Unstructured.prepare(regression_records(),
                 target: "target",
                 task: :regression,
                 val_split: 0.0,
                 shuffle: false
               )

      model = Unstructured.regression_model(input_size: prepared.metadata.num_features)

      result = Training.train(model, prepared.train, epochs: 1, batch_size: 4, task: :regression)

      assert {:ok, %{backend: :axon, history: [entry], metrics: metrics}} = result
      assert entry.epoch == 1
      assert is_number(entry.loss)
      assert is_number(metrics.loss)
    end
  end
end
