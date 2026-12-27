defmodule Dala.Media.Gpu.ProcessorTest do
  use ExUnit.Case, async: false

  alias Dala.Media.Gpu.Processor

  setup_all do
    if Code.ensure_loaded?(ExCubecl) and ExCubecl.available?() do
      :ok
    else
      {:ok, skip: true}
    end
  end

  test "start_pipeline/2 and stop_pipeline/1 manage context", ctx do
    if ctx[:skip], do: :ok

    assert {:ok, %Processor{width: 8, height: 8} = pctx} = Processor.start_pipeline(8, 8)
    assert %Dala.Gpu.Compute.Buffer{} = pctx.input_buf
    assert %Dala.Gpu.Compute.Buffer{} = pctx.output_buf
    assert %Dala.Gpu.Compute.Buffer{} = pctx.temp_buf
    assert :ok = Processor.stop_pipeline(pctx)
  end

  test "process_frame/3 with empty filter list returns binary", ctx do
    if ctx[:skip], do: :ok

    assert {:ok, pctx} = Processor.start_pipeline(1, 1)
    # RGBA pixel
    rgba = <<10, 20, 30, 255>>

    result = Processor.process_frame(pctx, rgba, [])
    Processor.stop_pipeline(pctx)

    assert {:ok, out} = result
    assert byte_size(out) == 4
  end
end
