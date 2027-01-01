defmodule StocksDashboardApp do
  @moduledoc """
  Dala example demonstrating a simulated stocks dashboard with configurable
  stock count and update interval (config defaults + runtime UI controls).
  """
  use Dala.App

  def navigation(_platform) do
    stack(:home, root: StocksDashboardApp.HomeScreen, title: "Stocks")
  end

  def on_start do
    {:ok, pid} = Dala.Screen.start_root(StocksDashboardApp.HomeScreen)
    send(pid, :__init__)
    :ok
  end
end
