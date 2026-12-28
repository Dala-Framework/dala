defmodule Dala.Ui.Widgets.Inputs do
  @moduledoc false

  @spec text_field(keyword() | map()) :: map()
  def text_field(props \\ [])
  def text_field(props) when is_list(props), do: text_field(Map.new(props))
  def text_field(%{} = props), do: Dala.Ui.Component.build_node(:text_field, props, [])

  @spec toggle(keyword() | map()) :: map()
  def toggle(props \\ [])
  def toggle(props) when is_list(props), do: toggle(Map.new(props))
  def toggle(%{} = props), do: Dala.Ui.Component.build_node(:toggle, props, [])

  @spec slider(keyword() | map()) :: map()
  def slider(props \\ [])
  def slider(props) when is_list(props), do: slider(Map.new(props))
  def slider(%{} = props), do: Dala.Ui.Component.build_node(:slider, props, [])

  @spec switch(keyword() | map()) :: map()
  def switch(props \\ [])
  def switch(props) when is_list(props), do: switch(Map.new(props))
  def switch(%{} = props), do: Dala.Ui.Component.build_node(:switch, props, [])

  @spec checkbox(keyword() | map()) :: map()
  def checkbox(props \\ [])
  def checkbox(props) when is_list(props), do: checkbox(Map.new(props))
  def checkbox(%{} = props), do: Dala.Ui.Component.build_node(:checkbox, props, [])

  @spec radio(keyword() | map()) :: map()
  def radio(props \\ [])
  def radio(props) when is_list(props), do: radio(Map.new(props))
  def radio(%{} = props), do: Dala.Ui.Component.build_node(:radio, props, [])

  @spec chip(keyword() | map()) :: map()
  def chip(props \\ [])
  def chip(props) when is_list(props), do: chip(Map.new(props))
  def chip(%{} = props), do: Dala.Ui.Component.build_node(:chip, props, [])

  @spec segmented_button(keyword() | map()) :: map()
  def segmented_button(props \\ [])
  def segmented_button(props) when is_list(props), do: segmented_button(Map.new(props))

  def segmented_button(%{} = props),
    do: Dala.Ui.Component.build_node(:segmented_button, props, [])

  @spec date_picker(keyword() | map()) :: map()
  def date_picker(props \\ [])
  def date_picker(props) when is_list(props), do: date_picker(Map.new(props))
  def date_picker(%{} = props), do: Dala.Ui.Component.build_node(:date_picker, props, [])

  @spec time_picker(keyword() | map()) :: map()
  def time_picker(props \\ [])
  def time_picker(props) when is_list(props), do: time_picker(Map.new(props))
  def time_picker(%{} = props), do: Dala.Ui.Component.build_node(:time_picker, props, [])

  @spec search_bar(keyword() | map()) :: map()
  def search_bar(props \\ [])
  def search_bar(props) when is_list(props), do: search_bar(Map.new(props))
  def search_bar(%{} = props), do: Dala.Ui.Component.build_node(:search_bar, props, [])

  @spec dropdown_select(keyword() | map()) :: map()
  def dropdown_select(props \\ [])
  def dropdown_select(props) when is_list(props), do: dropdown_select(Map.new(props))
  def dropdown_select(%{} = props), do: Dala.Ui.Component.build_node(:dropdown_select, props, [])
end
