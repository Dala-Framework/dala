defmodule Dala.Ui.Widgets.Containers do
  @moduledoc false

  @spec scroll(keyword() | map(), list()) :: map()
  def scroll(props, children \\ [])
  def scroll(props, children) when is_list(props), do: scroll(Map.new(props), children)

  def scroll(%{} = props, children) when is_list(children) do
    allowed =
      [:horizontal, :show_indicator, :on_end_reached, :on_scroll] ++
        [:padding, :background] ++
        [:paging]

    %{
      type: :scroll,
      props: Map.take(props, allowed),
      children: children
    }
  end

  @spec modal(keyword() | map(), list()) :: map()
  def modal(props, children \\ [])
  def modal(props, children) when is_list(props), do: modal(Map.new(props), children)

  def modal(%{} = props, children) when is_list(children) do
    %{
      type: :modal,
      props:
        Map.take(props, [
          :visible,
          :on_dismiss,
          :presentation_style,
          :animation,
          :drag_indicator,
          :background,
          :corner_radius,
          :accessibility_id
        ]),
      children: children
    }
  end

  @spec pressable(keyword() | map(), list()) :: map()
  def pressable(props, children \\ [])
  def pressable(props, children) when is_list(props), do: pressable(Map.new(props), children)

  def pressable(%{} = props, children) when is_list(children) do
    %{
      type: :pressable,
      props:
        Map.take(props, [
          :on_press,
          :on_long_press,
          :on_double_tap,
          :disabled,
          :accessibility_id
        ]),
      children: children
    }
  end

  @spec safe_area(keyword() | map() | list()) :: map()
  def safe_area(children_or_props \\ [])

  def safe_area([child | _] = children)
      when is_map(child) or is_binary(child) or is_atom(child) do
    %{type: :safe_area, props: %{}, children: children}
  end

  def safe_area([]) do
    %{type: :safe_area, props: %{}, children: []}
  end

  def safe_area(%{} = props) do
    safe_area(props, [])
  end

  @spec safe_area(keyword() | map(), list()) :: map()
  def safe_area(props, children) when is_list(props) do
    safe_area(Map.new(props), children)
  end

  def safe_area(%{} = props, children) when is_list(children) do
    %{
      type: :safe_area,
      props: Map.take(props, [:edges, :background, :accessibility_id]),
      children: children
    }
  end

  @spec card(keyword() | map(), list()) :: map()
  def card(props, children \\ [])
  def card(props, children) when is_list(props), do: card(Map.new(props), children)

  def card(%{} = props, children) when is_list(children) do
    %{
      type: :card,
      props:
        Map.take(props, [
          :elevation,
          :variant,
          :background,
          :padding,
          :padding_top,
          :padding_right,
          :padding_bottom,
          :padding_left,
          :border_color,
          :border_width,
          :corner_radius,
          :on_tap,
          :accessibility_id
        ]),
      children: children
    }
  end

  @spec badge(keyword() | map(), list()) :: map()
  def badge(props, children \\ [])
  def badge(props, children) when is_list(props), do: badge(Map.new(props), children)

  def badge(%{} = props, children) when is_list(children) do
    %{
      type: :badge,
      props:
        Map.take(props, [
          :count,
          :color,
          :text_color,
          :text_size,
          :position,
          :visible,
          :accessibility_id
        ]),
      children: children
    }
  end

  @spec bottom_sheet(keyword() | map(), list()) :: map()
  def bottom_sheet(props, children \\ [])

  def bottom_sheet(props, children) when is_list(props),
    do: bottom_sheet(Map.new(props), children)

  def bottom_sheet(%{} = props, children) when is_list(children) do
    %{
      type: :bottom_sheet,
      props:
        Map.take(props, [
          :visible,
          :on_dismiss,
          :drag_indicator,
          :peek_height,
          :height,
          :background,
          :corner_radius,
          :accessibility_id
        ]),
      children: children
    }
  end

  @spec tooltip(keyword() | map(), list()) :: map()
  def tooltip(props, children \\ [])
  def tooltip(props, children) when is_list(props), do: tooltip(Map.new(props), children)

  def tooltip(%{} = props, children) when is_list(children) do
    %{
      type: :tooltip,
      props:
        Map.take(props, [
          :text,
          :position,
          :visible,
          :delay,
          :accessibility_id
        ]),
      children: children
    }
  end

  @spec grid(keyword() | map(), list()) :: map()
  def grid(props, children \\ [])
  def grid(props, children) when is_list(props), do: grid(Map.new(props), children)

  def grid(%{} = props, children) when is_list(children) do
    allowed =
      [
        :columns,
        :gap,
        :row_gap,
        :padding,
        :padding_top,
        :padding_right,
        :padding_bottom,
        :padding_left,
        :background,
        :corner_radius,
        :fill_width,
        :on_tap,
        :on_long_press,
        :accessibility_id,
        :accessibility_label,
        :accessibility_hint,
        :accessibility_role,
        :accessibility_value,
        :accessibility_hidden
      ]

    %{
      type: :grid,
      props: Map.take(props, allowed),
      children: children
    }
  end

  @spec list(keyword() | map()) :: map()
  def list(props \\ [])
  def list(props) when is_list(props), do: list(Map.new(props))

  def list(%{} = props) do
    items = props[:data] || props[:items] || []
    list_props = props |> Map.drop([:data]) |> Map.put(:items, items)

    %{
      type: :list,
      props:
        Map.take(list_props, [
          :id,
          :items,
          :data,
          :on_end_reached,
          :on_refresh,
          :refreshing,
          :empty_text,
          :separator,
          :scroll,
          :accessibility_id
        ]),
      children: []
    }
  end

  @spec pager(keyword() | map(), list()) :: map()
  def pager(props, children \\ [])
  def pager(props, children) when is_list(props), do: pager(Map.new(props), children)

  def pager(%{} = props, children) when is_list(children) do
    %{
      type: :pager,
      props:
        Map.take(props, [
          :index,
          :selected_page,
          :on_change,
          :show_indicator,
          :accessibility_id,
          :accessibility_label,
          :accessibility_hint,
          :accessibility_role,
          :accessibility_value,
          :accessibility_hidden
        ]),
      children: children
    }
  end

  @spec swipe_actions(keyword() | map(), list()) :: map()
  def swipe_actions(props, children \\ [])

  def swipe_actions(props, children) when is_list(props),
    do: swipe_actions(Map.new(props), children)

  def swipe_actions(%{} = props, children) when is_list(children) do
    %{
      type: :swipe_actions,
      props:
        Map.take(props, [
          :leading_actions,
          :trailing_actions,
          :on_action,
          :on_dismiss,
          :disabled,
          :accessibility_id,
          :accessibility_label,
          :accessibility_hint,
          :accessibility_role,
          :accessibility_value,
          :accessibility_hidden
        ]),
      children: children
    }
  end
end
