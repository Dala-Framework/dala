defmodule Dala.ML.BurnWrappersTest do
  use ExUnit.Case, async: false

  alias Dala.ML.Burn

  test "availability/version helpers do not crash" do
    assert Burn.available?() in [true, false]
    assert byte_size(Burn.version()) > 0
    assert Burn.gpu?() in [true, false]
    assert Burn.default_device() in [:cpu, :gpu]
  end

  test "device helpers return expected shapes when burn is available" do
    if Burn.available?() do
      assert byte_size(Burn.device_name()) > 0
      info = Burn.device_info()
      assert map_size(info) > 0
      assert Burn.cuda_available?() in [true, false]
      assert Enum.all?(Burn.available_backends(), &is_atom/1)
    else
      assert Burn.available_backends() == []
    end
  end

  test "tensor bridge helpers work when ExBurn tensor API is available" do
    if Burn.available?() and Code.ensure_loaded?(ExBurn.Tensor) do
      t = Burn.zeros([2, 2], :f32)
      assert Burn.tensor_shape(t) == [2, 2]
      assert Burn.tensor_type(t) == :f32
      assert Burn.tensor_numel(t) == 4
      assert Burn.tensor_rank(t) == 2
      assert :ok = Burn.free(t)
    else
      :ok
    end
  end

  test "compile/2 accepts Axon graphs and ModelState when ExBurn is available" do
    if Burn.available?() and Code.ensure_loaded?(Axon) do
      graph = Axon.input("input", shape: {nil, 2}) |> Axon.dense(1)

      compiled = Burn.compile(graph, device: :cpu)
      assert is_struct(compiled, ExBurn.Model)

      {init_fn, _predict_fn} = Axon.build(graph)
      model_state = init_fn.(Nx.template({1, 2}, :f32), %{})
      compiled_state = Burn.compile(model_state, device: :cpu)
      assert is_struct(compiled_state, ExBurn.Model)
    else
      :ok
    end
  end

  test "training callback wrappers return functions" do
    assert is_function(Burn.Training.logging_callback(), 1)
    assert is_function(Burn.Training.early_stopping_callback(2, 1.0e-4), 1)
    assert is_function(Burn.Training.screen_callback(self()), 1)

    {cb, agent} = Burn.Training.agent_history_callback()
    assert is_function(cb, 1)
    assert is_pid(agent)
    Agent.stop(agent)
  end

  test "serving builder returns struct" do
    if Burn.available?() and Code.ensure_loaded?(ExBurn.Serving) and
         Code.ensure_loaded?(ExBurn.Model) do
      model = Burn.new_model()
      serving = Burn.Serving.new(model, batch_size: 2, batch_timeout: 10)
      assert is_struct(serving, ExBurn.Serving)
      status = Burn.Serving.status(serving)
      assert map_size(status) > 0
    else
      :ok
    end
  end

  test "serving builder supports mobile defaults with explicit override precedence" do
    if Burn.available?() and Code.ensure_loaded?(ExBurn.Serving) and
         Code.ensure_loaded?(ExBurn.Model) do
      model = Burn.new_model()

      mobile = Burn.Serving.new(model, mobile: true)
      assert is_struct(mobile, ExBurn.Serving)
      mobile_status = Burn.Serving.status(mobile)
      assert mobile_status.batch_size == 8
      assert mobile_status.batch_timeout == 50
      assert mobile_status.partitions == 1
      assert mobile_status.padding == false

      overridden = Burn.Serving.new(model, mobile: true, batch_size: 4, batch_timeout: 10)
      overridden_status = Burn.Serving.status(overridden)
      assert overridden_status.batch_size == 4
      assert overridden_status.batch_timeout == 10
      assert overridden_status.partitions == 1
      assert overridden_status.padding == false

      default = Burn.Serving.new(model, batch_size: 2, batch_timeout: 10)
      default_status = Burn.Serving.status(default)
      assert default_status.batch_size == 2
      assert default_status.batch_timeout == 10

      # build/2 also accepts mobile defaults (pass-through to ExBurn.Serving)
      built = Burn.Serving.build(model, mobile: true, batch_size: 4)
      assert %Nx.Serving{} = built
    else
      :ok
    end
  end

  test "nif helper wrappers are safe when ExBurn.NifHelper is unavailable" do
    if Code.ensure_loaded?(ExBurn.NifHelper) do
      assert Burn.nif_helper_gpu_available?() in [true, false]
      assert byte_size(Burn.nif_helper_device_name()) > 0
    else
      assert Burn.nif_helper_gpu_available?() == false
      assert Burn.nif_helper_device_name() == "unavailable"
    end
  end
end
