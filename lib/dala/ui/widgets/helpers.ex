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

  @variant_defaults %{
    display: [text_size: :"4xl", font_weight: "bold"],
    heading: [text_size: :"2xl", font_weight: "semibold"],
    title: [text_size: :xl, font_weight: "medium"],
    body: [text_size: :base, font_weight: "regular"],
    caption: [text_size: :sm, text_color: :muted],
    label: [text_size: :xs, font_weight: "medium", text_color: :muted],
    overline: [text_size: :xs, font_weight: "medium"]
  }

  @spec variant_presets() :: %{atom() => keyword()}
  def variant_presets, do: @variant_defaults

  @spec apply_variant_defaults(map()) :: map()
  def apply_variant_defaults(%{variant: variant} = props) when is_atom(variant) do
    defaults = Map.get(@variant_defaults, variant, [])

    Keyword.merge(defaults, Map.to_list(props))
    |> Map.new()
    |> Map.put(:variant, variant)
  end

  def apply_variant_defaults(props), do: props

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
