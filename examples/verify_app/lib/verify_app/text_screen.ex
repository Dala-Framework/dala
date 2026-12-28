defmodule VerifyApp.TextScreen do
  @moduledoc "Simple text input verification screen."
  use Dala.Screen, event_delivery: :legacy

  alias Dala.Ui.Widgets, as: W
  alias VerifyApp.UI

  def mount(_params, _session, socket),
    do: {:ok, Dala.Socket.assign(socket, value: "hello", submitted: "no")}

  def render(assigns) do
    UI.screen("Text input", "Typing, change, and submit events.", [
      UI.card([
        UI.info("Submitted", assigns.submitted, id: "text-submitted"),
        W.text_field(
          text: assigns.value,
          placeholder: "Type here...",
          on_change: :text_changed,
          on_submit: :text_submit,
          accessibility_id: "text-input"
        ),
        UI.note("Current value: #{assigns.value}", id: "text-value")
      ])
    ])
  end

  def handle_event({:change, :text_changed, value}, _params, socket) do
    {:noreply, Dala.Socket.assign(socket, value: value)}
  end

  def handle_event({:submit, :text_submit}, _params, socket) do
    {:noreply, Dala.Socket.assign(socket, submitted: socket.assigns.value)}
  end

  def handle_event(:text_submit, _params, socket) do
    {:noreply, Dala.Socket.assign(socket, submitted: socket.assigns.value)}
  end

  def handle_event(:back, _params, socket), do: {:noreply, Dala.Socket.pop_screen(socket)}
end
