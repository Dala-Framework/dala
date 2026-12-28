defmodule VerifyApp.CoreScreen do
  @moduledoc "P0 core runtime verification screen: state updates, events, logs."
  use Dala.Screen

  require Logger

  alias Dala.Ui.Widgets, as: W

  def mount(_params, _session, socket) do
    {:ok, Dala.Socket.assign(socket, count: 0, last_action: "ready", pings: 0)}
  end

  def render(assigns) do
    W.scroll([background: :background], [
      W.column([background: :background, padding: :space_lg, gap: :space_sm], [
        W.text(text: "Core counter: #{assigns.count}", accessibility_id: "core-count"),
        W.text(text: "last: #{assigns.last_action}", accessibility_id: "core-last"),
        W.text(text: "pings: #{assigns.pings}", accessibility_id: "core-pings"),
        W.button(background: :primary, text_color: :on_primary, text: "Increment", on_tap: :increment, accessibility_id: "core-increment"),
        W.button(background: :primary, text_color: :on_primary, text: "Decrement", on_tap: :decrement, accessibility_id: "core-decrement"),
        W.button(background: :primary, text_color: :on_primary, text: "Reset", on_tap: :reset, accessibility_id: "core-reset"),
        W.button(background: :primary, text_color: :on_primary, text: "Log Message", on_tap: :log_message, accessibility_id: "core-log"),
        W.button(background: :primary, text_color: :on_primary, text: "Send Ping", on_tap: :send_ping, accessibility_id: "core-ping"),
        W.button(background: :primary, text_color: :on_primary, text: "Back", on_tap: :back, accessibility_id: "core-back")
      ])
    ])
  end

  def handle_event(:increment, _params, socket) do
    {:noreply, Dala.Socket.assign(socket, count: socket.assigns.count + 1, last_action: "incremented")}
  end

  def handle_event(:decrement, _params, socket) do
    {:noreply, Dala.Socket.assign(socket, count: socket.assigns.count - 1, last_action: "decremented")}
  end

  def handle_event(:reset, _params, socket) do
    {:noreply, Dala.Socket.assign(socket, count: 0, last_action: "reset")}
  end

  def handle_event(:log_message, _params, socket) do
    Logger.info("verify_app core log message")
    {:noreply, Dala.Socket.assign(socket, last_action: "logged")}
  end

  def handle_event(:send_ping, _params, socket) do
    send(self(), {:core_ping, System.monotonic_time(:millisecond)})
    {:noreply, Dala.Socket.assign(socket, last_action: "ping_sent")}
  end

  def handle_event(:back, _params, socket), do: {:noreply, Dala.Socket.pop_screen(socket)}

  def handle_info({:core_ping, _ts}, socket) do
    {:noreply, Dala.Socket.assign(socket, pings: socket.assigns.pings + 1, last_action: "ping_received")}
  end

  def handle_info(_msg, socket), do: {:noreply, socket}
end
