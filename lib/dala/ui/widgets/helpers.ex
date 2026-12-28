defmodule Dala.Ui.Widgets.Helpers do
  @moduledoc false

  # Shared prop groups / normalization helpers for Dala.Ui.Widgets.
  # Source-of-truth for component names/props remains Dala.Ui.Component;
  # these lists are the widget-constructor filter sets and must stay aligned.

  @typography_props [
    :text,
    :text_color,
    :text_size,
    :font_weight,
    :font_family,
    :text_align,
    :italic,
    :line_height,
    :letter_spacing,
    :variant,
    :selectable
  ]

  @layout_props [
    :padding,
    :padding_top,
    :padding_right,
    :padding_bottom,
    :padding_left,
    :gap,
    :spacing,
    :background,
    :border_color,
    :border_width,
    :corner_radius,
    :fill_width,
    :fill_height,
    :width,
    :height
  ]

  @gesture_props [
    :on_tap,
    :on_long_press,
    :on_double_tap,
    :on_swipe,
    :on_swipe_left,
    :on_swipe_right,
    :on_swipe_up,
    :on_swipe_down
  ]

  @accessibility_props [
    :accessibility_id,
    :accessibility_label,
    :accessibility_hint,
    :accessibility_role,
    :accessibility_value,
    :accessibility_hidden
  ]

  @spec typography_props() :: [atom()]
  def typography_props, do: @typography_props
  @spec layout_props() :: [atom()]
  def layout_props, do: @layout_props
  @spec gesture_props() :: [atom()]
  def gesture_props, do: @gesture_props
  @spec accessibility_props() :: [atom()]
  def accessibility_props, do: @accessibility_props

  @spec variant_presets() :: %{atom() => keyword()}
  def variant_presets, do: Dala.Ui.Component.variant_presets()

  @spec apply_variant_defaults(map()) :: map()
  def apply_variant_defaults(props), do: Dala.Ui.Component.apply_variant_defaults(props)

  @doc """
  Registry-declared props for a component name (source of truth: `Dala.Ui.Component`).
  """
  @spec registry_props(atom()) :: [atom()]
  def registry_props(name) when is_atom(name) do
    case Dala.Ui.Component.get(name) do
      nil -> []
      comp -> comp.props
    end
  end

  @spec normalize(keyword() | map()) :: map()
  def normalize(props) when is_list(props), do: Map.new(props)
  def normalize(props) when is_map(props), do: props

  @spec normalize_alignment(map()) :: map()
  def normalize_alignment(props) when is_map(props) do
    props
    |> Map.put_new(:align_items, props[:alignment])
    |> Map.put_new(:justify_content, props[:justify])
    |> Enum.filter(fn {_k, v} -> v != nil end)
    |> Map.new()
  end

  @spec leaf(atom(), keyword() | map(), [atom()]) :: Dala.Node.t()
  def leaf(type, props, allowed_keys) do
    props = normalize(props)
    %{type: type, props: Map.take(props, allowed_keys), children: []}
  end

  @spec container(atom(), keyword() | map(), [Dala.Node.t() | map()], [atom()]) :: Dala.Node.t()
  def container(type, props, children, allowed_keys) when is_list(children) do
    props = normalize(props)
    %{type: type, props: Map.take(props, allowed_keys), children: children}
  end
end
