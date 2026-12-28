defmodule Dala.GpuSurfaceComputeCoverageTest do
  use ExUnit.Case, async: false

  alias Dala.Gpu
  alias Dala.Gpu.Compute
  alias Dala.Gpu.Surface

  test "surface and gpu drawing API" do
    assert {:ok, pid} = Gpu.create_surface(4, 4)
    assert is_pid(pid)
    assert Gpu.width(pid) == 4
    assert Gpu.height(pid) == 4
    assert %{width: 4, height: 4} == Surface.get_info(pid)

    Gpu.resize_surface(pid, 8, 8)
    assert Gpu.width(pid) == 8
    assert Gpu.height(pid) == 8

    pixels = :binary.copy(<<10, 20, 30, 255>>, 64)
    assert :ok == Gpu.set_pixels(pid, pixels)
    got = Gpu.get_pixels(pid)
    assert is_binary(got) or is_list(got)

    assert :ok == Gpu.with_pixels(pid, fn pixels -> :binary.list_to_bin(pixels) end)

    assert :ok == Gpu.clear(pid, :black)
    assert :ok == Gpu.fill_rect(pid, 0, 0, 2, 2, :red)
    assert :ok == Gpu.draw_line(pid, 0, 0, 3, 3, :blue)
    assert :ok == Gpu.load_sprite(pid, 1, :binary.copy(<<255, 255, 255, 255>>, 4), 2, 2)
    assert :ok == Gpu.blit(pid, 1, 0, 0)
    assert :ok == Gpu.remove_sprite(pid, 1)
    assert :ok == Gpu.load_image(pid, 2, :binary.copy(<<255, 0, 0, 255>>, 4), 2, 2)
    assert :ok == Gpu.draw_image(pid, 2, 0, 0, 2, 2)
    assert :ok == Gpu.remove_image(pid, 2)
    assert :ok == Gpu.present(pid)

    dispatch = Gpu.dispatch_compute(pid, "", <<>>, {1, 1, 1})
    assert dispatch == :ok or dispatch == {}
    assert :ok == Gpu.load_shader(pid, "shader", "void main(){}")
    assert :ok == Gpu.set_uniform(pid, "u", <<1, 2, 3, 4>>)
    assert Gpu.supports_compute(pid) in [true, false]

    assert :ok == Gpu.draw_circle(pid, 2, 2, 1, :red)
    assert :ok == Gpu.fill_circle(pid, 2, 2, 1, :red)
    assert :ok == Gpu.draw_triangle(pid, 0, 0, 2, 0, 1, 2, :red)
    assert :ok == Gpu.fill_triangle(pid, 0, 0, 2, 0, 1, 2, :red)
    assert :ok == Gpu.draw_round_rect(pid, 0, 0, 4, 4, 1, :red)
    assert :ok == Gpu.fill_round_rect(pid, 0, 0, 4, 4, 1, :red)
    assert :ok == Gpu.set_clip(pid, 0, 0, 2, 2)
    assert :ok == Gpu.set_clip(pid, 0, 0, 2, 2, false)
    assert :ok == Gpu.reset_clip(pid)
    assert :ok == Gpu.batch(pid, [])
    assert :ok == Gpu.destroy_surface(pid)
  end

  test "compute buffers, kernels, pipeline, nx bridge, and surface upload" do
    a = Compute.buffer([1.0, 2.0, 3.0], {3}, :f32)
    b = Compute.buffer([4.0, 5.0, 6.0], {3}, :f32)
    c = Compute.buffer_zeros({3}, :f32)

    assert is_binary(Compute.read(a))
    assert is_list(Compute.read_list(a))
    assert is_binary(Compute.read_binary(a))
    assert Compute.shape(a) == {3}
    assert Compute.dtype(a) == :f32
    assert Compute.size(a) > 0

    assert :ok == Compute.free(a)
    assert :ok == Compute.free_many([b, c])

    d = Compute.buffer_from_binary(<<1, 2, 3, 4>>, {4}, :u8)
    assert Compute.dtype(d) == :u8
    assert Compute.shape(d) == {4}

    a2 = Compute.buffer([1.0, 2.0, 3.0], {3}, :f32)
    b2 = Compute.buffer([4.0, 5.0, 6.0], {3}, :f32)
    c2 = Compute.buffer_zeros({3}, :f32)

    assert :ok == Compute.add(a2, b2, c2)
    assert :ok == Compute.multiply(a2, b2, c2)
    assert :ok == Compute.relu(a2, c2)
    assert match?({:error, _}, Compute.scale(a2, 2.0, c2))
    assert match?({:error, _}, Compute.matmul(a2, b2, c2))

    assert match?({:error, _}, Compute.run_kernel(:nonexistent_kernel, [a2], c2, %{}))

    cmd_id =
      Compute.submit(%{
        op: :run_kernel,
        kernel: "relu",
        inputs: [a2.ref],
        output: c2.ref,
        params: %{}
      })

    assert is_integer(cmd_id)
    _ = Compute.poll(cmd_id)

    pipeline =
      Compute.pipeline()
      |> Compute.pipeline_add(%{
        op: :run_kernel,
        kernel: :relu,
        inputs: [a2],
        output: c2,
        params: %{}
      })

    assert is_struct(pipeline)
    _ = Compute.pipeline_run(pipeline)
    assert :ok == Compute.free_pipeline(pipeline)

    tensor = Nx.tensor([1.0, 2.0, 3.0], type: {:f, 32})
    buf = Compute.from_nx(tensor)
    assert Compute.dtype(buf) == :f32
    restored = Compute.to_nx(buf, {3}, :f32)
    assert Nx.shape(restored) == {3}
    assert :ok == Compute.free_pipeline(pipeline)

    # dtype conversions
    for {type, dtype} <- [
          {{:u, 8}, :u8},
          {{:s, 32}, :s32},
          {{:s, 64}, :s64},
          {{:u, 32}, :u32},
          {{:f, 32}, :f32},
          {{:f, 64}, :f64}
        ] do
      t = Nx.tensor([1, 2, 3], type: type)
      b = Compute.from_nx(t)
      assert Compute.dtype(b) == dtype
      out = Compute.to_nx(b, {3}, dtype)
      assert Nx.shape(out) == {3}
    end

    unknown_buf = Compute.buffer_from_binary(<<0, 0, 0, 0>>, {4}, :u8)
    assert Nx.shape(Compute.to_nx(unknown_buf, {1}, :unknown)) == {1}

    assert {:ok, surface} = Dala.Gpu.create_surface(2, 2)
    buf2 = Compute.buffer([1.0, 2.0, 3.0, 4.0], {4}, :f32)
    out2 = Compute.buffer_zeros({4}, :f32)
    assert :ok == Compute.run_to_surface(:relu, [buf2], out2, surface, %{})
    assert :ok == Dala.Gpu.destroy_surface(surface)
  end
end
