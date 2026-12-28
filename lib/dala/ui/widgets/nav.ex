defmodule Dala.Ui.Widgets.Nav do
  @moduledoc false

  @spec tab_bar(keyword() | map()) :: map()
  def tab_bar(props \\ [])
  def tab_bar(props) when is_list(props), do: tab_bar(Map.new(props))
  def tab_bar(%{} = props), do: Dala.Ui.Component.build_node(:tab_bar, props, [])

  @spec app_bar(keyword() | map()) :: map()
  def app_bar(props \\ [])
  def app_bar(props) when is_list(props), do: app_bar(Map.new(props))
  def app_bar(%{} = props), do: Dala.Ui.Component.build_node(:app_bar, props, [])

  @spec nav_bar(keyword() | map()) :: map()
  def nav_bar(props \\ [])
  def nav_bar(props) when is_list(props), do: nav_bar(Map.new(props))
  def nav_bar(%{} = props), do: Dala.Ui.Component.build_node(:nav_bar, props, [])

  @spec nav_drawer(keyword() | map()) :: map()
  def nav_drawer(props \\ [])
  def nav_drawer(props) when is_list(props), do: nav_drawer(Map.new(props))
  def nav_drawer(%{} = props), do: Dala.Ui.Component.build_node(:nav_drawer, props, [])

  @spec nav_rail(keyword() | map()) :: map()
  def nav_rail(props \\ [])
  def nav_rail(props) when is_list(props), do: nav_rail(Map.new(props))
  def nav_rail(%{} = props), do: Dala.Ui.Component.build_node(:nav_rail, props, [])

  @spec menu(keyword() | map()) :: map()
  def menu(props \\ [])
  def menu(props) when is_list(props), do: menu(Map.new(props))
  def menu(%{} = props), do: Dala.Ui.Component.build_node(:menu, props, [])
end
