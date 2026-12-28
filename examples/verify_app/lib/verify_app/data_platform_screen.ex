defmodule VerifyApp.DataPlatformScreen do
  @moduledoc "P2 verification screen: storage, setup, platform, message bus, plugins."
  use Dala.Screen

  alias Dala.Ui.Widgets, as: W

  def mount(_params, _session, socket) do
    {:ok, Dala.Socket.assign(socket, result: "idle", last_check: "none")}
  end

  def render(assigns) do
    W.scroll([background: :background], [
      W.column([background: :background, padding: :space_lg, gap: :space_sm], [
        W.text(text: "Data/Platform result", text_size: :lg, accessibility_id: "data-title"),
        W.text(text: "check=#{assigns.last_check}", text_size: :sm, text_color: :primary, accessibility_id: "data-check"),
        W.text(text: assigns.result, text_size: :xs, text_color: :muted, accessibility_id: "data-result"),
        W.button(background: :primary, text_color: :on_primary, text: "Check Storage", on_tap: :check_storage, accessibility_id: "data-storage"),
        W.button(background: :primary, text_color: :on_primary, text: "Check Setup", on_tap: :check_setup, accessibility_id: "data-setup"),
        W.button(background: :primary, text_color: :on_primary, text: "Check Platform APIs", on_tap: :check_platform, accessibility_id: "data-platform"),
        W.button(background: :primary, text_color: :on_primary, text: "Check Message Bus", on_tap: :check_message, accessibility_id: "data-message"),
        W.button(background: :primary, text_color: :on_primary, text: "Check Plugins", on_tap: :check_plugins, accessibility_id: "data-plugins"),
        W.button(background: :primary, text_color: :on_primary, text: "Back", on_tap: :back, accessibility_id: "data-back")
      ])
    ])
  end

  def handle_event(:check_storage, _params, socket) do
    result = safe(fn ->
      locations = Enum.map([:temp, :documents, :cache, :app_support], fn loc ->
        {loc, Dala.Storage.resolve_dir(loc)}
      end)
      write = Dala.Storage.write_text({:documents, "verify_notes.txt"}, "verify-storage")
      read = Dala.Storage.read_text({:documents, "verify_notes.txt"})
      del = Dala.Storage.delete({:documents, "verify_notes.txt"})
      invalid = Dala.Storage.resolve_path(:documents, "../escape")
      %{locations: locations, write: write, read: read, delete: del, invalid_path: invalid}
    end)
    assign_result(socket, "storage", result)
  end

  def handle_event(:check_setup, _params, socket) do
    result = safe(fn ->
      %{
        requirements: Dala.Setup.requirements(:all),
        check: Dala.Setup.check(:all, scope: :runtime),
        diagnostic: Dala.Setup.diagnostic()
      }
    end)
    assign_result(socket, "setup", result)
  end

  def handle_event(:check_platform, _params, socket) do
    result = safe(fn ->
      Dala.Platform.State.put(:verify_state_key, "verify_state_value")
      state_value = Dala.Platform.State.get(:verify_state_key)
      socket = Dala.Platform.Settings.set(socket, "verify_setting_key", "verify_setting_value")
      setting_value = Dala.Platform.Settings.get("verify_setting_key")
      clip = Dala.Platform.Clipboard.get(socket)
      %{state: state_value, setting: setting_value, clipboard: clip}
    end)
    assign_result(socket, "platform", result)
  end

  def handle_event(:check_message, _params, socket) do
    result = safe(fn ->
      built =
        Dala.Message.new(
          kind: :dispatch,
          source: [kind: :service, id: VerifyApp.DataPlatformScreen],
          channel: {:verify, :bus},
          event: :ping,
          payload: %{ok: true}
        )

      case built do
        {:ok, msg} ->
          delivery = Dala.Message.dispatch(self(), msg)
          %{built: :ok, valid: Dala.Message.validate(msg), dispatch: delivery}

        {:error, reason} ->
          %{built: {:error, reason}}
      end
    end)
    assign_result(socket, "message_bus", result)
  end

  def handle_event(:check_plugins, _params, socket) do
    result = safe(fn ->
      %{
        plugins: Dala.Plugin.Registry.list_plugins(),
        components: Dala.Plugin.Registry.list_components(),
        capabilities: Dala.Plugin.Registry.list_capabilities()
      }
    end)
    assign_result(socket, "plugins", result)
  end

  def handle_event(:back, _params, socket), do: {:noreply, Dala.Socket.pop_screen(socket)}

  def handle_info({:dala_message, msg}, socket) do
    {:noreply, Dala.Socket.assign(socket, result: "received envelope: #{inspect(msg.event)}")}
  end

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
