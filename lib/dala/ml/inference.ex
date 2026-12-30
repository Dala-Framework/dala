defmodule Dala.ML.Inference do
  @compile {:no_warn_undefined, [Axon, Nx]}

  @moduledoc false

  alias Dala.ML.Model

  @spec from_axon(term(), keyword()) :: {:ok, Model.t()} | {:error, term()}
  def from_axon(source, opts \\ []) do
    with :ok <- ensure_loaded(:axon),
         {:ok, graph, params} <- normalize_axon_source(source, opts) do
      {:ok,
       %Model{
         id: Model.unique_id(:axon),
         kind: :backend,
         backend: :axon,
         model: {graph, params},
         metadata: Keyword.get(opts, :metadata, %{})
       }}
    end
  end

  @spec from_exburn(term(), keyword()) :: {:ok, Model.t()} | {:error, term()}
  def from_exburn(model, opts \\ []) do
    cond do
      not exburn_available?() ->
        {:error, "ExBurn is not available. Add {:ex_burn, \"~> 0.5\"} to your deps."}

      not is_struct(model, ExBurn.Model) ->
        {:error, "expected an %ExBurn.Model{}, got: #{inspect(model)}"}

      true ->
        {:ok,
         %Model{
           id: Model.unique_id(:exburn),
           kind: :backend,
           backend: :exburn,
           model: model,
           metadata: Keyword.get(opts, :metadata, %{})
         }}
    end
  rescue
    e -> {:error, Exception.message(e)}
  end

  @spec load_coreml(String.t(), keyword()) :: {:ok, Model.t()} | {:error, term()}
  def load_coreml(path, opts \\ [])

  def load_coreml(path, opts) when is_binary(path) do
    cond do
      not Dala.ML.ios?() ->
        {:error, "CoreML is only available on iOS"}

      not coreml_available?() ->
        {:error, "CoreML is not available on this platform"}

      not File.exists?(path) ->
        {:error, "CoreML model file not found: #{path}"}

      true ->
        do_load_coreml(path, opts)
    end
  rescue
    e -> {:error, Exception.message(e)}
  end

  def load_coreml(path, _opts),
    do: {:error, "CoreML model path must be a string, got: #{inspect(path)}"}

  @spec load_onnx(String.t() | {:binary, binary()}, keyword()) ::
          {:ok, Model.t()} | {:error, term()}
  def load_onnx(source, opts \\ []) do
    cond do
      not onnx_available?() ->
        {:error, "ONNX Runtime is not available. Ensure Dala.Native ONNX support is loaded."}

      true ->
        do_load_onnx(source, opts)
    end
  rescue
    e -> {:error, Exception.message(e)}
  end

  @spec predict(term(), term(), keyword()) :: {:ok, term()} | {:error, term()}
  def predict(model, input, opts \\ []) do
    do_predict(model, input, opts)
  rescue
    e in UndefinedFunctionError -> {:error, "Dependency not available: #{inspect(e.module)}"}
    e -> {:error, Exception.message(e)}
  end

  defp do_predict(%Model{kind: :backend} = model, input, _opts) do
    predict_backend(model, input)
  end

  defp do_predict(%Model{kind: :trained} = model, input, opts) do
    if Code.ensure_loaded?(Dala.ML.Pipeline) and function_exported?(Dala.ML.Pipeline, :predict, 3) do
      apply(Dala.ML.Pipeline, :predict, [model, input, opts])
    else
      {:error, "trained model prediction pipeline is not available"}
    end
  end

  defp do_predict(%Model{} = model, _input, _opts) do
    {:error, "unsupported model handle: #{inspect(model.kind)}"}
  end

  defp do_predict(model, input, _opts) do
    predict_legacy(model, input)
  end

  @spec predict_batch(term(), list(), keyword()) :: {:ok, list()} | {:error, term()}
  def predict_batch(model, inputs, opts \\ [])

  def predict_batch(_model, [], _opts), do: {:ok, []}

  def predict_batch(model, inputs, opts) when is_list(inputs) do
    inputs
    |> Enum.with_index()
    |> Enum.reduce_while({:ok, []}, fn {input, index}, {:ok, acc} ->
      case predict(model, input, opts) do
        {:ok, prediction} ->
          {:cont, {:ok, [prediction | acc]}}

        {:error, reason} ->
          {:halt, {:error, "batch prediction failed at index #{index}: #{format_reason(reason)}"}}
      end
    end)
    |> case do
      {:ok, predictions} -> {:ok, Enum.reverse(predictions)}
      error -> error
    end
  end

  def predict_batch(_model, inputs, _opts) do
    {:error, "batch inputs must be a list, got: #{inspect(inputs)}"}
  end

  @spec release(term()) :: :ok | {:error, term()}
  def release(%Model{kind: :backend, backend: :coreml, resource: %{identifier: identifier}}) do
    case Dala.ML.CoreML.unload_model(identifier) do
      :ok -> :ok
      :not_supported -> {:error, "CoreML is not available on this platform"}
      {:error, reason} -> {:error, format_reason(reason)}
      other -> {:error, "unexpected CoreML unload result: #{inspect(other)}"}
    end
  rescue
    e -> {:error, Exception.message(e)}
  end

  def release(%Model{kind: :backend, backend: :onnx, resource: %{session_id: session_id}}) do
    case Dala.ML.ONNX.destroy_session(session_id) do
      :ok -> :ok
      :not_supported -> {:error, "ONNX Runtime is not available on this platform"}
      {:error, reason} -> {:error, format_reason(reason)}
      other -> {:error, "unexpected ONNX destroy result: #{inspect(other)}"}
    end
  rescue
    e -> {:error, Exception.message(e)}
  end

  def release(%Model{kind: :backend, backend: backend}) when backend in [:axon, :exburn], do: :ok
  def release(%Model{kind: :trained}), do: :ok
  def release(%Model{}), do: :ok
  def release(other), do: {:error, "expected a %Dala.ML.Model{}, got: #{inspect(other)}"}

  # ---------------------------------------------------------------------------
  # Backend prediction
  # ---------------------------------------------------------------------------

  defp predict_backend(%Model{backend: :axon, model: {graph, params}}, input) do
    with :ok <- ensure_loaded(:axon),
         {:ok, tensor} <- to_tensor_input(input) do
      {:ok, Axon.predict(graph, params, tensor)}
    end
  rescue
    e -> {:error, Exception.message(e)}
  end

  defp predict_backend(%Model{backend: :exburn, model: model}, input) do
    if not exburn_available?() do
      {:error, "ExBurn is not available. Add {:ex_burn, \"~> 0.5\"} to your deps."}
    else
      with {:ok, tensor} <- to_tensor_input(input) do
        case Dala.ML.Burn.predict(model, tensor) do
          {:ok, output} -> {:ok, output}
          {:error, reason} -> {:error, format_reason(reason)}
        end
      end
    end
  rescue
    e -> {:error, Exception.message(e)}
  end

  defp predict_backend(%Model{backend: :coreml, resource: %{identifier: identifier}}, input) do
    cond do
      not coreml_available?() ->
        {:error, "CoreML is not available on this platform"}

      not is_map(input) ->
        {:error, "CoreML prediction input must be a map, got: #{inspect(input)}"}

      true ->
        case Dala.ML.CoreML.predict(identifier, input) do
          {:ok, result} -> decode_coreml_result(result)
          {:error, reason} -> {:error, format_reason(reason)}
          :not_supported -> {:error, "CoreML is not available on this platform"}
          other -> {:error, "unexpected CoreML prediction result: #{inspect(other)}"}
        end
    end
  rescue
    e -> {:error, Exception.message(e)}
  end

  defp predict_backend(%Model{backend: :onnx, resource: %{session_id: session_id}} = model, input) do
    if not onnx_available?() do
      {:error, "ONNX Runtime is not available on this platform"}
    else
      with {:ok, binary} <- to_onnx_input(input) do
        case Dala.ML.ONNX.run(session_id, binary) do
          {:ok, output} -> decode_onnx_output(output, model)
          {:error, reason} -> {:error, format_reason(reason)}
          :not_supported -> {:error, "ONNX Runtime is not available on this platform"}
          other -> {:error, "unexpected ONNX prediction result: #{inspect(other)}"}
        end
      end
    end
  rescue
    e -> {:error, Exception.message(e)}
  end

  defp predict_backend(%Model{backend: backend}, _input) do
    {:error, "unsupported inference backend: #{inspect(backend)}"}
  end

  # ---------------------------------------------------------------------------
  # Legacy dispatch
  # ---------------------------------------------------------------------------

  defp predict_legacy(model, input) when is_binary(model) do
    if Dala.ML.ios?() do
      Dala.ML.CoreML.predict(model, input)
    else
      {:error, "Unsupported model type: #{inspect(model)}"}
    end
  rescue
    e -> {:error, Exception.message(e)}
  end

  defp predict_legacy(model, input) when is_integer(model) do
    Dala.ML.ONNX.run(model, input)
  rescue
    e -> {:error, Exception.message(e)}
  end

  defp predict_legacy({graph, params}, input) do
    with :ok <- ensure_loaded(:axon),
         {:ok, tensor} <- to_tensor_input(input) do
      {:ok, Axon.predict(graph, params, tensor)}
    end
  rescue
    e in UndefinedFunctionError -> {:error, "Dependency not available: #{inspect(e.module)}"}
    e -> {:error, Exception.message(e)}
  end

  defp predict_legacy(model, input) do
    if exburn_model?(model) do
      case Dala.ML.Burn.predict(model, input) do
        {:ok, result} -> {:ok, result}
        {:error, reason} -> {:error, format_reason(reason)}
      end
    else
      {:error, "Unsupported model type: #{inspect(model)}"}
    end
  rescue
    e in UndefinedFunctionError -> {:error, "Dependency not available: #{inspect(e.module)}"}
    e -> {:error, Exception.message(e)}
  end

  # ---------------------------------------------------------------------------
  # Constructors/helpers
  # ---------------------------------------------------------------------------

  defp normalize_axon_source({graph, params}, _opts) do
    if axon_graph?(graph) do
      {:ok, graph, params}
    else
      {:error,
       "Axon handle tuple must be {Axon graph, params/model_state}, got: #{inspect(graph)}"}
    end
  end

  defp normalize_axon_source(%{__struct__: Axon.ModelState} = model_state, opts) do
    graph = Keyword.get(opts, :graph) || Keyword.get(opts, :model)

    cond do
      graph == nil ->
        {:error, "Axon.ModelState requires a :graph option for inference"}

      not axon_graph?(graph) ->
        {:error, "Axon :graph option must be an Axon graph, got: #{inspect(graph)}"}

      true ->
        {:ok, graph, model_state}
    end
  end

  defp normalize_axon_source(graph, opts) do
    if axon_graph?(graph) do
      params = Keyword.get(opts, :params, %{})
      {:ok, graph, params}
    else
      {:error,
       "expected an Axon graph, {graph, params}, or Axon.ModelState, got: #{inspect(graph)}"}
    end
  end

  defp do_load_coreml(path, opts) do
    path =
      if Keyword.get(opts, :compile, false) do
        case Dala.ML.Model.compile(path) do
          {:ok, compiled} -> compiled
          {:error, reason} -> throw({:coreml_compile_error, reason})
        end
      else
        path
      end

    identifier = Keyword.get(opts, :id) || Model.unique_id(:coreml)

    case Dala.ML.CoreML.load_model(path, identifier) do
      :ok ->
        {:ok,
         %Model{
           id: identifier,
           kind: :backend,
           backend: :coreml,
           resource: %{type: :coreml, identifier: identifier, path: path},
           metadata: Keyword.get(opts, :metadata, %{})
         }}

      :not_supported ->
        {:error, "CoreML is not available on this platform"}

      {:error, reason} ->
        {:error, format_reason(reason)}

      other ->
        {:error, "unexpected CoreML load result: #{inspect(other)}"}
    end
  catch
    {:coreml_compile_error, reason} -> {:error, format_reason(reason)}
  end

  defp do_load_onnx({:binary, binary}, opts) when is_binary(binary) do
    case Dala.ML.ONNX.create_session(binary) do
      {:ok, session_id} ->
        {:ok, onnx_model(session_id, opts, %{source: :binary})}

      :not_supported ->
        {:error, "ONNX Runtime is not available on this platform"}

      {:error, reason} ->
        {:error, format_reason(reason)}

      other ->
        {:error, "unexpected ONNX session result: #{inspect(other)}"}
    end
  end

  defp do_load_onnx(path, opts) when is_binary(path) do
    if not File.exists?(path) do
      {:error, "ONNX model file not found: #{path}"}
    else
      case Dala.ML.ONNX.load_model_from_file(path) do
        {:ok, session_id} ->
          {:ok, onnx_model(session_id, opts, %{source: :file, path: path})}

        :not_supported ->
          {:error, "ONNX Runtime is not available on this platform"}

        {:error, reason} ->
          {:error, format_reason(reason)}

        other ->
          {:error, "unexpected ONNX load result: #{inspect(other)}"}
      end
    end
  end

  defp do_load_onnx(source, _opts) do
    {:error, "ONNX source must be a file path or {:binary, binary}, got: #{inspect(source)}"}
  end

  defp onnx_model(session_id, opts, details) do
    %Model{
      id: Keyword.get(opts, :id) || "onnx_#{session_id}",
      kind: :backend,
      backend: :onnx,
      resource: Map.merge(%{type: :onnx, session_id: session_id}, details),
      metadata:
        opts
        |> Keyword.get(:metadata, %{})
        |> maybe_put_output_shape(opts)
    }
  end

  defp maybe_put_output_shape(metadata, opts) do
    case Keyword.get(opts, :output_shape) do
      nil -> metadata
      shape -> Map.put(metadata, :output_shape, shape)
    end
  end

  defp decode_coreml_result(result) when is_binary(result) do
    case Jason.decode(result) do
      {:ok, decoded} -> {:ok, decoded}
      {:error, _} -> {:ok, result}
    end
  end

  defp decode_coreml_result(result), do: {:ok, result}

  defp decode_onnx_output(output, model) when is_binary(output) do
    if Code.ensure_loaded?(Nx) do
      tensor = Nx.from_binary(output, :f32)

      case output_shape(model) do
        nil -> {:ok, tensor}
        shape -> {:ok, Nx.reshape(tensor, shape)}
      end
    else
      {:ok, output}
    end
  rescue
    e -> {:error, "failed to decode ONNX output: #{Exception.message(e)}"}
  end

  defp decode_onnx_output(output, _model), do: {:ok, output}

  defp output_shape(%Model{metadata: metadata}) when is_map(metadata),
    do: Map.get(metadata, :output_shape)

  defp output_shape(_), do: nil

  defp to_tensor_input(tensor) when is_struct(tensor, Nx.Tensor), do: {:ok, tensor}

  defp to_tensor_input(input) do
    if Code.ensure_loaded?(Nx) do
      {:ok, Nx.tensor(input)}
    else
      {:error, "Nx is required to convert inference input to a tensor"}
    end
  rescue
    e -> {:error, "invalid tensor input: #{Exception.message(e)}"}
  end

  defp to_onnx_input(binary) when is_binary(binary), do: {:ok, binary}

  defp to_onnx_input(tensor) when is_struct(tensor, Nx.Tensor) do
    {:ok, tensor |> Nx.as_type(:f32) |> Nx.to_binary()}
  rescue
    e -> {:error, "failed to convert tensor to ONNX input: #{Exception.message(e)}"}
  end

  defp to_onnx_input(input) do
    if Code.ensure_loaded?(Nx) do
      {:ok, input |> Nx.tensor() |> Nx.as_type(:f32) |> Nx.to_binary()}
    else
      {:error, "Nx is required to convert numeric ONNX input; pass a raw f32 binary instead"}
    end
  rescue
    e -> {:error, "invalid ONNX input: #{Exception.message(e)}"}
  end

  defp ensure_loaded(:axon) do
    if Code.ensure_loaded?(Axon) and Code.ensure_loaded?(Nx) do
      :ok
    else
      {:error,
       "Axon/Nx is not available. Add {:axon, \"~> 0.8\"} and {:nx, \"~> 0.10\"} to your deps."}
    end
  end

  defp axon_graph?(value), do: Code.ensure_loaded?(Axon) and is_struct(value, Axon)

  defp exburn_available?, do: Code.ensure_loaded?(ExBurn) and Code.ensure_loaded?(Dala.ML.Burn)

  defp exburn_model?(model), do: exburn_available?() and is_struct(model, ExBurn.Model)

  defp coreml_available? do
    Dala.ML.ios?() and Code.ensure_loaded?(Dala.Native) and
      function_exported?(Dala.Native, :coreml_load_model, 2)
  end

  defp onnx_available? do
    Code.ensure_loaded?(Dala.ML.ONNX) and Dala.ML.ONNX.available?()
  end

  defp format_reason(reason) when is_binary(reason), do: reason
  defp format_reason(reason) when is_atom(reason), do: Atom.to_string(reason)
  defp format_reason(reason), do: inspect(reason)
end
