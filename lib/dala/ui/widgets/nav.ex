defmodule Dala.Ui.Widgets.Nav do
  @moduledoc false

  @spec tab_bar(keyword() | map()) :: map()
  def tab_bar(props \\ [])
  def tab_bar(props) when is_list(props), do: tab_bar(Map.new(props))

  def tab_bar(%{} = props) do
    %{
      type: :tab_bar,
      props: Map.take(props, [:tabs, :active_tab, :on_tab_select, :accessibility_id]),
      children: []
    }
  end

  @spec app_bar(keyword() | map()) :: map()
  def app_bar(props \\ [])
  def app_bar(props) when is_list(props), do: app_bar(Map.new(props))

  def app_bar(%{} = props) do
    %{
      type: :app_bar,
      props:
        Map.take(props, [
          :title,
          :leading_icon,
          :on_leading,
          :trailing_actions,
          :background,
          :text_color,
          :elevation,
          :accessibility_id
        ]),
      children: []
    }
  end

  @spec nav_bar(keyword() | map()) :: map()
  def nav_bar(props \\ [])
  def nav_bar(props) when is_list(props), do: nav_bar(Map.new(props))

  def nav_bar(%{} = props) do
    %{
      type: :nav_bar,
      props:
        Map.take(props, [:items, :active, :on_select, :text_color, :background, :accessibility_id]),
      children: []
    }
  end

  @spec nav_drawer(keyword() | map()) :: map()
  def nav_drawer(props \\ [])
  def nav_drawer(props) when is_list(props), do: nav_drawer(Map.new(props))

  def nav_drawer(%{} = props) do
    %{
      type: :nav_drawer,
      props:
        Map.take(props, [
          :visible,
          :on_dismiss,
          :items,
          :active,
          :on_select,
          :header,
          :background,
          :accessibility_id
        ]),
      children: []
    }
  end

  @spec nav_rail(keyword() | map()) :: map()
  def nav_rail(props \\ [])
  def nav_rail(props) when is_list(props), do: nav_rail(Map.new(props))

  def nav_rail(%{} = props) do
    %{
      type: :nav_rail,
      props:
        Map.take(props, [:items, :active, :on_select, :text_color, :background, :accessibility_id]),
      children: []
    }
  end

  @spec menu(keyword() | map()) :: map()
  def menu(props \\ [])
  def menu(props) when is_list(props), do: menu(Map.new(props))

  def menu(%{} = props) do
    %{
      type: :menu,
      props:
        Map.take(props, [
          :items,
          :visible,
          :on_dismiss,
          :on_select,
          :text_color,
          :background,
          :accessibility_id
        ]),
      children: []
    }
  end
end
