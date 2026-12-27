defmodule Dala.Storage.Async do
  @moduledoc false

  # Captures the calling screen/process and normalizes async storage result
  # delivery. Native backends may deliver their own callback messages and
  # return :ok; immediate errors/returns are converted to the documented
  # handle_info messages so callers never crash on missing platform support.

  @doc false
  @spec files_pick(String.t()) :: :ok
  def files_pick(types_json) do
    caller = self()

    case invoke(fn -> native_module().files_pick(types_json, caller) end) do
      :ok ->
        :ok

      {:ok, items} when is_list(items) ->
        send(caller, {:files, :picked, normalize_items(items)})

      :cancelled ->
        send(caller, {:files, :cancelled})

      {:cancelled, _reason} ->
        send(caller, {:files, :cancelled})

      {:error, reason} ->
        send(caller, {:files, :error, normalize_reason(reason)})

      other ->
        send(caller, {:files, :error, normalize_reason(other)})
    end

    :ok
  end

  @doc false
  @spec save_to_photo_library(String.t()) :: :ok
  def save_to_photo_library(path) do
    caller = self()

    case invoke(fn -> native_module().storage_save_to_photo_library(path, caller) end) do
      :ok ->
        :ok

      {:ok, saved_path} when is_binary(saved_path) ->
        send(caller, {:storage, :saved_to_library, saved_path})

      {:error, reason} ->
        send(caller, {:storage, :error, :save_to_library, normalize_reason(reason)})

      other ->
        send(caller, {:storage, :error, :save_to_library, normalize_reason(other)})
    end

    :ok
  end

  @doc false
  @spec save_to_media_store(String.t(), String.t()) :: :ok
  def save_to_media_store(path, type) do
    caller = self()

    case invoke(fn -> native_module().storage_save_to_media_store(path, type, caller) end) do
      :ok ->
        :ok

      {:ok, saved_path} when is_binary(saved_path) ->
        send(caller, {:storage, :saved_to_library, saved_path})

      {:error, reason} ->
        send(caller, {:storage, :error, :save_to_library, normalize_reason(reason)})

      other ->
        send(caller, {:storage, :error, :save_to_library, normalize_reason(other)})
    end

    :ok
  end

  defp native_module do
    Application.get_env(:dala, :storage_async_native, Dala.Platform.Native)
  end

  defp invoke(fun) do
    fun.()
  rescue
    error -> {:error, normalize_reason(error)}
  catch
    _kind, reason -> {:error, normalize_reason(reason)}
  end

  defp normalize_items(items) do
    Enum.map(items, fn
      item when is_map(item) -> item
      other -> other
    end)
  end

  defp normalize_reason(reason) when reason in [:not_supported, :nif_not_loaded],
    do: :not_supported

  defp normalize_reason(reason) when is_atom(reason), do: reason

  defp normalize_reason(reason) when is_binary(reason) do
    cond do
      String.contains?(reason, "not_supported") -> :not_supported
      String.contains?(reason, "operation failed") -> :not_supported
      true -> :error
    end
  end

  defp normalize_reason(_reason), do: :error
end
