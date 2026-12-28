defmodule Dala.Media.Audio do
  @compile {:nowarn_undefined, [:Nx]}
  @moduledoc """
  Microphone recording and audio playback.
  """

  @type format :: :aac | :wav
  @type quality :: :low | :medium | :high

  @spec start_recording(Dala.Socket.t(), keyword()) :: Dala.Socket.t()
  def start_recording(socket, opts \\ []) do
    native().audio_start_recording(:json.encode(recording_opts(opts)))
    socket
  end

  @doc false
  @spec recording_opts(keyword()) :: %{String.t() => String.t()}
  def recording_opts(opts) do
    %{
      "format" => Keyword.get(opts, :format, :aac) |> Atom.to_string(),
      "quality" => Keyword.get(opts, :quality, :medium) |> Atom.to_string()
    }
  end

  @spec stop_recording(Dala.Socket.t()) :: Dala.Socket.t()
  def stop_recording(socket) do
    native().audio_stop_recording()
    socket
  end

  @spec play(Dala.Socket.t(), String.t(), keyword()) :: Dala.Socket.t()
  def play(socket, path, opts \\ []) do
    native().audio_play(path, :json.encode(play_opts(opts)))
    socket
  end

  @doc false
  @spec play_opts(keyword()) :: %{String.t() => term()}
  def play_opts(opts) do
    %{
      "loop" => Keyword.get(opts, :loop, false),
      "volume" => Keyword.get(opts, :volume, 1.0) * 1.0
    }
  end

  @spec stop_playback(Dala.Socket.t()) :: Dala.Socket.t()
  def stop_playback(socket) do
    native().audio_stop_playback()
    socket
  end

  @spec set_volume(Dala.Socket.t(), float()) :: Dala.Socket.t()
  def set_volume(socket, volume) when is_float(volume) or is_integer(volume) do
    native().audio_set_volume(volume / 1.0)
    socket
  end

  defp native, do: Application.get_env(:dala, :native_module, Dala.Platform.Native)
end
