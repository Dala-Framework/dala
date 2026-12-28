defmodule VerifyApp.WebViewScreen do
  @moduledoc "Simple WebView verification screen."
  use Dala.Screen, event_delivery: :legacy

  alias Dala.Ui.Widgets, as: W
  alias VerifyApp.UI

  def mount(_params, _session, socket), do: {:ok, socket}

  def render(_assigns) do
    UI.screen("WebView", "Embedded web content surface.", [
      UI.card(
        [
          W.webview(
            url: "https://example.com",
            height: 420,
            corner_radius: 12
          )
        ],
        padding: :space_sm
      )
    ])
  end

  def handle_event(:back, _params, socket), do: {:noreply, Dala.Socket.pop_screen(socket)}
end
