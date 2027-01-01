defmodule StocksDashboardApp.MixProject do
  use Mix.Project

  def project do
    [
      app: :stocks_dashboard_app,
      version: "0.1.0",
      elixir: "~> 1.19",
      start_permanent: Mix.env() == :prod,
      deps: deps()
    ]
  end

  def application do
    [
      mod: {StocksDashboardApp, []},
      extra_applications: [:logger]
    ]
  end

  defp deps do
    [
      {:dala, path: "../../"},
      {:dala_dev, path: "../../../dala_dev", only: :dev, runtime: false}
    ]
  end
end
