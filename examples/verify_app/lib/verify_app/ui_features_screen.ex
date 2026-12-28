defmodule VerifyApp.UiFeaturesScreen do
  @moduledoc "P1 UI features: theming, navigation, modal, events, DSL-rendered detail."
  use Dala.Screen

  alias Dala.Ui.Widgets, as: W

  def mount(_params, _session, socket) do
    {:ok, Dala.Socket.assign(socket, theme: "default", modal_visible: false, last_event: "none")}
  end

  def render(assigns) do
    W.scroll([background: :background], [
      W.column([background: :background, padding: :space_lg, gap: :space_sm], [
        W.text(text: "UI features theme=#{assigns.theme}", accessibility_id: "ui-theme"),
        W.text(text: "event=#{assigns.last_event}", accessibility_id: "ui-event"),
        W.button(background: :primary, text_color: :on_primary, text: "Dark theme", on_tap: :theme_dark, accessibility_id: "ui-dark"),
        W.button(background: :primary, text_color: :on_primary, text: "Light theme", on_tap: :theme_light, accessibility_id: "ui-light"),
        W.button(background: :primary, text_color: :on_primary, text: "Accent violet", on_tap: :theme_accent, accessibility_id: "ui-accent"),
        W.button(background: :primary, text_color: :on_primary, text: "Push detail", on_tap: :push_detail, accessibility_id: "ui-push-detail"),
        W.button(background: :primary, text_color: :on_primary, text: "Toggle modal", on_tap: :toggle_modal, accessibility_id: "ui-toggle-modal"),
        W.button(background: :primary, text_color: :on_primary, text: "Fire event", on_tap: :fire_event, accessibility_id: "ui-fire-event"),
        W.button(background: :primary, text_color: :on_primary, text: "Back", on_tap: :back, accessibility_id: "ui-back"),
        W.modal(%{visible: assigns.modal_visible, on_dismiss: :modal_dismiss}, [
          W.text(text: "Modal content", accessibility_id: "ui-modal-text")
        ])
      ])
    ])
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
    {:noreply, Dala.Socket.assign(socket, last_event: "push_detail") |> Dala.Socket.push_screen(VerifyApp.UiDetailScreen)}
  end

  def handle_event(:toggle_modal, _params, socket) do
    {:noreply, Dala.Socket.assign(socket, modal_visible: not socket.assigns.modal_visible, last_event: "toggle_modal")}
  end

  def handle_event(:modal_dismiss, _params, socket) do
    {:noreply, Dala.Socket.assign(socket, modal_visible: false, last_event: "modal_dismiss")}
  end

  def handle_event(:fire_event, _params, socket) do
    {:noreply, Dala.Socket.assign(socket, last_event: "fired")}
  end

  def handle_event(:back, _params, socket), do: {:noreply, Dala.Socket.pop_screen(socket)}
  def handle_event(event, _params, socket), do: {:noreply, Dala.Socket.assign(socket, last_event: to_string(event))}
  def handle_info(_msg, socket), do: {:noreply, socket}
end
