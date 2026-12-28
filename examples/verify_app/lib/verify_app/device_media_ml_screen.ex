defmodule VerifyApp.DeviceMediaMlScreen do
  @moduledoc "P3 verification screen: device, media, and ML surfaces."
  use Dala.Screen, event_delivery: :legacy

  alias Dala.Ui.Widgets, as: W
  alias VerifyApp.UI

  def mount(_params, _session, socket) do
    {:ok, Dala.Socket.assign(socket, result: "idle", last_check: "none")}
  end

  def render(assigns) do
    UI.screen("Device, media & ML", "Quick health checks for native capabilities.", [
      UI.card([
        W.row([gap: :space_sm], [
          UI.info("Last check", assigns.last_check, id: "device-check"),
          UI.info("Status", if(assigns.result == "idle", do: "Idle", else: "Updated"),
            id: "device-title"
          )
        ]),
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
              text: assigns.result,
              text_size: :xs,
              text_color: :muted,
              accessibility_id: "device-result"
            )
          ]
        )
      ]),
      UI.section("Checks"),
      UI.card([
        UI.primary_action("Device features", :check_device, id: "device-device"),
        UI.action("Media pipeline", :check_media, id: "device-media"),
        UI.action("ML stack", :check_ml, id: "device-ml")
      ])
    ])
  end

  def handle_event(:check_device, _params, socket) do
    result =
      safe(fn ->
        %{
          locale: Dala.Device.get_locale(),
          language: Dala.Device.get_language(),
          permissions: Dala.Permissions.all(),
          wifi: Dala.Connectivity.Wifi.current_network(),
          bluetooth: Dala.Hardware.Bluetooth.state()
        }
      end)

    assign_result(socket, "device", result)
  end

  def handle_event(:check_media, _params, socket) do
    result =
      safe(fn ->
        %{
          clock: Dala.Media.Clock.started?(),
          processor_running: Dala.Media.Processor.running?(),
          player_status: Dala.Media.Player.status(),
          subtitle_visible: Dala.Media.Subtitle.visible?()
        }
      end)

    assign_result(socket, "media", result)
  end

  def handle_event(:check_ml, _params, socket) do
    result =
      safe(fn ->
        %{
          backends: Dala.ML.available_backends(),
          vocab_size: Dala.ML.Training.Vocab.size(Dala.ML.Training.Vocab.new()),
          tensor: Dala.ML.predict(:none, Nx.tensor([1.0, 2.0, 3.0])),
          coreml_available: Dala.ML.CoreML.available?(),
          onnx_available: Dala.ML.ONNX.available?()
        }
      end)

    assign_result(socket, "ml", result)
  end

  def handle_event(:back, _params, socket), do: {:noreply, Dala.Socket.pop_screen(socket)}
  def handle_info(_msg, socket), do: {:noreply, socket}

  defp assign_result(socket, label, result) do
    {:noreply,
     Dala.Socket.assign(socket,
       last_check: label,
       result: inspect(result, limit: 20, printable_limit: 2000)
     )}
  end

  defp safe(fun) do
    fun.()
  rescue
    e -> {:error, Exception.message(e)}
  catch
    kind, reason -> {:caught, kind, reason}
  end
end
