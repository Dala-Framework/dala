defmodule Dala.Ui.Widgets.Content do
  @moduledoc false

  alias Dala.Ui.Widgets.Helpers

  @typography_props Helpers.typography_props()
  @layout_props Helpers.layout_props()
  @gesture_props Helpers.gesture_props()
  @accessibility_props Helpers.accessibility_props()

  @spec text(keyword() | map()) :: map()
  def text(props) when is_list(props), do: text(Map.new(props))

  def text(%{} = props) do
    props = Helpers.apply_variant_defaults(props)
    allowed = @typography_props ++ @layout_props ++ @gesture_props ++ @accessibility_props
    %{type: :text, props: Map.take(props, allowed), children: []}
  end

  @spec button(keyword() | map()) :: map()
  def button(props \\ [])
  def button(props) when is_list(props), do: button(Map.new(props))

  def button(%{} = props) do
    props = Map.put_new(props, :text, props[:title])

    allowed =
      [:text, :title, :on_tap, :disabled] ++
        [:text_color, :text_size, :font_weight] ++
        [:background, :padding, :padding_top, :padding_right, :padding_bottom, :padding_left] ++
        [:corner_radius, :fill_width] ++
        [:variant, :icon, :elevation] ++
        @gesture_props ++
        @accessibility_props

    %{type: :button, props: Map.take(props, allowed), children: []}
  end
end
