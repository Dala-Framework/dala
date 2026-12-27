defmodule Dala.ML.Gpu.InferenceTest do
  use ExUnit.Case, async: false

  alias Dala.ML.Gpu.Inference

  test "load_model/1 returns error for unknown model" do
    assert {:error, {:unknown_model, :nope}} = Inference.load_model(:nope)
  end

  test "load_model/1 builds model struct for known model when ExCubecl is available" do
    if Code.ensure_loaded?(ExCubecl) and ExCubecl.available?() do
      assert {:ok, %Inference{name: :mobilenet_v2, pipeline_id: pid}} =
               Inference.load_model(:mobilenet_v2)

      assert is_integer(pid)
    else
      # No ExCubecl runtime: loading will fail when building pipeline, but should not crash unexpectedly.
      assert match?({:error, _}, Inference.load_model(:mobilenet_v2))
    end
  end

  test "predict/2 rejects model without pipeline" do
    model = %Inference{
      name: :x,
      input_shape: {1},
      output_shape: {1},
      preprocess: nil,
      postprocess: nil,
      pipeline_id: nil,
      stages: []
    }

    assert {:error, :no_pipeline} = Inference.predict(model, nil)
  end

  test "predict_frame/2 rejects model without pipeline" do
    model = %Inference{
      name: :x,
      input_shape: {1},
      output_shape: {1},
      preprocess: nil,
      postprocess: nil,
      pipeline_id: nil,
      stages: []
    }

    assert {:error, :no_pipeline} = Inference.predict_frame(model, <<1, 2, 3>>)
  end

  test "load_model_from_frames/2 rejects model without pipeline" do
    model = %Inference{
      name: :x,
      input_shape: {1},
      output_shape: {1},
      preprocess: nil,
      postprocess: nil,
      pipeline_id: nil,
      stages: []
    }

    assert {:error, :no_pipeline} = Inference.load_model_from_frames(model, [<<1, 2, 3>>])
  end
end
