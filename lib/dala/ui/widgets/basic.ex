defmodule Dala.Ui.Widgets.Basic do
  @moduledoc false

  @spec icon(keyword() | map()) :: map()
  def icon(props \\ [])
  def icon(props) when is_list(props), do: icon(Map.new(props))
  def icon(%{} = props), do: Dala.Ui.Component.build_node(:icon, props, [])

  @spec divider(keyword() | map()) :: map()
  def divider(props \\ [])
  def divider(props) when is_list(props), do: divider(Map.new(props))
  def divider(%{} = props), do: Dala.Ui.Component.build_node(:divider, props, [])

  @spec empty_state(keyword() | map()) :: map()
  def empty_state(props \\ [])
  def empty_state(props) when is_list(props), do: empty_state(Map.new(props))
  def empty_state(%{} = props), do: Dala.Ui.Component.build_node(:empty_state, props, [])
end
