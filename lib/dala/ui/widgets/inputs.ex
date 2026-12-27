defmodule Dala.Ui.Widgets.Inputs do
  @moduledoc false

  alias Dala.Ui.Widgets.Helpers
  @accessibility_props Helpers.accessibility_props()

  @spec text_field(keyword() | map()) :: map()
  def text_field(props \\ [])
  def text_field(props) when is_list(props), do: text_field(Map.new(props))

  def text_field(%{} = props) do
    allowed =
      [:text, :placeholder, :on_change, :on_focus, :on_blur, :on_submit, :on_compose] ++
        [:keyboard_type, :return_key] ++
        [:text_color, :text_size] ++
        [:background, :padding, :corner_radius] ++
        @accessibility_props ++
        [:secure, :max_length, :auto_capitalize, :auto_correct, :min_lines, :max_lines]

    %{type: :text_field, props: Map.take(props, allowed), children: []}
  end

  @spec toggle(keyword() | map()) :: map()
  def toggle(props \\ [])
  def toggle(props) when is_list(props), do: toggle(Map.new(props))

  def toggle(%{} = props) do
    %{
      type: :toggle,
      props:
        Map.take(props, [
          :value,
          :on_change,
          :text,
          :disabled,
          :text_color,
          :text_size,
          :track_color,
          :thumb_color,
          :accessibility_id
        ]),
      children: []
    }
  end

  @spec slider(keyword() | map()) :: map()
  def slider(props \\ [])
  def slider(props) when is_list(props), do: slider(Map.new(props))

  def slider(%{} = props) do
    %{
      type: :slider,
      props:
        Map.take(props, [:value, :min_value, :max_value, :on_change, :color, :accessibility_id]),
      children: []
    }
  end

  @spec switch(keyword() | map()) :: map()
  def switch(props \\ [])
  def switch(props) when is_list(props), do: switch(Map.new(props))

  def switch(%{} = props) do
    %{
      type: :switch,
      props:
        Map.take(props, [
          :value,
          :on_toggle,
          :disabled,
          :text,
          :text_color,
          :track_color,
          :thumb_color,
          :accessibility_id
        ]),
      children: []
    }
  end

  @spec checkbox(keyword() | map()) :: map()
  def checkbox(props \\ [])
  def checkbox(props) when is_list(props), do: checkbox(Map.new(props))

  def checkbox(%{} = props) do
    %{
      type: :checkbox,
      props: Map.take(props, [:value, :on_change, :label, :color, :enabled, :accessibility_id]),
      children: []
    }
  end

  @spec radio(keyword() | map()) :: map()
  def radio(props \\ [])
  def radio(props) when is_list(props), do: radio(Map.new(props))

  def radio(%{} = props) do
    %{
      type: :radio,
      props:
        Map.take(props, [
          :selected,
          :on_select,
          :label,
          :group,
          :enabled,
          :color,
          :accessibility_id
        ]),
      children: []
    }
  end

  @spec chip(keyword() | map()) :: map()
  def chip(props \\ [])
  def chip(props) when is_list(props), do: chip(Map.new(props))

  def chip(%{} = props) do
    %{
      type: :chip,
      props:
        Map.take(props, [
          :label,
          :variant,
          :selected,
          :on_tap,
          :icon,
          :on_remove,
          :disabled,
          :enabled,
          :text_color,
          :text_size,
          :background,
          :corner_radius,
          :accessibility_id
        ]),
      children: []
    }
  end

  @spec segmented_button(keyword() | map()) :: map()
  def segmented_button(props \\ [])
  def segmented_button(props) when is_list(props), do: segmented_button(Map.new(props))

  def segmented_button(%{} = props) do
    %{
      type: :segmented_button,
      props:
        Map.take(props, [
          :segments,
          :selected,
          :on_select,
          :text_color,
          :background,
          :accessibility_id
        ]),
      children: []
    }
  end

  @spec date_picker(keyword() | map()) :: map()
  def date_picker(props \\ [])
  def date_picker(props) when is_list(props), do: date_picker(Map.new(props))

  def date_picker(%{} = props) do
    %{
      type: :date_picker,
      props:
        Map.take(props, [
          :visible,
          :on_select,
          :on_dismiss,
          :selected_date,
          :min_date,
          :max_date,
          :title,
          :accessibility_id
        ]),
      children: []
    }
  end

  @spec time_picker(keyword() | map()) :: map()
  def time_picker(props \\ [])
  def time_picker(props) when is_list(props), do: time_picker(Map.new(props))

  def time_picker(%{} = props) do
    %{
      type: :time_picker,
      props:
        Map.take(props, [
          :visible,
          :on_select,
          :on_dismiss,
          :selected_time,
          :title,
          :accessibility_id
        ]),
      children: []
    }
  end

  @spec search_bar(keyword() | map()) :: map()
  def search_bar(props \\ [])
  def search_bar(props) when is_list(props), do: search_bar(Map.new(props))

  def search_bar(%{} = props) do
    %{
      type: :search_bar,
      props:
        Map.take(props, [
          :placeholder,
          :text,
          :on_change,
          :on_submit,
          :on_focus,
          :active,
          :on_tap,
          :value,
          :text_color,
          :background,
          :corner_radius,
          :accessibility_id
        ]),
      children: []
    }
  end

  @spec dropdown_select(keyword() | map()) :: map()
  def dropdown_select(props \\ [])
  def dropdown_select(props) when is_list(props), do: dropdown_select(Map.new(props))

  def dropdown_select(%{} = props) do
    %{
      type: :dropdown_select,
      props:
        Map.take(props, [
          :label,
          :placeholder,
          :options,
          :value,
          :on_change,
          :disabled,
          :text_color,
          :background,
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
