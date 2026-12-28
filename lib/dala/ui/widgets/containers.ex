defmodule Dala.Ui.Widgets.Containers do
  @moduledoc false

  @spec scroll(keyword() | map(), list()) :: map()
  def scroll(props, children \\ [])
  def scroll(props, children) when is_list(props), do: scroll(Map.new(props), children)

  def scroll(%{} = props, children) when is_list(children) do
    props =
      props
      |> then(fn p ->
        cond do
          Map.has_key?(p, :direction) -> p
          Map.get(p, :horizontal) == true -> Map.put(p, :direction, :horizontal)
          true -> Map.put(p, :direction, :vertical)
        end
      end)
      |> then(fn p ->
        cond do
          Map.has_key?(p, :shows_indicator) -> p
          Map.has_key?(p, :show_indicator) -> Map.put(p, :shows_indicator, p[:show_indicator])
          true -> p
        end
      end)

    Dala.Ui.Component.build_node(:scroll, props, children)
  end

  @spec modal(keyword() | map(), list()) :: map()
  def modal(props, children \\ [])
  def modal(props, children) when is_list(props), do: modal(Map.new(props), children)

  def modal(%{} = props, children) when is_list(children),
    do: Dala.Ui.Component.build_node(:modal, props, children)

  @spec pressable(keyword() | map(), list()) :: map()
  def pressable(props, children \\ [])
  def pressable(props, children) when is_list(props), do: pressable(Map.new(props), children)

  def pressable(%{} = props, children) when is_list(children),
    do: Dala.Ui.Component.build_node(:pressable, props, children)

  @spec safe_area(keyword() | map() | list()) :: map()
  def safe_area(children_or_props \\ [])

  def safe_area([child | _] = children)
      when is_map(child) or is_binary(child) or is_atom(child) do
    Dala.Ui.Component.build_node(:safe_area, %{}, children)
  end

  def safe_area([]), do: Dala.Ui.Component.build_node(:safe_area, %{}, [])
  def safe_area(%{} = props), do: safe_area(props, [])

  @spec safe_area(keyword() | map(), list()) :: map()
  def safe_area(props, children) when is_list(props), do: safe_area(Map.new(props), children)

  def safe_area(%{} = props, children) when is_list(children),
    do: Dala.Ui.Component.build_node(:safe_area, props, children)

  @spec card(keyword() | map(), list()) :: map()
  def card(props, children \\ [])
  def card(props, children) when is_list(props), do: card(Map.new(props), children)

  def card(%{} = props, children) when is_list(children),
    do: Dala.Ui.Component.build_node(:card, props, children)

  @spec badge(keyword() | map(), list()) :: map()
  def badge(props, children \\ [])
  def badge(props, children) when is_list(props), do: badge(Map.new(props), children)

  def badge(%{} = props, children) when is_list(children),
    do: Dala.Ui.Component.build_node(:badge, props, children)

  @spec bottom_sheet(keyword() | map(), list()) :: map()
  def bottom_sheet(props, children \\ [])

  def bottom_sheet(props, children) when is_list(props),
    do: bottom_sheet(Map.new(props), children)

  def bottom_sheet(%{} = props, children) when is_list(children),
    do: Dala.Ui.Component.build_node(:bottom_sheet, props, children)

  @spec tooltip(keyword() | map(), list()) :: map()
  def tooltip(props, children \\ [])
  def tooltip(props, children) when is_list(props), do: tooltip(Map.new(props), children)

  def tooltip(%{} = props, children) when is_list(children),
    do: Dala.Ui.Component.build_node(:tooltip, props, children)

  @spec grid(keyword() | map(), list()) :: map()
  def grid(props, children \\ [])
  def grid(props, children) when is_list(props), do: grid(Map.new(props), children)

  def grid(%{} = props, children) when is_list(children),
    do: Dala.Ui.Component.build_node(:grid, props, children)

  @spec list(keyword() | map()) :: map()
  def list(props \\ [])
  def list(props) when is_list(props), do: list(Map.new(props))
  def list(%{} = props), do: Dala.Ui.Component.build_node(:list, props, [])

  @spec list_item(keyword() | map(), list()) :: map()
  def list_item(props \\ [], children \\ [])
  def list_item(props, children) when is_list(props), do: list_item(Map.new(props), children)

  def list_item(%{} = props, children) when is_list(children),
    do: Dala.Ui.Component.build_node(:list_item, props, children)

  @spec pager(keyword() | map(), list()) :: map()
  def pager(props, children \\ [])
  def pager(props, children) when is_list(props), do: pager(Map.new(props), children)

  def pager(%{} = props, children) when is_list(children),
    do: Dala.Ui.Component.build_node(:pager, props, children)

  @spec swipe_actions(keyword() | map(), list()) :: map()
  def swipe_actions(props, children \\ [])

  def swipe_actions(props, children) when is_list(props),
    do: swipe_actions(Map.new(props), children)

  def swipe_actions(%{} = props, children) when is_list(children),
    do: Dala.Ui.Component.build_node(:swipe_actions, props, children)
end
