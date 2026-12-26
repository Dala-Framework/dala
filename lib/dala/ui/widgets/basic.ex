defmodule Dala.Ui.Widgets.Basic do
  @moduledoc false

  alias Dala.Ui.Widgets.Helpers

  @accessibility_props Helpers.accessibility_props()

  @spec icon(keyword() | map()) :: map()
  def icon(props \\ [])
  def icon(props) when is_list(props), do: icon(Map.new(props))

  def icon(%{} = props) do
    allowed =
      [:name, :text_size, :text_color] ++
        [:padding, :background] ++
        [:on_tap, :on_long_press] ++
        @accessibility_props

    %{type: :icon, props: Map.take(props, allowed), children: []}
  end

  @spec divider(keyword() | map()) :: map()
  def divider(props \\ [])
  def divider(props) when is_list(props), do: divider(Map.new(props))

  def divider(%{} = props) do
    props =
      case props do
        %{thickness: t} when is_number(t) -> %{props | thickness: t / 1}
        _ -> props
      end

    %{type: :divider, props: Map.take(props, [:thickness, :color, :padding]), children: []}
  end

  @spec empty_state(keyword() | map()) :: map()
  def empty_state(props \\ [])
  def empty_state(props) when is_list(props), do: empty_state(Map.new(props))

  def empty_state(%{} = props) do
    Helpers.leaf(:empty_state, props, [
      :icon,
      :title,
      :message,
      :action_label,
      :on_action,
      :accessibility_id,
      :accessibility_label,
      :accessibility_hint,
      :accessibility_role,
      :accessibility_value,
      :accessibility_hidden
    ])
  end
end
