defmodule Dala.Ui.Widgets.Extras do
  @moduledoc false

  @spec carousel(keyword() | map()) :: map()
  def carousel(props \\ [])
  def carousel(props) when is_list(props), do: carousel(Map.new(props))
  def carousel(%{} = props), do: Dala.Ui.Component.build_node(:carousel, props, [])

  @spec stepper(keyword() | map()) :: map()
  def stepper(props \\ [])
  def stepper(props) when is_list(props), do: stepper(Map.new(props))
  def stepper(%{} = props), do: Dala.Ui.Component.build_node(:stepper, props, [])

  @spec status_bar(keyword() | map()) :: map()
  def status_bar(props \\ [])
  def status_bar(props) when is_list(props), do: status_bar(Map.new(props))
  def status_bar(%{} = props), do: Dala.Ui.Component.build_node(:status_bar, props, [])

  @spec refresh_control(keyword() | map()) :: map()
  def refresh_control(props \\ [])
  def refresh_control(props) when is_list(props), do: refresh_control(Map.new(props))
  def refresh_control(%{} = props), do: Dala.Ui.Component.build_node(:refresh_control, props, [])

  @spec spacer(keyword() | map()) :: map()
  def spacer(props \\ [])
  def spacer(props) when is_list(props), do: spacer(Map.new(props))
  def spacer(%{} = props), do: Dala.Ui.Component.build_node(:spacer, props, [])

  @spec native_view(module(), keyword() | map()) :: map()
  def native_view(module, props \\ [])
  def native_view(module, props) when is_list(props), do: native_view(module, Map.new(props))

  def native_view(module, %{} = props) when is_atom(module) do
    Dala.Ui.Component.build_node(:native_view, Map.put(props, :module, module), [])
  end

  @spec snackbar(keyword() | map()) :: map()
  def snackbar(props \\ [])
  def snackbar(props) when is_list(props), do: snackbar(Map.new(props))
  def snackbar(%{} = props), do: Dala.Ui.Component.build_node(:snackbar, props, [])

  @spec fab(keyword() | map()) :: map()
  def fab(props \\ [])
  def fab(props) when is_list(props), do: fab(Map.new(props))
  def fab(%{} = props), do: Dala.Ui.Component.build_node(:fab, props, [])

  @spec icon_button(keyword() | map()) :: map()
  def icon_button(props \\ [])
  def icon_button(props) when is_list(props), do: icon_button(Map.new(props))
  def icon_button(%{} = props), do: Dala.Ui.Component.build_node(:icon_button, props, [])
end
