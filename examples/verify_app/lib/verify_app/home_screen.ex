defmodule VerifyApp.HomeScreen do
  @moduledoc "Template-style home screen."
  use Dala.Screen, event_delivery: :legacy

  alias Dala.Ui.Widgets, as: W
  alias VerifyApp.UI

  def mount(_params, _session, socket), do: {:ok, Dala.Socket.assign(socket, count: 0)}

  def render(assigns) do
    UI.screen(
      "Template home",
      "A clean starter screen pattern.",
      [
        UI.card([
          UI.note("Counter"),
          W.text(
            text: "#{assigns.count}",
            text_size: :display,
            font_weight: "bold",
            text_color: :on_surface,
            accessibility_id: "count-label"
          ),
          W.row([gap: :space_sm], [
            W.button(
              text: "Increment",
              on_tap: :increment,
              background: :primary,
              text_color: :on_primary,
              padding: :space_md,
              corner_radius: 12,
              fill_width: true,
              accessibility_id: "increment-btn"
            ),
            W.button(
              text: "Decrement",
              on_tap: :decrement,
              background: :surface,
              text_color: :on_surface,
              border_color: :border,
              border_width: 1,
              padding: :space_md,
              corner_radius: 12,
              fill_width: true,
              accessibility_id: "decrement-btn"
            )
          ])
        ]),
        UI.section("Explore"),
        UI.card([
          UI.action("View list", :open_list, id: "list-btn"),
          UI.action("Open text screen", :open_text, id: "text-btn"),
          UI.action("Open dice (DSL)", :open_dice, id: "dice-btn")
        ])
      ], back: false)
  end

  def handle_event(:increment, _params, socket),
    do: {:noreply, Dala.Socket.assign(socket, count: socket.assigns.count + 1)}

  def handle_event(:decrement, _params, socket),
    do: {:noreply, Dala.Socket.assign(socket, count: socket.assigns.count - 1)}

  def handle_event(:open_list, _params, socket),
    do: {:noreply, Dala.Socket.push_screen(socket, VerifyApp.ListScreen)}

  def handle_event(:open_text, _params, socket),
    do: {:noreply, Dala.Socket.push_screen(socket, VerifyApp.TextScreen)}

  def handle_event(:open_dice, _params, socket),
    do: {:noreply, Dala.Socket.push_screen(socket, VerifyApp.DiceScreen)}
end
