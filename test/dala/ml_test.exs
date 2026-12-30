defmodule Dala.ML.Test do
  @moduledoc """
  Tests for the unified Dala.ML API.
  """

  use ExUnit.Case, async: true

  describe "setup/0" do
    test "returns :ok" do
      assert Dala.ML.setup() == :ok
    end

    test "can be called multiple times safely" do
      assert Dala.ML.setup() == :ok
      assert Dala.ML.setup() == :ok
    end

    test "configures Nx backend" do
      Dala.ML.setup()
      assert Code.ensure_loaded?(Nx)
      # Backend should be set (either EMLX or BinaryBackend)
      backend = Nx.default_backend()
      assert is_tuple(backend) or is_atom(backend)
    end
  end

  describe "platform detection" do
    test "platform detectors are mutually consistent" do
      # If ios? is true, exactly one of device/simulator should be true (on iOS)
      # If ios? is false, both should be false
      if Dala.ML.ios?() do
        # On iOS, at least one should be true
        assert Dala.ML.ios_device?() or Dala.ML.ios_simulator?()
      else
        refute Dala.ML.ios_device?()
        refute Dala.ML.ios_simulator?()
      end
    end
  end

  describe "status/0" do
    test "returns map with required keys" do
      status = Dala.ML.status()

      assert %{
               platform: _,
               backend: _,
               emlx_available: _,
               coreml_available: _,
               onnx_available: _,
               libraries: _
             } = status
    end

    test "platform is a known atom" do
      status = Dala.ML.status()
      assert status.platform in [:ios_device, :ios_simulator, :android, :other]
    end

    test "backend is set" do
      status = Dala.ML.status()
      assert status.backend == {EMLX.Backend, device: :gpu} or status.backend == Nx.BinaryBackend
    end

    test "availability flags are boolean" do
      status = Dala.ML.status()
      assert status.emlx_available == true or status.emlx_available == false
      assert status.coreml_available == true or status.coreml_available == false
      assert status.onnx_available == true or status.onnx_available == false
    end

    test "libraries is a map with expected keys" do
      status = Dala.ML.status()
      libs = status.libraries
      assert %{nx: _, scholar: _, nx_signal: _, axon: _, emlx: _} = libs
    end

    test "nx library is always available" do
      status = Dala.ML.status()
      assert status.libraries.nx == true
    end
  end

  describe "available_backends/0" do
    test "always includes :nx" do
      backends = Dala.ML.available_backends()
      assert :nx in backends
    end

    test "contains only known backend atoms" do
      known = [:nx, :emlx, :coreml, :onnx, :gpu_compute, :burn]
      backends = Dala.ML.available_backends()
      assert Enum.all?(backends, &(&1 in known))
    end
  end

  describe "verify/0" do
    test "returns status map" do
      result = Dala.ML.verify()
      assert %{status: status} = result
      assert status in [:ok, :error]
    end

    test "on success, sum is 6.0" do
      result = Dala.ML.verify()

      if result.status == :ok do
        assert result.sum == 6.0
      end
    end

    test "includes backend info" do
      result = Dala.ML.verify()

      if result.status == :ok do
        assert Map.has_key?(result, :backend)
      end
    end
  end

  describe "benchmark/1" do
    test "returns benchmark results with default opts" do
      result = Dala.ML.benchmark()
      assert Map.has_key?(result, :time_ms)
      assert Map.has_key?(result, :backend)
      assert Map.has_key?(result, :gflops)
      assert Map.has_key?(result, :matrix_size)
      assert Map.has_key?(result, :iterations)
    end

    test "respects custom size and iterations" do
      result = Dala.ML.benchmark(size: 10, iterations: 2)
      assert result.matrix_size == 10
      assert result.iterations == 2
    end

    test "time_ms is a float" do
      result = Dala.ML.benchmark(size: 10, iterations: 2)
      assert is_float(result.time_ms)
    end

    test "gflops is a float" do
      result = Dala.ML.benchmark(size: 10, iterations: 2)
      assert is_float(result.gflops)
    end
  end

  describe "Dala.ML.Preprocess.normalize/2 edge cases" do
    test "minmax normalization handles constant tensor without NaN" do
      # A tensor where all values are the same
      tensor = Nx.broadcast(Nx.tensor(5.0, type: :f32), {3, 3})
      result = Dala.ML.Preprocess.normalize(tensor, :minmax)
      # Should not produce NaN or Inf
      flat = Nx.to_flat_list(result)

      Enum.each(flat, fn v ->
        refute is_float(v) and v != v, "NaN detected in minmax result"
      end)
    end

    test "standard normalization handles zero-variance tensor without NaN" do
      tensor = Nx.broadcast(Nx.tensor(3.0, type: :f32), {2, 2})
      result = Dala.ML.Preprocess.normalize(tensor, :standard)
      flat = Nx.to_flat_list(result)

      Enum.each(flat, fn v ->
        refute is_float(v) and v != v, "NaN detected in standard result"
      end)
    end

    test "minmax normalization scales to [0, 1] for varied tensor" do
      tensor = Nx.tensor([1.0, 2.0, 3.0, 4.0, 5.0], type: :f32)
      result = Dala.ML.Preprocess.normalize(tensor, :minmax)
      flat = Nx.to_flat_list(result)
      assert_in_delta Enum.min(flat), 0.0, 0.001
      assert_in_delta Enum.max(flat), 1.0, 0.001
    end

    test "imagenet normalization produces reasonable values" do
      tensor = Nx.broadcast(Nx.tensor(128.0, type: :f32), {224, 224, 3})
      result = Dala.ML.Preprocess.normalize(tensor, :imagenet)
      assert Nx.shape(result) == {224, 224, 3}
    end

    test "custom normalization with mean and std" do
      tensor = Nx.tensor([10.0, 20.0, 30.0], type: :f32)
      result = Dala.ML.Preprocess.normalize(tensor, {[0.0, 0.0, 0.0], [10.0, 10.0, 10.0]})
      flat = Nx.to_flat_list(result)
      assert_in_delta Enum.at(flat, 0), 1.0, 0.001
      assert_in_delta Enum.at(flat, 1), 2.0, 0.001
      assert_in_delta Enum.at(flat, 2), 3.0, 0.001
    end
  end

  describe "Dala.ML.Preprocess.to_batch/1" do
    test "adds batch dimension" do
      tensor = Nx.iota({3, 4}, type: :f32)
      batched = Dala.ML.Preprocess.to_batch(tensor)
      assert Nx.shape(batched) == {1, 3, 4}
    end

    test "works with 1D tensor" do
      tensor = Nx.iota({5}, type: :f32)
      batched = Dala.ML.Preprocess.to_batch(tensor)
      assert Nx.shape(batched) == {1, 5}
    end
  end

  describe "Dala.ML.Preprocess.to_f32_binary/1" do
    test "produces binary of correct size" do
      tensor = Nx.iota({10}, type: :f32)
      binary = Dala.ML.Preprocess.to_f32_binary(tensor)
      assert byte_size(binary) == 40
    end
  end

  describe "save/2, load/1, and info/1 delegates" do
    test "delegate model persistence and inspection to Dala.ML.Model" do
      path =
        Path.join(
          System.tmp_dir!(),
          "dala_ml_delegate_#{:erlang.unique_integer([:positive])}.dmlm"
        )

      model = %Dala.ML.Model{
        id: "delegate_model",
        kind: :trained,
        modality: :tabular,
        task: :classification,
        backend: :axon,
        classes: ["a", "b"],
        metadata: %{source: :delegate}
      }

      assert :ok = Dala.ML.save(model, path)
      assert {:ok, loaded} = Dala.ML.load(path)
      assert loaded == model
      assert {:ok, info} = Dala.ML.info(loaded)
      assert info.id == "delegate_model"
      assert info.modality == :tabular
      File.rm(path)
    end

    test "propagates model errors without raising" do
      assert {:error, _} = Dala.ML.info(:invalid)
      assert {:error, _} = Dala.ML.load("/tmp/does-not-exist-dala-model.dmlm")
      assert {:error, _} = Dala.ML.save(:invalid, "/tmp/unused.dmlm")
    end
  end

  describe "predict/2" do
    test "returns error for unsupported model type" do
      result = Dala.ML.predict(:unsupported, %{})
      assert match?({:error, "Unsupported model type: :unsupported"}, result)
    end

    test "supports Axon backend handles" do
      graph = Axon.input("input", shape: {nil, 2}) |> Axon.dense(1)
      {init_fn, _predict_fn} = Axon.build(graph)
      params = init_fn.(Nx.template({1, 2}, :f32), Axon.ModelState.empty())

      assert {:ok, handle} = Dala.ML.Model.from_axon({graph, params})
      assert {:ok, output} = Dala.ML.predict(handle, [[1.0, 2.0]])
      assert %Nx.Tensor{} = output
      assert Nx.shape(output) == {1, 1}
    end

    test "predict_batch preserves order and reports failing index" do
      graph = Axon.input("input", shape: {nil, 2}) |> Axon.dense(1)
      {init_fn, _predict_fn} = Axon.build(graph)
      params = init_fn.(Nx.template({1, 2}, :f32), Axon.ModelState.empty())
      assert {:ok, handle} = Dala.ML.Model.from_axon({graph, params})

      assert {:ok, outputs} = Dala.ML.predict_batch(handle, [[[1.0, 2.0]], [[2.0, 3.0]]])
      assert length(outputs) == 2
      assert Enum.all?(outputs, &match?(%Nx.Tensor{}, &1))

      assert {:error, reason} = Dala.ML.predict_batch(handle, [[[1.0, 2.0]], "bad"])
      assert reason =~ "index 1"
    end

    test "release is a no-op for pure BEAM handles and errors for invalid values" do
      graph = Axon.input("input", shape: {nil, 2}) |> Axon.dense(1)
      {init_fn, _predict_fn} = Axon.build(graph)
      params = init_fn.(Nx.template({1, 2}, :f32), Axon.ModelState.empty())
      assert {:ok, handle} = Dala.ML.Model.from_axon({graph, params})
      assert :ok = Dala.ML.release(handle)
      assert {:error, _} = Dala.ML.release(:nope)
    end

    test "returns error for string model on non-iOS" do
      result = Dala.ML.predict("not_a_real_model", %{"input" => 1.0})

      if not Dala.ML.ios?() do
        assert match?({:error, _}, result) or match?(:not_supported, result)
      end
    end

    test "returns error for integer model (ONNX) with invalid session" do
      result = Dala.ML.predict(999_999, <<1, 2, 3>>)
      assert match?({:error, _}, result) or match?(:not_supported, result)
    end
  end
end
