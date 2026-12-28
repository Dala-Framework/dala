defmodule VerifyApp.CoreScreen do
  @moduledoc "P0 core runtime verification screen: state updates, events, logs."
  use Dala.Screen, event_delivery: :legacy

  require Logger

  alias Dala.Ui.Widgets, as: W

  def mount(_params, _session, socket) do
    {:ok, Dala.Socket.assign(socket, count: 0, last_action: "ready", pings: 0)}
  end

  def render(assigns) do
    W.scroll([background: :background], [
      W.column([background: :background, padding: :space_lg, gap: :space_md], [
        W.row([justify_content: :space_between, align_items: :center], [
          W.column([gap: 2], [
            W.text(
              text: "Core runtime",
              text_size: :xl,
              font_weight: "bold",
              text_color: :on_surface
            ),
            W.text(text: "State, events, and logging", text_size: :sm, text_color: :muted)
          ]),
          W.button(
            text: "Back",
            on_tap: :back,
            background: :surface,
            text_color: :on_surface,
            border_color: :border,
            border_width: 1,
            padding: :space_sm,
            accessibility_id: "core-back"
          )
        ]),
        W.box(
          [
            background: :surface,
            padding: :space_lg,
            corner_radius: 20,
            border_color: :border,
            border_width: 1
          ],
          [
            W.column([gap: :space_sm], [
              W.text(text: "Counter", text_size: :xs, text_color: :muted),
              W.text(
                text: "#{assigns.count}",
                text_size: :display,
                font_weight: "bold",
                text_color: :on_surface,
                accessibility_id: "core-count"
              ),
              W.row([gap: :space_sm], [
                stat("Last action", assigns.last_action, "core-last"),
                stat("Pings", "#{assigns.pings}", "core-pings")
              ])
            ])
          ]
        ),
        W.column([gap: :space_sm], [
          section_label("Actions"),
          action_button("Increment", :increment, :primary, :on_primary, "core-increment"),
          action_button("Decrement", :decrement, :surface, :on_surface, "core-decrement"),
          action_button("Reset", :reset, :surface, :on_surface, "core-reset"),
          action_button("Log message", :log_message, :surface, :on_surface, "core-log"),
          action_button("Send ping", :send_ping, :surface, :on_surface, "core-ping")
        ])
      ])
    ])
  end

  def handle_event(:increment, _params, socket) do
    {:noreply,
     Dala.Socket.assign(socket, count: socket.assigns.count + 1, last_action: "incremented")}
  end

  def handle_event(:decrement, _params, socket) do
    {:noreply,
     Dala.Socket.assign(socket, count: socket.assigns.count - 1, last_action: "decremented")}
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
    {:noreply,
     Dala.Socket.assign(socket, pings: socket.assigns.pings + 1, last_action: "ping_received")}
  end

  def handle_info(_msg, socket), do: {:noreply, socket}

  defp stat(label, value, id) do
    W.box(
      [
        background: :background,
        padding: :space_sm,
        corner_radius: 12,
        border_color: :border,
        border_width: 1,
        fill_width: true
      ],
      [
        W.column([gap: 2], [
          W.text(text: label, text_size: :xs, text_color: :muted),
          W.text(
            text: value,
            text_size: :sm,
            font_weight: "medium",
            text_color: :on_surface,
            accessibility_id: id
          )
        ])
      ]
    )
  end

  defp action_button(label, tag, bg, fg, id) do
    W.button(
      text: label,
      on_tap: tag,
      background: bg,
      text_color: fg,
      border_color: :border,
      border_width: 1,
      padding: :space_md,
      corner_radius: 12,
      fill_width: true,
      accessibility_id: id
    )
  end

  defp section_label(text) do
    W.text(text: text, text_size: :sm, font_weight: "semibold", text_color: :on_surface)
  end
end
