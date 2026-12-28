defmodule VerifyApp.UiDetailScreen do
  @moduledoc "Pushed detail screen for navigation verification."
  use Dala.Screen

  alias Dala.Ui.Widgets, as: W

  def mount(_params, _session, socket), do: {:ok, Dala.Socket.assign(socket, detail_loaded: true)}

  def render(_assigns) do
    W.column([background: :background, padding: :space_lg, gap: :space_sm], [
      W.text(text: "Detail screen", accessibility_id: "ui-detail-title"),
      W.button(background: :primary, text_color: :on_primary, text: "Back", on_tap: :back, accessibility_id: "ui-detail-back")
    ])
  end

  def handle_event(:back, _params, socket), do: {:noreply, Dala.Socket.pop_screen(socket)}
  def handle_info(_msg, socket), do: {:noreply, socket}
end
