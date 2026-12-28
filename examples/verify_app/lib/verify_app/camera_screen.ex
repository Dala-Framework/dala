defmodule VerifyApp.CameraScreen do
  @moduledoc "Simple camera permission verification screen."
  use Dala.Screen, event_delivery: :legacy

  alias VerifyApp.UI

  def mount(_params, _session, socket) do
    {:ok, Dala.Socket.assign(socket, status: "idle")}
  end

  def render(assigns) do
    UI.screen("Camera", "Permission and capture entry points.", [
      UI.card([
        UI.info("Status", assigns.status, id: "camera-status"),
        UI.primary_action("Request camera permission", :request_camera, id: "camera-request"),
        UI.action("Capture photo", :capture_photo, id: "camera-photo")
      ]),
      UI.card([
        UI.note("Tip: run this on a device or simulator with camera support.")
      ])
    ])
  end

  def handle_event(:request_camera, _params, socket) do
    {:noreply,
     Dala.Socket.assign(socket, status: inspect(Dala.Permissions.request(socket, :camera)))}
  end

  def handle_event(:capture_photo, _params, socket) do
    result =
      try do
        Dala.Hardware.Camera.capture_photo(socket)
      rescue
        e -> Exception.message(e)
      catch
        kind, reason -> {kind, reason}
      end

    {:noreply, Dala.Socket.assign(socket, status: inspect(result))}
  end

  def handle_event(:back, _params, socket), do: {:noreply, Dala.Socket.pop_screen(socket)}

  def handle_info(msg, socket) do
    {:noreply, Dala.Socket.assign(socket, status: inspect(msg))}
  end
end
