defmodule Dala.Gpu.Compute.BufferTest do
  use ExUnit.Case, async: false

  alias Dala.Gpu.Compute.Buffer

  setup_all do
    if Code.ensure_loaded?(ExCubecl) and ExCubecl.available?() do
      :ok
    else
      {:ok, skip: true}
    end
  end

  test "new/3 creates buffer with shape/dtype/size metadata", ctx do
    if ctx[:skip], do: :ok
    buf = Buffer.new([1.0, 2.0, 3.0, 4.0], {2, 2}, :f32)

    assert %Buffer{shape: {2, 2}, dtype: :f32} = buf
    assert Buffer.valid?(buf)
    assert Buffer.num_elements(buf) == 4
    assert buf.size_bytes == 16
  end

  test "zeros/2 creates zero-filled buffer", ctx do
    if ctx[:skip], do: :ok
    buf = Buffer.zeros({2, 3}, :f32)

    assert buf.shape == {2, 3}
    assert Buffer.num_elements(buf) == 6
    assert Buffer.valid?(buf)
  end

  test "from_binary/3 accepts binary payload", ctx do
    if ctx[:skip], do: :ok
    data = <<1, 2, 3, 4>>
    buf = Buffer.from_binary(data, {4}, :u8)

    assert buf.shape == {4}
    assert buf.dtype == :u8
    assert buf.size_bytes == 4
  end
end
