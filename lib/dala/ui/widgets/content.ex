defmodule Dala.Ui.Widgets.Content do
  @moduledoc false

  @spec text(keyword() | map()) :: map()
  def text(props) when is_list(props), do: text(Map.new(props))
  def text(%{} = props), do: Dala.Ui.Component.build_node(:text, props, [])

  @spec button(keyword() | map()) :: map()
  def button(props \\ [])
  def button(props) when is_list(props), do: button(Map.new(props))
  def button(%{} = props), do: Dala.Ui.Component.build_node(:button, props, [])

  @spec link(keyword() | map()) :: map()
  def link(props \\ [])
  def link(props) when is_list(props), do: link(Map.new(props))
  def link(%{} = props), do: Dala.Ui.Component.build_node(:link, props, [])

  @spec rich_text(keyword() | map()) :: map()
  def rich_text(props \\ [])
  def rich_text(props) when is_list(props), do: rich_text(Map.new(props))
  def rich_text(%{} = props), do: Dala.Ui.Component.build_node(:rich_text, props, [])
end
