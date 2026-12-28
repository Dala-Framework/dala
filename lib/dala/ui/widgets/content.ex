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
    props =
      props
      |> Helpers.apply_variant_defaults()
      |> Map.put_new(:text_color, :on_surface)

    allowed = @typography_props ++ @layout_props ++ @gesture_props ++ @accessibility_props
    %{type: :text, props: Map.take(props, allowed), children: []}
  end

  @spec button(keyword() | map()) :: map()
  def button(props \\ [])
  def button(props) when is_list(props), do: button(Map.new(props))

  def button(%{} = props) do
    props =
      props
      |> Map.put_new(:text, props[:title])
      |> Map.put_new(:text_color, :on_primary)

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

  @spec link(keyword() | map()) :: map()
  def link(props \\ [])
  def link(props) when is_list(props), do: link(Map.new(props))

  def link(%{} = props) do
    %{
      type: :link,
      props:
        Map.take(props, [
          :text,
          :url,
          :on_tap,
          :disabled,
          :text_color,
          :text_size,
          :underline,
          :accessibility_id,
          :accessibility_label,
          :accessibility_hint,
          :accessibility_role,
          :accessibility_value,
          :accessibility_hidden
        ]),
      children: []
    }
  end

  @spec rich_text(keyword() | map()) :: map()
  def rich_text(props \\ [])
  def rich_text(props) when is_list(props), do: rich_text(Map.new(props))

  def rich_text(%{} = props) do
    %{
      type: :rich_text,
      props:
        Map.take(props, [
          :text,
          :spans,
          :text_color,
          :text_size,
          :text_align,
          :line_height,
          :accessibility_id,
          :accessibility_label,
          :accessibility_hint,
          :accessibility_role,
          :accessibility_value,
          :accessibility_hidden
        ]),
      children: []
    }
  end
end
