defmodule VerifyApp.NativeProbe do
  @moduledoc "Minimal native view used to exercise the native_view component path."
  use Dala.Ui.NativeView

  def mount(props, socket) do
    {:ok, Dala.Socket.assign(socket, :label, Map.get(props, :label, "native probe"))}
  end

  def render(assigns), do: %{label: assigns.label}
end
