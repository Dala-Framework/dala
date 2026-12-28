defmodule Mix.Tasks.Dala.Protocol.Gen do
  @shortdoc "Generate protocol constants from priv/protocol/v5.json"

  @moduledoc """
  Generates Elixir, Rust, Objective-C, and Java protocol constants from the
  canonical schema at `priv/protocol/v5.json`.

  ## Usage

      mix dala.protocol.gen
  """

  use Mix.Task

  alias Dala.Protocol.Generator

  @impl Mix.Task
  def run(_args) do
    Mix.Task.run("compile", [])

    for path <- Generator.write!() do
      Mix.shell().info("Generated #{Path.relative_to_cwd(path)}")
    end

    :ok
  end
end
