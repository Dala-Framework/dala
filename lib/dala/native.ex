defmodule Dala.Native do
  @moduledoc """
  Stable ML native facade.

  Delegates to the Rust NIF implementations in `Dala.Platform.Native` when
  the NIF crate is loaded, and falls back to deterministic host values
  (`:not_supported`, `false`, `[]`, `0`) when it is not. On mobile platforms
  the underlying NIFs execute the Rust implementations directly.
  """

  # CoreML (iOS only)
  @spec coreml_load_model(String.t(), String.t()) :: :ok | {:error, term()} | :not_supported
  def coreml_load_model(model_path, identifier),
    do: call(:coreml_load_model, [model_path, identifier], :not_supported)

  @spec coreml_unload_model(String.t()) :: :ok | :not_supported
  def coreml_unload_model(identifier),
    do: call(:coreml_unload_model, [identifier], :not_supported)

  @spec coreml_is_model_loaded(String.t()) :: boolean()
  def coreml_is_model_loaded(identifier),
    do: call(:coreml_is_model_loaded, [identifier], false)

  @spec coreml_predict(String.t(), String.t()) :: {:error, term()} | :not_supported
  def coreml_predict(identifier, inputs_json),
    do: call(:coreml_predict, [identifier, inputs_json], :not_supported)

  @spec coreml_loaded_models() :: [String.t()]
  def coreml_loaded_models(), do: call(:coreml_loaded_models, [], [])

  # ONNX Runtime
  @spec onnx_create_session(binary()) :: {:ok, integer()} | {:error, term()} | :not_supported
  def onnx_create_session(model_data) do
    if onnx_is_available(),
      do: call(:onnx_create_session, [model_data], :not_supported),
      else: :not_supported
  end

  @spec onnx_destroy_session(integer()) :: :ok | {:error, term()} | :not_supported
  def onnx_destroy_session(session_id) do
    if onnx_is_available(),
      do: call(:onnx_destroy_session, [session_id], :not_supported),
      else: :not_supported
  end

  @spec onnx_run(integer(), binary()) :: {:ok, String.t()} | {:error, term()} | :not_supported
  def onnx_run(session_id, input) do
    if onnx_is_available(),
      do: call(:onnx_run, [session_id, input], :not_supported),
      else: :not_supported
  end

  @spec onnx_load_model_from_file(String.t()) ::
          {:ok, integer()} | {:error, term()} | :not_supported
  def onnx_load_model_from_file(path) do
    if onnx_is_available(),
      do: call(:onnx_load_model_from_file, [path], :not_supported),
      else: :not_supported
  end

  @spec onnx_is_available() :: boolean()
  def onnx_is_available(), do: call(:onnx_is_available, [], false)

  @spec onnx_session_count() :: non_neg_integer()
  def onnx_session_count() do
    if onnx_is_available(), do: call(:onnx_session_count, [], 0), else: 0
  end

  defp call(fun, args, fallback) do
    if Code.ensure_loaded?(Dala.Platform.Native) and
         function_exported?(Dala.Platform.Native, fun, length(args)) do
      try do
        apply(Dala.Platform.Native, fun, args)
      rescue
        _ -> fallback
      catch
        _, _ -> fallback
      end
    else
      fallback
    end
  end
end
