defmodule VerifyApp.DeviceMediaMlScreen do
  @moduledoc "P3 verification screen: hardware, media, and ML fallbacks."
  use Dala.Screen

  alias Dala.Ui.Widgets, as: W

  def mount(_params, _session, socket) do
    {:ok, Dala.Socket.assign(socket, result: "idle", last_check: "none")}
  end

  def render(assigns) do
    W.scroll([background: :background], [
      W.column([background: :background, padding: :space_lg, gap: :space_sm], [
        W.text(text: "Device/Media/ML result", text_size: :lg, accessibility_id: "device-title"),
        W.text(text: "check=#{assigns.last_check}", text_size: :sm, text_color: :primary, accessibility_id: "device-check"),
        W.text(text: assigns.result, text_size: :xs, text_color: :muted, accessibility_id: "device-result"),
        W.button(background: :primary, text_color: :on_primary, text: "Check Hardware", on_tap: :check_hardware, accessibility_id: "device-hardware"),
        W.button(background: :primary, text_color: :on_primary, text: "Check Media", on_tap: :check_media, accessibility_id: "device-media"),
        W.button(background: :primary, text_color: :on_primary, text: "Check ML/GPU", on_tap: :check_ml, accessibility_id: "device-ml"),
        W.button(background: :primary, text_color: :on_primary, text: "Back", on_tap: :back, accessibility_id: "device-back")
      ])
    ])
  end

  def handle_event(:check_hardware, _params, socket) do
    result = safe(fn ->
      %{
        bluetooth: Dala.Hardware.Bluetooth.state(),
        wifi: Dala.Connectivity.Wifi.current_network(),
        nfc: Dala.Hardware.NFC.available?(),
        wakelock_before: Dala.Wakelock.enabled?(),
        wakelock_enable: Dala.Wakelock.enable(),
        wakelock_after: Dala.Wakelock.enabled?(),
        wakelock_disable: Dala.Wakelock.disable()
      }
    end)
    assign_result(socket, "hardware", result)
  end

  def handle_event(:check_media, _params, socket) do
    result = safe(fn ->
      pipeline = Dala.Media.Gpu.Processor.start_pipeline(16, 16)
      stop =
        case pipeline do
          %{} = ctx -> Dala.Media.Gpu.Processor.stop_pipeline(ctx)
          other -> {:skipped, other}
        end
      %{gpu_pipeline: if(match?(%{}, pipeline), do: :started, else: pipeline), stop_pipeline: stop}
    end)
    assign_result(socket, "media", result)
  end

  def handle_event(:check_ml, _params, socket) do
    result = safe(fn ->
      %{
        status: Dala.ML.status(),
        setup: Dala.ML.setup(),
        backends: Dala.ML.available_backends(),
        gpu_available: Dala.Gpu.Compute.available?(),
        gpu_info: Dala.Gpu.Compute.device_info()
      }
    end)
    assign_result(socket, "ml", result)
  end

  def handle_event(:back, _params, socket), do: {:noreply, Dala.Socket.pop_screen(socket)}
  def handle_info(_msg, socket), do: {:noreply, socket}

  defp assign_result(socket, label, result) do
    {:noreply, Dala.Socket.assign(socket, last_check: label, result: inspect(result, limit: 30, printable_limit: 2000))}
  end

  defp safe(fun) do
    fun.()
  rescue
    e -> {:error, Exception.message(e)}
  catch
    kind, reason -> {:caught, kind, reason}
  end
end
