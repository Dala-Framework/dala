defmodule MlTrainingApp.MixProject do
  use Mix.Project

  def project do
    [
      app: :ml_training_app,
      version: "0.1.0",
      elixir: "~> 1.19",
      start_permanent: Mix.env() == :prod,
      deps: deps()
    ]
  end

  def application do
    [
      mod: {MlTrainingApp, []},
      extra_applications: [:logger]
    ]
  end

  defp deps do
    [
      {:dala, path: "../../"},
      {:dala_dev, path: "../../../dala_dev", only: :dev, runtime: false},
      {:nx, "~> 1.1"},
      {:axon, "~> 0.9"}
    ]
  end
end
