defmodule Dala.Ui.Widgets.Layout do
  @moduledoc false

  @spec column(keyword() | map(), list()) :: map()
  def column(props, children \\ [])
  def column(props, children) when is_list(props), do: column(Map.new(props), children)

  def column(%{} = props, children) when is_list(children) do
    Dala.Ui.Component.build_node(:column, props, children)
  end

  @spec row(keyword() | map(), list()) :: map()
  def row(props, children \\ [])
  def row(props, children) when is_list(props), do: row(Map.new(props), children)

  def row(%{} = props, children) when is_list(children) do
    Dala.Ui.Component.build_node(:row, props, children)
  end

  @spec box(keyword() | map(), list()) :: map()
  def box(props, children \\ [])
  def box(props, children) when is_list(props), do: box(Map.new(props), children)

  def box(%{} = props, children) when is_list(children) do
    Dala.Ui.Component.build_node(:box, props, children)
  end
end
