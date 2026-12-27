defmodule Dala.ML.Dataset.Test do
  use ExUnit.Case, async: true

  alias Dala.ML.Dataset

  describe "construction" do
    test "new/3 stores tensors, metadata, and reports stats" do
      inputs = Nx.tensor([[1.0, 2.0], [3.0, 4.0], [5.0, 6.0]])
      targets = Nx.tensor([0, 1, 0])
      dataset = Dataset.new(inputs, targets, %{modality: :test})

      assert dataset.metadata == %{modality: :test}

      assert Dataset.stats(dataset) == %{
               num_samples: 3,
               input_shape: {3, 2},
               target_shape: {3},
               input_type: Nx.type(inputs),
               target_type: Nx.type(targets)
             }
    end

    test "new/3 raises when sample counts mismatch" do
      assert_raise ArgumentError, ~r/sample count mismatch/, fn ->
        Dataset.new(Nx.tensor([[1.0], [2.0]]), Nx.tensor([1, 2, 3]))
      end
    end

    test "from_tuple/1 and to_tuple/1 round-trip" do
      inputs = Nx.tensor([[1.0], [2.0]])
      targets = Nx.tensor([1, 0])

      dataset = Dataset.from_tuple({inputs, targets})
      assert %Dataset{} = dataset
      assert Dataset.to_tuple(dataset) == {inputs, targets}
    end

    test "from_samples/2 stacks samples" do
      dataset = Dataset.from_samples([{[1.0, 2.0], 0}, {[3.0, 4.0], 1}])

      assert Dataset.stats(dataset).num_samples == 2
      assert Dataset.stats(dataset).input_shape == {2, 2}
      assert Dataset.stats(dataset).target_shape == {2}
      assert Nx.to_list(dataset.inputs) == [[1.0, 2.0], [3.0, 4.0]]
      assert Nx.to_list(dataset.targets) == [0, 1]
    end

    test "from_samples/2 raises on empty input" do
      assert_raise ArgumentError, ~r/empty sample list/, fn -> Dataset.from_samples([]) end
    end

    test "map_inputs/2 and map_targets/2 transform tensors" do
      dataset = Dataset.new(Nx.tensor([[1.0], [2.0]]), Nx.tensor([1, 0]))

      mapped =
        dataset
        |> Dataset.map_inputs(&Nx.multiply(&1, 2.0))
        |> Dataset.map_targets(&Nx.add(&1, 1))

      assert Nx.to_list(mapped.inputs) == [[2.0], [4.0]]
      assert Nx.to_list(mapped.targets) == [2, 1]
    end
  end

  describe "shuffling and splitting" do
    test "shuffle is reproducible with the same seed" do
      dataset = Dataset.new(Nx.iota({10, 1}), Nx.iota({10}))

      assert Nx.to_list(Dataset.shuffle(dataset, seed: 123).targets) ==
               Nx.to_list(Dataset.shuffle(dataset, seed: 123).targets)

      assert Nx.to_list(Dataset.shuffle(dataset, seed: 1).targets) !=
               Nx.to_list(Dataset.shuffle(dataset, seed: 2).targets)
    end

    test "split produces requested proportions without dropping or duplicating samples" do
      dataset = Dataset.new(Nx.iota({10, 1}), Nx.iota({10}))

      %{train: train, validation: validation, test: test} =
        Dataset.split(dataset, val_split: 0.2, test_split: 0.2, seed: 42)

      assert Dataset.num_samples(train) == 6
      assert Dataset.num_samples(validation) == 2
      assert Dataset.num_samples(test) == 2

      all =
        Nx.to_list(train.targets) ++ Nx.to_list(validation.targets) ++ Nx.to_list(test.targets)

      assert Enum.sort(all) == Enum.to_list(0..9)
    end

    test "split is reproducible with the same seed" do
      dataset = Dataset.new(Nx.iota({8, 1}), Nx.iota({8}))

      first = Dataset.split(dataset, val_split: 0.25, seed: 7)
      second = Dataset.split(dataset, val_split: 0.25, seed: 7)

      assert Nx.to_list(first.train.targets) == Nx.to_list(second.train.targets)
      assert Nx.to_list(first.validation.targets) == Nx.to_list(second.validation.targets)
    end

    test "split without shuffle preserves order and returns nil for empty splits" do
      dataset = Dataset.new(Nx.iota({5, 1}), Nx.iota({5}))
      split = Dataset.split(dataset, val_split: 0.2, shuffle: false)

      assert Nx.to_list(split.train.targets) == [0, 1, 2, 3]
      assert Nx.to_list(split.validation.targets) == [4]
      assert split.test == nil
    end

    test "split rejects invalid fractions" do
      dataset = Dataset.new(Nx.iota({4, 1}), Nx.iota({4}))

      assert_raise ArgumentError, fn -> Dataset.split(dataset, val_split: 1.5) end

      assert_raise ArgumentError, fn ->
        Dataset.split(dataset, val_split: 0.6, test_split: 0.6)
      end
    end
  end

  describe "batch/2" do
    test "yields expected batch sizes without dropping the last batch" do
      dataset = Dataset.new(Nx.iota({10, 1}), Nx.iota({10}))

      sizes =
        dataset
        |> Dataset.batch(batch_size: 4)
        |> Enum.map(fn {inputs, targets} ->
          assert Nx.axis_size(inputs, 0) == Nx.axis_size(targets, 0)
          Nx.axis_size(inputs, 0)
        end)

      assert sizes == [4, 4, 2]
    end

    test "drops the last incomplete batch when requested" do
      dataset = Dataset.new(Nx.iota({10, 1}), Nx.iota({10}))

      sizes =
        dataset
        |> Dataset.batch(batch_size: 4, drop_last: true)
        |> Enum.map(fn {inputs, _} -> Nx.axis_size(inputs, 0) end)

      assert sizes == [4, 4]
    end

    test "shuffled batches are reproducible with a seed" do
      dataset = Dataset.new(Nx.iota({6, 1}), Nx.iota({6}))

      targets =
        dataset
        |> Dataset.batch(batch_size: 2, shuffle: true, seed: 99)
        |> Enum.flat_map(fn {_inputs, batch_targets} -> Nx.to_list(batch_targets) end)

      assert targets ==
               dataset
               |> Dataset.batch(batch_size: 2, shuffle: true, seed: 99)
               |> Enum.flat_map(fn {_inputs, batch_targets} -> Nx.to_list(batch_targets) end)
    end

    test "rejects non-positive batch sizes" do
      dataset = Dataset.new(Nx.iota({4, 1}), Nx.iota({4}))
      assert_raise ArgumentError, fn -> Dataset.batch(dataset, batch_size: 0) end
    end
  end

  describe "normalization" do
    test "standard normalization fits on inputs and reuses stats on validation data" do
      train = Dataset.new(Nx.tensor([[0.0], [2.0], [4.0]]), Nx.tensor([0, 0, 0]))
      validation = Dataset.new(Nx.tensor([[4.0], [8.0]]), Nx.tensor([0, 0]))

      {normalized_train, stats} = Dataset.normalize(train, method: :standard)
      assert stats.method == :standard

      normalized_validation = Dataset.normalize_with_stats(validation, stats)
      expected = Dataset.normalize_with_stats(validation.inputs, stats)

      assert Nx.to_list(normalized_validation.inputs) == Nx.to_list(expected)
      assert Nx.mean(normalized_train.inputs) |> Nx.to_number() |> Float.round(5) == 0.0

      refute Nx.to_list(normalized_validation.inputs) ==
               Nx.to_list(
                 Dataset.normalize(validation, method: :standard)
                 |> elem(0)
                 |> Map.fetch!(:inputs)
               )
    end

    test "minmax normalization scales inputs to [0, 1]" do
      dataset = Dataset.new(Nx.tensor([[0.0], [5.0], [10.0]]), Nx.tensor([0, 0, 0]))
      {normalized, stats} = Dataset.normalize(dataset, method: :minmax)

      assert stats.method == :minmax
      assert Nx.to_list(normalized.inputs) == [[0.0], [0.5], [1.0]]
    end

    test "l2 normalization scales rows to unit norm" do
      dataset = Dataset.new(Nx.tensor([[3.0, 4.0], [6.0, 8.0]]), Nx.tensor([0, 1]))
      {normalized, stats} = Dataset.normalize(dataset, method: :l2)

      assert stats.method == :l2

      norms =
        Nx.to_list(Nx.sqrt(Nx.sum(Nx.multiply(normalized.inputs, normalized.inputs), axes: [-1])))

      assert Enum.all?(norms, &(abs(&1 - 1.0) < 1.0e-5))
    end

    test "handles zero variance without producing NaN" do
      dataset = Dataset.new(Nx.tensor([[3.0], [3.0]]), Nx.tensor([0, 1]))
      {normalized, _stats} = Dataset.normalize(dataset, method: :standard)

      assert Nx.to_list(normalized.inputs) == [[0.0], [0.0]]
    end
  end

  describe "one_hot/2" do
    test "encodes integer labels with three classes" do
      encoded = Dataset.one_hot(Nx.tensor([0, 2, 1]), 3)

      assert Nx.shape(encoded) == {3, 3}
      assert Nx.to_list(encoded) == [[1.0, 0.0, 0.0], [0.0, 0.0, 1.0], [0.0, 1.0, 0.0]]
    end

    test "encodes dataset targets and infers num_classes when omitted" do
      dataset = Dataset.new(Nx.tensor([[1.0], [2.0]]), Nx.tensor([1, 2]))
      encoded = Dataset.one_hot(dataset, num_classes: 3)

      assert Nx.shape(encoded.targets) == {2, 3}
      assert Nx.to_list(encoded.targets) == [[0.0, 1.0, 0.0], [0.0, 0.0, 1.0]]

      inferred = Dataset.one_hot(Nx.tensor([0, 1]), num_classes: 2)
      assert Nx.shape(inferred) == {2, 2}
    end
  end
end
