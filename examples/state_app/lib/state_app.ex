defmodule StateApp do
  @moduledoc """
  Dala example demonstrating persisted app state using `Dala.Platform.State`.
  """
  use Dala.App

  def navigation(_platform) do
    stack(:home, root: StateApp.HomeScreen, title: "State Demo")
  end

  def on_start do
    {:ok, pid} = Dala.Screen.start_root(StateApp.HomeScreen)
    send(pid, :__init__)
    :ok
  end
end
