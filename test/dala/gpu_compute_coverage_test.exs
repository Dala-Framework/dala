defmodule Dala.GpuComputeCoverageTest do
  use ExUnit.Case, async: true

  alias Dala.Gpu.Compute
  alias Dala.Gpu.Compute.Buffer
  alias Dala.Gpu.Compute.Kernel
  alias Dala.Gpu.Compute.Pipeline

  test "compute device/runtime helpers return safe fallbacks" do
    info = Compute.device_info()
    assert info == Compute.device_info()
    assert Map.has_key?(info, :backend)

    assert match?({:ok, _}, Compute.runtime_info()) or match?({:error, _}, Compute.runtime_info())

    assert match?({:ok, _}, Compute.select_runtime(:cpu)) or
             match?({:error, _}, Compute.select_runtime(:cpu))

    version = Compute.version()
    assert byte_size(version) > 0

    assert Compute.gpu?() == Map.get(info, :gpu, false)
    assert Compute.device_count() >= 0
    kernels = Compute.kernels()
    assert Enum.all?(kernels, &is_binary/1)
    dtypes = Compute.supported_dtypes()
    assert Enum.all?(dtypes, &is_atom/1)
    assert Compute.available?() == (Code.ensure_loaded?(ExCubecl) and ExCubecl.available?())
  end

  test "buffer struct helpers" do
    buf = %Buffer{ref: make_ref(), shape: {2, 3}, dtype: :f32, size_bytes: 24}
    assert Buffer.valid?(buf)
    refute Buffer.valid?(%Buffer{ref: nil, shape: {1}, dtype: :f32, size_bytes: 4})
    assert Buffer.num_elements(buf) == 6
  end

  test "pipeline pure operations" do
    p = Pipeline.new()
    assert Pipeline.stage_count(p) == 0
    assert Pipeline.stages(p) == []

    p2 =
      p
      |> Pipeline.add(%{
        op: :run_kernel,
        kernel: :blur,
        inputs: [make_ref()],
        output: make_ref(),
        params: %{radius: 2}
      })
      |> Pipeline.add(%{op: :run_kernel, kernel: :sharpen, inputs: [], output: nil, params: %{}})

    assert Pipeline.stage_count(p2) == 2
    stages = Pipeline.stages(p2)
    assert Enum.at(stages, 0).kernel == :blur
    assert Enum.at(stages, 1).op == :run_kernel
  end

  test "compute free helpers are safe" do
    assert :ok == Compute.free_many([])
    assert :ok == Compute.free_many([%Buffer{ref: nil, shape: {1}, dtype: :f32, size_bytes: 0}])
  end

  test "gpu facade delegates safely" do
    assert :ok == Dala.Gpu.compute_free_many([])

    case Dala.Gpu.create_surface(1, 1) do
      {:ok, pid} ->
        assert is_pid(pid)
        assert :ok == Dala.Gpu.destroy_surface(pid)

      {:error, _reason} ->
        :ok
    end
  end

  test "kernel registry" do
    assert :ok == Kernel.init_registry()
    assert :ok == Kernel.clear_registry()
    assert :ok == Kernel.register(:my_kernel, "fn() {}", inputs: 2, params: [:x])
    assert {:ok, spec} = Kernel.lookup(:my_kernel)
    assert spec.name == :my_kernel
    assert spec.inputs == 2
    assert :my_kernel in Kernel.list()
    assert :error == Kernel.lookup(:missing)
    assert :ok == Kernel.clear_registry()
  end
end
