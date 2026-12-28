defmodule Dala.Platform.Location do
  @compile {:nowarn_undefined, [:Nx]}
  @moduledoc """
  Device location (GPS / network).

  Requires `:location` permission (request via `Dala.Permissions.request/2`).

  Location updates arrive as:

      handle_info({:location, %{lat: lat, lon: lon, accuracy: acc, altitude: alt}}, socket)
      handle_info({:location, :error, reason}, socket)

  iOS: `CLLocationManager`. Android: `FusedLocationProviderClient`.
  """

  @type accuracy :: :high | :balanced | :low

  @doc """
  Request a single location fix, then stop.
  """
  @spec get_once(Dala.Socket.t()) :: Dala.Socket.t()
  @spec get_once(Dala.Socket.t(), module()) :: Dala.Socket.t()
  def get_once(socket, native \\ default_native()) do
    native.location_get_once()
    socket
  end

  @doc """
  Start continuous location updates.

  Options:
    - `accuracy: :high | :balanced | :low` (default `:balanced`)

  Call `stop/1` when done to save battery.
  """
  @spec start(Dala.Socket.t()) :: Dala.Socket.t()
  @spec start(Dala.Socket.t(), keyword()) :: Dala.Socket.t()
  @spec start(Dala.Socket.t(), keyword(), module()) :: Dala.Socket.t()
  def start(socket, opts \\ [], native \\ default_native()) do
    accuracy = Keyword.get(opts, :accuracy, :balanced)
    native.location_start(accuracy)
    socket
  end

  @doc """
  Stop continuous location updates.
  """
  @spec stop(Dala.Socket.t()) :: Dala.Socket.t()
  @spec stop(Dala.Socket.t(), module()) :: Dala.Socket.t()
  def stop(socket, native \\ default_native()) do
    native.location_stop()
    socket
  end

  defp default_native, do: Application.get_env(:dala, :native_module, Dala.Platform.Native)
end
