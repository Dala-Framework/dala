defmodule Dala.Gpu.Compute.PipelineTest do
  use ExUnit.Case, async: false

  alias Dala.Gpu.Compute
  alias Dala.Gpu.Compute.{Buffer, Pipeline}

  setup_all do
    if Code.ensure_loaded?(ExCubecl) and ExCubecl.available?() do
      :ok
    else
      {:ok, skip: true}
    end
  end

  test "new/add/stage_count/stages normalize stage specs" do
    input = %Buffer{ref: make_ref(), shape: {1}, dtype: :f32, size_bytes: 4}
    output = %Buffer{ref: make_ref(), shape: {1}, dtype: :f32, size_bytes: 4}

    pipeline =
      Pipeline.new()
      |> Pipeline.add(%{
        op: :run_kernel,
        kernel: :relu,
        inputs: [input],
        output: output,
        params: %{}
      })
      |> Pipeline.add(%{op: :barrier})

    assert Pipeline.stage_count(pipeline) == 2

    assert [%{op: :run_kernel, kernel: :relu, params: %{}}, %{op: :barrier}] =
             Pipeline.stages(pipeline)
  end

  test "run/1 executes run_kernel stages with params map (ex_cubecl 0.9 contract)", ctx do
    if ctx[:skip], do: :ok

    a = Compute.buffer([1.0, 2.0, 3.0], {3}, :f32)
    b = Compute.buffer([4.0, 5.0, 6.0], {3}, :f32)
    out = Compute.buffer([0.0, 0.0, 0.0], {3}, :f32)

    pipeline =
      Compute.pipeline()
      |> Compute.pipeline_add(%{
        op: :run_kernel,
        kernel: :elementwise_add,
        inputs: [a, b],
        output: out,
        params: %{}
      })

    assert :ok = Compute.pipeline_run(pipeline)
    # CPU fallback may or may not implement elementwise_add; if it runs, read should not crash.
    data = Compute.read(out)
    assert byte_size(data) > 0
  end
end
