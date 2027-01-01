defmodule MlTrainingApp do
  @moduledoc """
  Dala example demonstrating a full on-device ML pipeline:
  train a small Axon model on synthetic data, save/load weights, and run inference.
  """
  use Dala.App

  def navigation(_platform) do
    stack(:home, root: MlTrainingApp.HomeScreen, title: "ML Training")
  end

  def on_start do
    case Dala.ML.setup() do
      :ok ->
        status = Dala.ML.status()
        Dala.Platform.Native.log("MlTrainingApp: backend=#{inspect(status.backend)}")

      {:error, reason} ->
        Dala.Platform.Native.log("MlTrainingApp: setup failed: #{inspect(reason)}")
    end

    {:ok, pid} = Dala.Screen.start_root(MlTrainingApp.HomeScreen)
    send(pid, :__init__)
    :ok
  end
end
