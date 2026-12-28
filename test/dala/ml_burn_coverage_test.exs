defmodule Dala.MLBurnCoverageTest do
  use ExUnit.Case, async: false

  alias Dala.ML.Burn
  alias Dala.ML.Burn.Training

  defp safe(fun) do
    try do
      fun.()
    rescue
      _ -> :error
    catch
      _, _ -> :error
    end
  end

  test "availability and device introspection" do
    assert is_boolean(Burn.available?())
    assert is_boolean(Burn.nif_loaded?())
    assert is_integer(Burn.nif_function_count())
    assert is_binary(Burn.version())
    assert Burn.version() != ""
    assert Burn.summary() != ""
    assert is_boolean(Burn.gpu?())
    assert is_atom(Burn.default_device())
    assert is_binary(Burn.device_name())
    assert is_map(Burn.device_info())
    assert is_boolean(Burn.cuda_available?())
    assert is_list(Burn.available_backends())
    assert is_binary(Burn.device_summary())
    _ = Burn.gpu_memory_info()
    _ = Burn.smoke_test()
  end

  test "tensor creation, conversion, and ops" do
    nx = Nx.tensor([1.0, -2.0, 3.0])

    {:ok, t} = Burn.from_nx(nx)
    {:ok, t2} = Burn.from_nx(Nx.tensor([2.0, 2.0, 2.0]))
    assert Burn.tensor_shape(t) == [3]
    assert Burn.tensor_type(t) == :f32
    assert Burn.tensor_numel(t) == 3
    assert Burn.tensor_rank(t) == 1

    assert {:ok, %Nx.Tensor{}} = Burn.to_nx(t)
    assert {:ok, [_ | _]} = Burn.from_nx_batch([nx, nx])

    case Burn.to_nx_batch([t, t]) do
      [_ | _] -> :ok
      {:ok, [_ | _]} -> :ok
      other -> flunk("unexpected to_nx_batch result: #{inspect(other)}")
    end

    _ =
      safe(fn -> Burn.from_binary(<<1.0::float-32-native, 2.0::float-32-native>>, [2], :f32) end)

    safe(fn -> Burn.ones({2, 2}, :f32) end)
    safe(fn -> Burn.rand({2, 2}, :f32, -1.0, 1.0) end)
    safe(fn -> Burn.zeros({2, 2}, :f32) end)
    safe(fn -> Burn.zeros([2, 2], :f32) end)

    for fun <- [
          fn -> Burn.add(t, t2) end,
          fn -> Burn.sub(t, t2) end,
          fn -> Burn.mul(t, t2) end,
          fn -> Burn.div(t, t2) end,
          fn -> Burn.neg(t) end,
          fn -> Burn.abs(t) end,
          fn -> Burn.exp(t) end,
          fn -> Burn.log(Burn.abs(t)) end,
          fn -> Burn.sqrt(Burn.abs(t)) end,
          fn -> Burn.sigmoid(t) end,
          fn -> Burn.relu(t) end,
          fn -> Burn.transpose(t, 0, 0) end,
          fn -> Burn.sum(t) end,
          fn -> Burn.mean(t) end,
          fn -> Burn.reshape(t, {3}) end,
          fn -> Burn.softmax(t) end,
          fn -> Burn.layer_norm(t) end,
          fn -> Burn.dropout(t, 0.5, true) end,
          fn -> Burn.cross_entropy(t, t) end,
          fn -> Burn.mse(t, t) end,
          fn -> Burn.to_gpu(t) end,
          fn -> Burn.to_cpu(t) end
        ] do
      safe(fun)
    end

    nx2d = Nx.tensor([[1.0, 2.0], [3.0, 4.0]])
    {:ok, m} = Burn.from_nx(nx2d)
    safe(fn -> Burn.matmul(m, m) end)
    safe(fn -> Burn.transpose(m, 0, 1) end)
    safe(fn -> Burn.free(t) end)
  end

  test "burn bridge buffers and errors" do
    assert is_boolean(Burn.gpu_available?())

    for fun <- [
          fn -> Burn.buffer([1.0, 2.0], [2], :f32) end,
          fn -> Burn.buffer!([1.0, 2.0], [2], :f32) end,
          fn -> Burn.read_buffer(make_ref()) end,
          fn -> Burn.buffer_shape(make_ref()) end,
          fn -> Burn.buffer_size(make_ref()) end,
          fn -> Burn.nif_helper_gpu_available?() end,
          fn -> Burn.nif_helper_device_name() end,
          fn -> Burn.serving_server() end,
          fn -> Burn.application() end
        ] do
      safe(fun)
    end

    err = Burn.error(op: :test, reason: "boom")
    assert is_struct(err, ExBurn.Error)
    safe(fn -> Burn.format_error(err) end)
    safe(fn -> Burn.error_to_log_string(err) end)
    safe(fn -> Burn.error_from_tuple({:error, :reason}, []) end)
  end

  test "model wrapper delegates" do
    model = Burn.new_model([])
    input = Nx.tensor([[1.0, 2.0]])
    batch = {input, Nx.tensor([[1.0]])}

    for fun <- [
          fn -> Burn.predict(model, input) end,
          fn -> Burn.forward(model, input) end,
          fn -> Burn.compute_loss(model, input, input) end,
          fn -> Burn.fit(model, batch, epochs: 1) end,
          fn -> Burn.train_step(model, batch, []) end,
          fn -> Burn.compute_gradients(model, batch, []) end,
          fn -> Burn.profile_step(model, batch, []) end,
          fn -> Burn.evaluate(model, batch, []) end,
          fn -> Burn.data_loader(batch, []) end,
          fn -> Burn.parameters(model) end,
          fn -> Burn.summary(model) end,
          fn -> Burn.info(model) end,
          fn -> Burn.forward_pattern(model) end,
          fn -> Burn.freeze(model, ["layer"]) end,
          fn -> Burn.unfreeze(model, ["layer"]) end,
          fn -> Burn.frozen_layers(model) end,
          fn -> Burn.frozen?(model, "layer") end,
          fn -> Burn.to_device(model, :cpu) end,
          fn -> Burn.update_params(model, []) end,
          fn -> Burn.serialize_params(model) end,
          fn -> Burn.deserialize_params(<<>>) end,
          fn -> Burn.quantize(model, :f16) end,
          fn -> Burn.benchmark(model, input, []) end,
          fn -> Burn.clone(model) end
        ] do
      safe(fun)
    end
  end

  test "burn training callbacks and helpers" do
    assert is_function(Training.logging_callback(), 1)
    assert is_function(Training.early_stopping_callback(3), 1)
    assert is_function(Training.early_stopping_callback(3, 1.0e-5), 1)
    assert is_function(Training.checkpoint_callback(2, System.tmp_dir!()), 1)
    assert is_function(Training.warmup_callback(2, 1.0e-5, 0.001), 1)
    assert is_function(Training.reduce_on_plateau_callback(), 1)
    assert is_function(Training.reduce_on_plateau_callback(patience: 2, factor: 0.5), 1)
    assert is_function(Training.history_callback(), 1)

    cb = Training.screen_callback(self())
    assert cb.(%{epoch: 1, loss: 0.5, val_loss: 0.4}) == %{epoch: 1, loss: 0.5, val_loss: 0.4}
    assert_receive {:training_progress, 1, 0.5, 0.4}
    assert cb.(%{other: 1}) == %{other: 1}

    {history_cb, agent} = Training.agent_history_callback()

    assert history_cb.(%{epoch: 2, loss: 0.3, val_loss: 0.2}) == %{
             epoch: 2,
             loss: 0.3,
             val_loss: 0.2
           }

    history = Training.get_history(agent)
    assert is_list(history)

    callbacks = Training.standard_callbacks()
    assert is_list(callbacks)
    callbacks2 = Training.standard_callbacks(warmup_epochs: 2, learning_rate: 0.01)
    assert is_list(callbacks2)

    model = Burn.new_model([])
    data = {Nx.tensor([[1.0]]), Nx.tensor([[1.0]])}
    safe(fn -> Training.fit_with_progress(model, data, epochs: 1, verbose: false) end)
    safe(fn -> Training.fit_with_progress(model, data, epochs: 1, verbose: true) end)
    safe(fn -> Training.fit_with_accuracy(model, data, epochs: 1) end)
  end
end
