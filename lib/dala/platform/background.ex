defmodule Dala.Platform.Background do
  @compile {:nowarn_undefined, [:Nx]}
  @moduledoc """
  Background execution keep-alive via a silent audio session.
  """

  @spec keep_alive() :: :ok
  @spec keep_alive(module()) :: :ok
  def keep_alive(native \\ default_native()) do
    native.background_keep_alive()
  end

  @spec stop() :: :ok
  @spec stop(module()) :: :ok
  def stop(native \\ default_native()) do
    native.background_stop()
  end

  defp default_native, do: Application.get_env(:dala, :native_module, Dala.Platform.Native)
end
