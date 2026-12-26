defmodule Dala.Ui.Widgets.Extras do
  @moduledoc false

  @spec carousel(keyword() | map()) :: map()
  def carousel(props \\ [])
  def carousel(props) when is_list(props), do: carousel(Map.new(props))

  def carousel(%{} = props) do
    %{
      type: :carousel,
      props:
        Map.take(props, [
          :data,
          :id,
          :items,
          :on_page_change,
          :loop,
          :autoplay,
          :autoplay_interval,
          :peek,
          :accessibility_id
        ]),
      children: []
    }
  end

  @spec stepper(keyword() | map()) :: map()
  def stepper(props \\ [])
  def stepper(props) when is_list(props), do: stepper(Map.new(props))

  def stepper(%{} = props) do
    %{
      type: :stepper,
      props:
        Map.take(props, [
          :steps,
          :current,
          :color,
          :connector_color,
          :completed_icon,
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

  @spec status_bar(keyword() | map()) :: map()
  def status_bar(props \\ [])
  def status_bar(props) when is_list(props), do: status_bar(Map.new(props))

  def status_bar(%{} = props) do
    %{
      type: :status_bar,
      props: Map.take(props, [:bar_style, :hidden, :background, :accessibility_id]),
      children: []
    }
  end

  @spec refresh_control(keyword() | map()) :: map()
  def refresh_control(props \\ [])
  def refresh_control(props) when is_list(props), do: refresh_control(Map.new(props))

  def refresh_control(%{} = props) do
    %{
      type: :refresh_control,
      props: Map.take(props, [:on_refresh, :refreshing, :tint_color, :accessibility_id]),
      children: []
    }
  end

  @spec spacer(keyword() | map()) :: map()
  def spacer(props \\ [])
  def spacer(props) when is_list(props), do: spacer(Map.new(props))

  def spacer(%{} = props) do
    # Native side reads "fixed_size" from props
    props = Map.put(props, :fixed_size, Map.get(props, :size))

    %{
      type: :spacer,
      props: Map.take(props, [:fixed_size, :size]),
      children: []
    }
  end

  @spec native_view(module(), keyword() | map()) :: map()
  def native_view(module, props \\ [])
  def native_view(module, props) when is_list(props), do: native_view(module, Map.new(props))

  def native_view(module, %{} = props) when is_atom(module) do
    %{type: :native_view, props: Map.put(props, :module, module), children: []}
  end

  @spec snackbar(keyword() | map()) :: map()
  def snackbar(props \\ [])
  def snackbar(props) when is_list(props), do: snackbar(Map.new(props))

  def snackbar(%{} = props) do
    %{
      type: :snackbar,
      props:
        Map.take(props, [
          :message,
          :action_label,
          :on_action,
          :duration,
          :visible,
          :text_color,
          :background,
          :accessibility_id
        ]),
      children: []
    }
  end

  @spec fab(keyword() | map()) :: map()
  def fab(props \\ [])
  def fab(props) when is_list(props), do: fab(Map.new(props))

  def fab(%{} = props) do
    %{
      type: :fab,
      props:
        Map.take(props, [
          :icon,
          :on_tap,
          :text,
          :background,
          :color,
          :text_color,
          :corner_radius,
          :elevation,
          :accessibility_id
        ]),
      children: []
    }
  end

  @spec icon_button(keyword() | map()) :: map()
  def icon_button(props \\ [])
  def icon_button(props) when is_list(props), do: icon_button(Map.new(props))

  def icon_button(%{} = props) do
    %{
      type: :icon_button,
      props:
        Map.take(props, [
          :icon,
          :on_tap,
          :selected,
          :enabled,
          :color,
          :text_color,
          :background,
          :size,
          :disabled,
          :accessibility_id
        ]),
      children: []
    }
  end
end
