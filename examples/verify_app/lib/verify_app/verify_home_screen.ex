defmodule VerifyApp.VerifyHomeScreen do
  @moduledoc "Home screen linking to each verification tier."
  use Dala.Screen

  alias Dala.Ui.Widgets, as: W

  def mount(_params, _session, socket), do: {:ok, Dala.Socket.assign(socket, opened: "none")}

  def render(assigns) do
    W.scroll([background: :background], [
      W.column([background: :background, padding: :space_lg, gap: :space_sm], [
        W.text(text: "Dala Verify App", text_size: :xl, text_color: :on_surface, accessibility_id: "verify-title"),
        W.text(text: "opened: #{assigns.opened}", text_size: :sm, text_color: :muted, accessibility_id: "verify-opened"),
        button("P0 Core", :open_core),
        button("P1 UI Gallery (58 components)", :open_gallery),
        button("P1 UI Features", :open_ui),
        button("P2 Data & Platform", :open_data),
        button("P3 Device / Media / ML", :open_device),
        button("Template Home", :open_template_home),
        button("Text Input", :open_text),
        button("Storage (template)", :open_storage),
        button("Camera (template)", :open_camera),
        button("Audio (template)", :open_audio),
        button("Dice (DSL template)", :open_dice)
      ])
    ])
  end

  def handle_event(:open_core, _params, socket), do: push(socket, :open_core, VerifyApp.CoreScreen)
  def handle_event(:open_gallery, _params, socket), do: push(socket, :open_gallery, VerifyApp.GalleryScreen)
  def handle_event(:open_ui, _params, socket), do: push(socket, :open_ui, VerifyApp.UiFeaturesScreen)
  def handle_event(:open_data, _params, socket), do: push(socket, :open_data, VerifyApp.DataPlatformScreen)
  def handle_event(:open_device, _params, socket), do: push(socket, :open_device, VerifyApp.DeviceMediaMlScreen)
  def handle_event(:open_template_home, _params, socket), do: push(socket, :open_template_home, VerifyApp.HomeScreen)
  def handle_event(:open_text, _params, socket), do: push(socket, :open_text, VerifyApp.TextScreen)
  def handle_event(:open_storage, _params, socket), do: push(socket, :open_storage, VerifyApp.StorageScreen)
  def handle_event(:open_camera, _params, socket), do: push(socket, :open_camera, VerifyApp.CameraScreen)
  def handle_event(:open_audio, _params, socket), do: push(socket, :open_audio, VerifyApp.AudioScreen)
  def handle_event(:open_dice, _params, socket), do: push(socket, :open_dice, VerifyApp.DiceScreen)

  defp push(socket, tag, module) do
    {:noreply, socket |> Dala.Socket.assign(:opened, to_string(tag)) |> Dala.Socket.push_screen(module)}
  end

  defp button(label, tag) do
    W.button(text: label, background: :primary, text_color: :on_primary, padding: :space_sm, fill_width: true, on_tap: tag)
  end
end
