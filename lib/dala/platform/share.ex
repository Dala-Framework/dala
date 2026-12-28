defmodule Dala.Platform.Share do
  @compile {:nowarn_undefined, [:Nx]}
  @moduledoc """
  System share sheet. Opens the OS share dialog with a piece of content.
  """

  @spec text(Dala.Socket.t(), binary()) :: Dala.Socket.t()
  @spec text(Dala.Socket.t(), binary(), module()) :: Dala.Socket.t()
  def text(socket, content, native \\ default_native()) when is_binary(content) do
    native.share_text(content)
    socket
  end

  defp default_native, do: Application.get_env(:dala, :native_module, Dala.Platform.Native)
end
