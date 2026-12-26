defmodule Dala.Ui.Widgets.Layout do
  @moduledoc false

  alias Dala.Ui.Widgets.Helpers

  @layout_props Helpers.layout_props()
  @gesture_props Helpers.gesture_props()
  @accessibility_props Helpers.accessibility_props()

  @spec column(keyword() | map(), list()) :: map()
  def column(props, children \\ [])
  def column(props, children) when is_list(props), do: column(Map.new(props), children)

  def column(%{} = props, children) when is_list(children) do
    props = Helpers.normalize_alignment(props)

    allowed =
      @layout_props ++
        @gesture_props ++
        @accessibility_props ++ [:align_items, :justify_content, :alignment, :justify, :spacing]

    Helpers.container(:column, props, children, allowed)
  end

  @spec row(keyword() | map(), list()) :: map()
  def row(props, children \\ [])
  def row(props, children) when is_list(props), do: row(Map.new(props), children)

  def row(%{} = props, children) when is_list(children) do
    props = Helpers.normalize_alignment(props)

    allowed =
      @layout_props ++
        @gesture_props ++
        @accessibility_props ++ [:align_items, :justify_content, :alignment, :justify, :spacing]

    Helpers.container(:row, props, children, allowed)
  end

  @spec box(keyword() | map(), list()) :: map()
  def box(props, children \\ [])
  def box(props, children) when is_list(props), do: box(Map.new(props), children)

  def box(%{} = props, children) when is_list(children) do
    allowed = @layout_props ++ @gesture_props ++ @accessibility_props
    Helpers.container(:box, props, children, allowed)
  end
end
