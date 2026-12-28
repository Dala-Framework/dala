defmodule Dala.Ui.ComponentParityTest do
  use ExUnit.Case, async: true

  alias Dala.Ui.Component
  alias Dala.Ui.Widgets

  test "every registered component has a widget constructor" do
    _ = Code.ensure_loaded!(Widgets)

    missing =
      Component.components()
      |> Map.keys()
      |> Enum.reject(fn name ->
        Enum.any?(0..2, &function_exported?(Widgets, name, &1))
      end)

    assert missing == []
  end

  test "declared props survive widget construction or are transformed" do
    for {name, comp} <- Enum.sort(Component.components()) do
      props = Map.new(comp.props, fn prop -> {prop, sample_value(prop)} end)

      node =
        case comp.category do
          :container -> apply(Widgets, name, [props, []])
          :leaf -> build_leaf(name, props)
        end

      assert node.type == comp.type

      for prop <- comp.props do
        cond do
          Map.has_key?(node.props, prop) ->
            :ok

          # intentional aliases/transforms
          name == :list and prop == :data ->
            assert Map.has_key?(node.props, :items)

          name in [:image, :video] and prop == :source ->
            assert Map.has_key?(node.props, :src)

          name == :webview and prop == :source ->
            assert Map.has_key?(node.props, :url)

          name == :spacer and prop == :size ->
            assert Map.has_key?(node.props, :fixed_size)

          true ->
            flunk("#{inspect(name)} dropped declared prop #{inspect(prop)}")
        end
      end
    end
  end

  defp build_leaf(:native_view, props),
    do: Widgets.native_view(Map.get(props, :module, MyApp.Chart), props)

  defp build_leaf(name, props), do: apply(Widgets, name, [props])

  defp sample_value(prop)
       when prop in [
              :width,
              :height,
              :min_width,
              :min_height,
              :max_width,
              :max_height,
              :padding,
              :gap,
              :spacing,
              :corner_radius,
              :elevation,
              :text_size,
              :line_height,
              :letter_spacing,
              :thickness,
              :fixed_size,
              :size,
              :count,
              :index,
              :duration,
              :delay,
              :columns,
              :row_gap,
              :max_length,
              :min_lines,
              :max_lines,
              :current,
              :progress,
              :min_value,
              :max_value,
              :step
            ],
       do: 1

  defp sample_value(prop)
       when prop in [
              :value,
              :visible,
              :disabled,
              :enabled,
              :selected,
              :secure,
              :selectable,
              :italic,
              :fill_width,
              :fill_height,
              :scrollable,
              :show_url,
              :shows_indicator,
              :show_indicator,
              :horizontal,
              :paging,
              :loop,
              :autoplay,
              :muted,
              :controls,
              :drag_indicator,
              :refreshing,
              :hidden,
              :animate,
              :indeterminate,
              :underline,
              :separator,
              :scroll
            ],
       do: true

  defp sample_value(:id), do: :sample
  defp sample_value(:module), do: MyApp.Chart
  defp sample_value(:items), do: []
  defp sample_value(:data), do: []
  defp sample_value(:tabs), do: []
  defp sample_value(:segments), do: []
  defp sample_value(:options), do: []
  defp sample_value(:steps), do: ["A"]
  defp sample_value(:spans), do: []
  defp sample_value(:leading_actions), do: []
  defp sample_value(:trailing_actions), do: []
  defp sample_value(:edges), do: [:top]
  defp sample_value(:props), do: %{}
  defp sample_value(:on_tap), do: :tap
  defp sample_value(:on_change), do: :change
  defp sample_value(:on_toggle), do: :toggle
  defp sample_value(:on_select), do: :select
  defp sample_value(:on_submit), do: :submit
  defp sample_value(_), do: "x"
end
