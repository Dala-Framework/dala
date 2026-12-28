defmodule VerifyApp.UiFeaturesScreen do
  @moduledoc "P1 UI features: theming, navigation, modal, events, DSL-rendered detail."
  use Dala.Screen, event_delivery: :legacy

  alias Dala.Ui.Widgets, as: W
  alias VerifyApp.UI

  def mount(_params, _session, socket) do
    {:ok, Dala.Socket.assign(socket, theme: "default", modal_visible: false, last_event: "none")}
  end

  def render(assigns) do
    UI.screen(
      "UI features",
      "Theme, navigation, modals, and events.",
      [
        UI.card([
          W.row([gap: :space_sm], [
            UI.info("Theme", assigns.theme, id: "ui-theme"),
            UI.info("Last event", assigns.last_event, id: "ui-event")
          ])
        ]),
        UI.section("Appearance"),
        UI.card([
          UI.primary_action("Dark theme", :theme_dark, id: "ui-dark"),
          UI.action("Light theme", :theme_light, id: "ui-light"),
          UI.action("Accent violet", :theme_accent, id: "ui-accent")
        ]),
        UI.section("Interactions"),
        UI.card([
          UI.action("Push detail", :push_detail, id: "ui-push-detail"),
          UI.action("Toggle modal", :toggle_modal, id: "ui-toggle-modal"),
          UI.action("Fire event", :fire_event, id: "ui-fire-event")
        ]),
        W.modal(%{visible: assigns.modal_visible, on_dismiss: :modal_dismiss}, [
          UI.card([
            W.text(
              text: "Modal content",
              text_size: :base,
              font_weight: "medium",
              text_color: :on_surface,
              accessibility_id: "ui-modal-text"
            ),
            UI.note("Dismiss to return to the screen.")
          ])
        ])
      ], id: "ui-title")
  end

  def handle_event(:theme_dark, _params, socket) do
    Dala.Theme.set(Dala.Theme.Dark)
    {:noreply, Dala.Socket.assign(socket, theme: "dark", last_event: "theme_dark")}
  end

  def handle_event(:theme_light, _params, socket) do
    Dala.Theme.set(Dala.Theme.Light)
    {:noreply, Dala.Socket.assign(socket, theme: "light", last_event: "theme_light")}
  end

  def handle_event(:theme_accent, _params, socket) do
    Dala.Theme.set_accent(:violet_500)
    {:noreply, Dala.Socket.assign(socket, theme: "accent", last_event: "theme_accent")}
  end

  def handle_event(:push_detail, _params, socket) do
    {:noreply,
     Dala.Socket.assign(socket, last_event: "push_detail")
     |> Dala.Socket.push_screen(VerifyApp.UiDetailScreen)}
  end

  def handle_event(:toggle_modal, _params, socket) do
    {:noreply,
     Dala.Socket.assign(socket,
       modal_visible: not socket.assigns.modal_visible,
       last_event: "toggle_modal"
     )}
  end

  def handle_event(:modal_dismiss, _params, socket) do
    {:noreply, Dala.Socket.assign(socket, modal_visible: false, last_event: "modal_dismiss")}
  end

  def handle_event(:fire_event, _params, socket) do
    {:noreply, Dala.Socket.assign(socket, last_event: "fired")}
  end

  def handle_event(:back, _params, socket), do: {:noreply, Dala.Socket.pop_screen(socket)}

  def handle_event(event, _params, socket),
    do: {:noreply, Dala.Socket.assign(socket, last_event: to_string(event))}

  def handle_info(_msg, socket), do: {:noreply, socket}
end
