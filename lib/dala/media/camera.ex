defmodule Dala.Media.Camera do
  @compile {:nowarn_undefined, [:Nx]}
  @moduledoc """
  Native camera capture for photos and videos.
  """

  @spec capture_photo(Dala.Socket.t(), keyword()) :: Dala.Socket.t()
  def capture_photo(socket, opts \\ []) do
    quality = Keyword.get(opts, :quality, :high)
    native().camera_capture_photo(quality)
    socket
  end

  @spec capture_video(Dala.Socket.t(), keyword()) :: Dala.Socket.t()
  def capture_video(socket, opts \\ []) do
    max_duration = Keyword.get(opts, :max_duration, 60)
    native().camera_capture_video(max_duration)
    socket
  end

  @spec start_preview(Dala.Socket.t(), keyword()) :: Dala.Socket.t()
  def start_preview(socket, opts \\ []) do
    facing = Keyword.get(opts, :facing, :back) |> Atom.to_string()
    native().camera_start_preview(:json.encode(%{"facing" => facing}))
    socket
  end

  @spec stop_preview(Dala.Socket.t()) :: Dala.Socket.t()
  def stop_preview(socket) do
    native().camera_stop_preview()
    socket
  end

  defp native, do: Application.get_env(:dala, :native_module, Dala.Platform.Native)
end
