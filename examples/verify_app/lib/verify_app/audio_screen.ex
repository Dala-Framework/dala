defmodule VerifyApp.AudioScreen do
  @moduledoc "Simple audio verification screen."
  use Dala.Screen, event_delivery: :legacy

  alias VerifyApp.UI

  def mount(_params, _session, socket), do: {:ok, Dala.Socket.assign(socket, status: "idle")}

  def render(assigns) do
    UI.screen("Audio", "Recording and playback controls.", [
      UI.card([
        UI.info("Status", assigns.status, id: "audio-status"),
        UI.primary_action("Start recording", :start_recording, id: "audio-start"),
        UI.action("Stop recording", :stop_recording, id: "audio-stop"),
        UI.action("Play sample", :play_sample, id: "audio-play")
      ])
    ])
  end

  def handle_event(:start_recording, _params, socket) do
    {:noreply,
     Dala.Socket.assign(socket, status: inspect(Dala.Media.Audio.start_recording(socket)))}
  end

  def handle_event(:stop_recording, _params, socket) do
    {:noreply,
     Dala.Socket.assign(socket, status: inspect(Dala.Media.Audio.stop_recording(socket)))}
  end

  def handle_event(:play_sample, _params, socket) do
    result =
      try do
        Dala.Media.Audio.play("sample.mp3")
      rescue
        e -> Exception.message(e)
      catch
        kind, reason -> {kind, reason}
      end

    {:noreply, Dala.Socket.assign(socket, status: inspect(result))}
  end

  def handle_event(:back, _params, socket), do: {:noreply, Dala.Socket.pop_screen(socket)}
  def handle_info(msg, socket), do: {:noreply, Dala.Socket.assign(socket, status: inspect(msg))}
end
