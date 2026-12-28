defmodule Dala.Platform.Clipboard do
  @compile {:nowarn_undefined, [:Nx]}
  @moduledoc """
  System clipboard access. No permission required.
  """

  @spec put(Dala.Socket.t(), binary()) :: Dala.Socket.t()
  @spec put(Dala.Socket.t(), binary(), module()) :: Dala.Socket.t()
  def put(socket, text, native \\ default_native()) when is_binary(text) do
    native.clipboard_put(text)
    socket
  end

  @spec get(Dala.Socket.t()) :: {:clipboard, :ok, binary()} | {:clipboard, :empty}
  @spec get(Dala.Socket.t(), module()) :: {:clipboard, :ok, binary()} | {:clipboard, :empty}
  def get(_socket, native \\ default_native()) do
    case native.clipboard_get() do
      {:ok, text} -> {:clipboard, :ok, text}
      :empty -> {:clipboard, :empty}
    end
  end

  defp default_native, do: Application.get_env(:dala, :native_module, Dala.Platform.Native)
end
