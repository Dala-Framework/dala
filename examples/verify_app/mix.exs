defmodule VerifyApp.MixProject do
  use Mix.Project

  def project do
    [
      app: :verify_app,
      version: "0.1.0",
      elixir: "~> 1.18",
      start_permanent: false,
      deps: deps(),
      erlc_paths: ["src"],
      erlc_options: [:debug_info]
    ]
  end

  def application do
    [extra_applications: [:logger]]
  end

  defp deps do
    [
      {:dala,     path: "/Volumes/Manh500G1/Dala/dala"},
      {:dala_dev, path: "/Volumes/Manh500G1/Dala/dala_dev", only: :dev, runtime: false},
      {:ecto_sqlite3, "~> 0.18"},
      {:jason, "~> 1.4"}
    ]
  end
end
