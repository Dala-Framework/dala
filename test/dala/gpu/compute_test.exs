defmodule Dala.Gpu.ComputeTest do
  use ExUnit.Case, async: false

  alias Dala.Gpu.Compute
  alias Dala.Gpu.Compute.Buffer

  setup_all do
    if Code.ensure_loaded?(ExCubecl) and ExCubecl.available?() do
      :ok
    else
      {:ok, skip: true}
    end
  end

  test "availability and device/runtime info", ctx do
    if ctx[:skip], do: :ok

    assert Compute.available?()
    assert map_size(Compute.device_info()) > 0
    assert is_integer(Compute.device_count())
    assert {:ok, info} = Compute.runtime_info()
    assert map_size(info) > 0
  end

  test "select_runtime accepts cpu", ctx do
    if ctx[:skip], do: :ok
    assert {:ok, runtime} = Compute.select_runtime(:cpu)
    assert runtime in ["cpu", :cpu]
  end

  test "buffer helpers create/read/shape/dtype/size", ctx do
    if ctx[:skip], do: :ok

    buf = Compute.buffer([1.0, 2.0, 3.0], {3}, :f32)
    assert %Buffer{shape: {3}, dtype: :f32} = buf
    assert Compute.shape(buf) == {3}
    assert Compute.dtype(buf) == :f32
    assert Compute.size(buf) == 12

    bin = Compute.read(buf)
    assert byte_size(bin) == 12

    assert length(Compute.read_list(buf)) == 12
  end

  test "buffer_zeros and buffer_from_binary", ctx do
    if ctx[:skip], do: :ok

    zeros = Compute.buffer_zeros({2, 2}, :f32)
    assert Compute.shape(zeros) == {2, 2}
    assert Compute.size(zeros) == 16

    bin_buf = Compute.buffer_from_binary(<<1, 2, 3, 4>>, {4}, :u8)
    assert Compute.shape(bin_buf) == {4}
    assert Compute.dtype(bin_buf) == :u8
    assert Compute.read(bin_buf) == <<1, 2, 3, 4>>
  end

  test "pipeline create/add/run no-op empty pipeline is safe", ctx do
    if ctx[:skip], do: :ok
    p = Compute.pipeline()
    assert %Compute.Pipeline{} = p
    assert :ok = Compute.pipeline_run(p)
  end
end
