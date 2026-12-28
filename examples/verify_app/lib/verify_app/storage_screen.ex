defmodule VerifyApp.StorageScreen do
  @moduledoc "Simple storage verification screen."
  use Dala.Screen, event_delivery: :legacy

  alias Dala.Ui.Widgets, as: W
  alias VerifyApp.UI

  @key {:documents, "demo.txt"}

  def mount(_params, _session, socket) do
    value =
      case Dala.Storage.read_text(@key) do
        {:ok, text} -> text
        _ -> "saved value"
      end

    {:ok, Dala.Socket.assign(socket, saved: value, status: "ready")}
  end

  def render(assigns) do
    UI.screen("Storage", "Read and write a small local file.", [
      UI.card([
        UI.info("Status", assigns.status, id: "storage-status"),
        W.box(
          [
            background: :background,
            padding: :space_sm,
            corner_radius: 12,
            border_color: :border,
            border_width: 1
          ],
          [
            W.text(
              text: "Value: #{assigns.saved}",
              accessibility_id: "storage-value",
              text_color: :on_surface
            )
          ]
        ),
        UI.primary_action("Save", :save, id: "storage-save"),
        UI.action("Load", :load, id: "storage-load")
      ])
    ])
  end

  def handle_event(:save, _params, socket) do
    case Dala.Storage.write_text(@key, socket.assigns.saved) do
      :ok -> {:noreply, Dala.Socket.assign(socket, status: "saved")}
      other -> {:noreply, Dala.Socket.assign(socket, status: inspect(other))}
    end
  end

  def handle_event(:load, _params, socket) do
    case Dala.Storage.read_text(@key) do
      {:ok, text} -> {:noreply, Dala.Socket.assign(socket, saved: text, status: "loaded")}
      other -> {:noreply, Dala.Socket.assign(socket, status: inspect(other))}
    end
  end

  def handle_event(:back, _params, socket), do: {:noreply, Dala.Socket.pop_screen(socket)}
end
