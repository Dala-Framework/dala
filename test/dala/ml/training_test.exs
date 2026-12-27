defmodule Dala.ML.Training.Test do
  @moduledoc """
  Tests for Dala.ML.Training — fine-tuning, evaluation, unified training, and checkpoints.
  """

  use ExUnit.Case, async: false

  alias Dala.ML.Dataset
  alias Dala.ML.Training

  defp tiny_softmax_model do
    Axon.input("input", shape: {nil, 2})
    |> Axon.dense(2, activation: :softmax)
  end

  defp tiny_logits_model do
    Axon.input("input", shape: {nil, 2})
    |> Axon.dense(2)
  end

  defp init_params(model, input_shape \\ {2, 2}) do
    {init_fn, _predict_fn} = Axon.build(model)
    init_fn.(Nx.template(input_shape, :f32), %{})
  end

  defp classification_data do
    inputs = Nx.tensor([[1.0, 2.0], [3.0, 4.0], [2.0, 1.0], [4.0, 3.0]])
    one_hot = Nx.tensor([[1.0, 0.0], [0.0, 1.0], [1.0, 0.0], [0.0, 1.0]])
    labels = Nx.tensor([0, 1, 0, 1])
    {inputs, one_hot, labels}
  end

  defp tmp_path(suffix) do
    Path.join(
      System.tmp_dir!(),
      "test_#{suffix}_#{:erlang.unique_integer([:positive])}.bin"
    )
  end

  describe "save_params/2 and load_params/1" do
    test "save and load round-trip preserves params" do
      params = %{weight: Nx.tensor([1.0, 2.0, 3.0]), bias: Nx.tensor([0.5])}
      path = tmp_path("params")

      assert Training.save_params(params, path) == :ok
      assert File.exists?(path)

      {:ok, loaded} = Training.load_params(path)
      assert %{weight: _weight} = loaded

      File.rm(path)
    end

    test "load_params returns error for non-existent file" do
      result = Training.load_params("/non/existent/params.bin")
      assert match?({:error, _}, result)
    end

    test "save_params writes a file" do
      params = %{test: Nx.tensor([1.0])}
      path = tmp_path("save")

      Training.save_params(params, path)
      assert File.exists?(path)
      assert File.stat!(path).size > 0

      File.rm(path)
    end
  end

  describe "fine_tune/4" do
    test "trains and invokes progress callback once per epoch with (epoch, loss)" do
      model = tiny_softmax_model()
      params = init_params(model)
      {inputs, one_hot, _labels} = classification_data()
      parent = self()

      result =
        Training.fine_tune(
          model,
          params,
          {inputs, one_hot},
          epochs: 2,
          batch_size: 4,
          learning_rate: 0.01,
          progress: fn epoch, loss -> send(parent, {:progress, epoch, loss}) end
        )

      assert {:ok, _} = result
      assert_receive {:progress, 1, loss1}
      assert_receive {:progress, 2, loss2}
      assert is_number(loss1)
      assert is_number(loss2)
    end

    test "accepts a dataset value" do
      model = tiny_softmax_model()
      params = init_params(model)
      {inputs, one_hot, _labels} = classification_data()
      dataset = Dataset.new(inputs, one_hot)

      result =
        Training.fine_tune(model, params, dataset, epochs: 1, batch_size: 4)

      assert {:ok, _} = result
    end

    test "returns error tuple instead of raising on training failure" do
      model = tiny_softmax_model()
      params = init_params(model)
      inputs = Nx.tensor([[1.0, 2.0, 3.0], [3.0, 4.0, 5.0]])
      labels = Nx.tensor([[1.0, 0.0], [0.0, 1.0]])

      result = Training.fine_tune(model, params, {inputs, labels}, epochs: 1)
      assert {:error, _reason} = result
    end

    test "accepts custom optimizer option" do
      model = tiny_softmax_model()
      params = init_params(model)
      {inputs, one_hot, _labels} = classification_data()

      result =
        Training.fine_tune(
          model,
          params,
          {inputs, one_hot},
          epochs: 1,
          optimizer: Polaris.Optimizers.sgd(learning_rate: 0.01)
        )

      assert {:ok, _} = result
    end
  end

  describe "evaluate/4" do
    test "returns accuracy by default" do
      model = tiny_softmax_model()
      params = init_params(model)
      {inputs, one_hot, _labels} = classification_data()

      result = Training.evaluate(model, params, {inputs, one_hot})
      assert {:ok, metrics} = result
      assert Map.has_key?(metrics, :accuracy)
      assert is_number(metrics.accuracy)
    end

    test "returns only requested metrics with scalar values" do
      model = tiny_softmax_model()
      params = init_params(model)
      {inputs, one_hot, _labels} = classification_data()

      result =
        Training.evaluate(model, params, {inputs, one_hot},
          metrics: [:accuracy, :mean_absolute_error]
        )

      assert {:ok, metrics} = result
      assert Map.keys(metrics) |> Enum.sort() == [:accuracy, :mean_absolute_error]
      assert is_number(metrics.accuracy)
      assert is_number(metrics.mean_absolute_error)
    end

    test "accepts a dataset value" do
      model = tiny_softmax_model()
      params = init_params(model)
      {inputs, one_hot, _labels} = classification_data()
      dataset = Dataset.new(inputs, one_hot)

      assert {:ok, %{accuracy: accuracy}} = Training.evaluate(model, params, dataset)
      assert is_number(accuracy)
    end

    test "returns error tuple on failure" do
      {inputs, one_hot, _labels} = classification_data()

      assert {:error, _reason} = Training.evaluate(:not_a_model, %{}, {inputs, one_hot})
    end

    test "dispatches ExBurn model evaluation when available" do
      if Code.ensure_loaded?(ExBurn) and Dala.ML.Burn.available?() do
        graph = tiny_logits_model()
        compiled = Dala.ML.Burn.compile(graph, device: :cpu, loss: :cross_entropy)
        {inputs, _one_hot, labels} = classification_data()

        assert {:ok, %{accuracy: accuracy}} =
                 Training.evaluate(compiled, nil, {inputs, labels}, metrics: [:accuracy])

        assert is_number(accuracy)
      else
        :ok
      end
    end
  end

  describe "train/3" do
    test "trains an Axon graph and returns normalized result with 1-based history" do
      model = tiny_logits_model()
      {inputs, _one_hot, labels} = classification_data()
      dataset = Dataset.new(inputs, labels, %{task: :classification})
      parent = self()

      result =
        Training.train(model, dataset,
          epochs: 2,
          batch_size: 4,
          task: :classification,
          progress: fn epoch, metrics -> send(parent, {:train_progress, epoch, metrics}) end
        )

      assert {:ok,
              %{
                backend: :axon,
                model: {^model, trained_state},
                history: history,
                metrics: metrics
              }} =
               result

      assert is_struct(trained_state, Axon.ModelState)
      assert length(history) == 2
      assert Enum.map(history, & &1.epoch) == [1, 2]
      assert Enum.all?(history, &is_number(&1.loss))
      assert is_number(metrics.loss)
      refute Map.has_key?(metrics, :epoch)

      assert_receive {:train_progress, 1, progress_metrics}
      assert_receive {:train_progress, 2, _}
      assert is_number(progress_metrics.loss)
    end

    test "accepts {graph, params} tuple and preserves trained parameters" do
      model = tiny_logits_model()
      params = init_params(model)
      {inputs, _one_hot, labels} = classification_data()

      result =
        Training.train({model, params}, {inputs, labels},
          epochs: 1,
          batch_size: 4,
          task: :classification
        )

      assert {:ok, %{backend: :axon, model: {^model, trained_state}}} = result
      assert is_struct(trained_state, Axon.ModelState)
    end

    test "accepts an Axon.ModelState with a :graph option" do
      model = tiny_logits_model()
      params = init_params(model)
      {inputs, _one_hot, labels} = classification_data()

      result =
        Training.train(params, {inputs, labels},
          graph: model,
          epochs: 1,
          batch_size: 4,
          task: :classification
        )

      assert {:ok, %{backend: :axon}} = result

      assert {:error, reason} = Training.train(params, {inputs, labels})
      assert reason =~ "requires an Axon graph"
    end

    test "includes validation loss in progress metrics when validation data is supplied" do
      model = tiny_logits_model()
      {inputs, _one_hot, labels} = classification_data()
      parent = self()

      result =
        Training.train(model, {inputs, labels},
          epochs: 1,
          batch_size: 4,
          task: :classification,
          validation_data: {inputs, labels},
          progress: fn epoch, metrics -> send(parent, {:val_progress, epoch, metrics}) end
        )

      assert {:ok, _result} = result
      assert_receive {:val_progress, 1, metrics}
      assert is_number(metrics.loss)
      assert is_number(metrics.val_loss)
    end

    test "returns error for unsupported model types" do
      {inputs, one_hot, _labels} = classification_data()

      assert {:error, reason} = Training.train(:not_a_model, {inputs, one_hot})
      assert reason =~ "Unsupported model type"
    end

    test "returns error instead of raising when training fails" do
      model = tiny_logits_model()
      {inputs, _one_hot, labels} = classification_data()

      assert {:error, _reason} =
               Training.train(model, {inputs, labels}, epochs: 1, loss: :not_a_real_loss)
    end

    test "dispatches ExBurn model training when available" do
      if Code.ensure_loaded?(ExBurn) and Dala.ML.Burn.available?() do
        graph = Axon.input("input", shape: {nil, 2}) |> Axon.dense(1)
        compiled = Dala.ML.Burn.compile(graph, device: :cpu, loss: :mse)
        inputs = Nx.tensor([[1.0, 2.0], [3.0, 4.0], [2.0, 1.0], [4.0, 3.0]])
        targets = Nx.tensor([[1.0], [2.0], [1.5], [3.0]])
        parent = self()

        result =
          Training.train(compiled, {inputs, targets},
            epochs: 1,
            batch_size: 4,
            task: :regression,
            verbose: false,
            progress: fn epoch, metrics -> send(parent, {:exburn_progress, epoch, metrics}) end
          )

        assert {:ok, %{backend: :exburn, model: %ExBurn.Model{}, history: [entry]}} = result
        assert entry.epoch == 1
        assert is_number(entry.loss)
        assert_receive {:exburn_progress, 1, _metrics}
      else
        :ok
      end
    end
  end

  describe "checkpoints" do
    test "save_checkpoint/3 and load_checkpoint/1 round-trip model and metadata" do
      model = {tiny_logits_model(), %{weight: Nx.tensor([1.0, 2.0])}}
      metadata = %{epoch: 3, metrics: %{loss: 0.25}, backend: :axon}
      path = tmp_path("checkpoint")

      assert Training.save_checkpoint(path, model, metadata) == :ok
      assert {:ok, checkpoint} = Training.load_checkpoint(path)

      assert checkpoint.version == 1
      assert checkpoint.backend == :axon
      assert checkpoint.metadata == metadata
      assert checkpoint.model == model

      File.rm(path)
    end

    test "load_checkpoint/1 returns error for missing file" do
      assert {:error, reason} = Training.load_checkpoint("/non/existent/checkpoint.bin")
      assert reason =~ "enoent"
    end

    test "load_checkpoint/1 returns error for corrupt checkpoint data" do
      path = tmp_path("corrupt_checkpoint")
      File.write!(path, "not a valid erlang term")

      assert {:error, reason} = Training.load_checkpoint(path)
      assert reason =~ "Invalid checkpoint"

      File.rm(path)
    end

    test "load_checkpoint/1 rejects unsupported checkpoint versions" do
      path = tmp_path("unsupported_checkpoint")
      payload = %{version: 99, backend: :axon, model: %{}, metadata: %{}}
      File.write!(path, :erlang.term_to_binary(payload))

      assert {:error, reason} = Training.load_checkpoint(path)
      assert reason =~ "Unsupported checkpoint version"

      File.rm(path)
    end
  end
end
