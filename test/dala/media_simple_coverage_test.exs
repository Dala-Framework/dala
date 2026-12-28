defmodule Dala.MediaSimpleCoverageTest do
  use ExUnit.Case, async: false

  defmodule Stub do
    def camera_capture_photo(_q), do: :ok
    def camera_capture_video(_d), do: :ok
    def camera_start_preview(_json), do: :ok
    def camera_stop_preview, do: :ok
    def photos_pick(_max, _types), do: :ok
    def audio_start_recording(_json), do: :ok
    def audio_stop_recording, do: :ok
    def audio_play(_path, _json), do: :ok
    def audio_stop_playback, do: :ok
    def audio_set_volume(_v), do: :ok
  end

  setup do
    prev = Application.get_env(:dala, :native_module)
    Application.put_env(:dala, :native_module, Stub)

    on_exit(fn ->
      if prev,
        do: Application.put_env(:dala, :native_module, prev),
        else: Application.delete_env(:dala, :native_module)
    end)

    :ok
  end

  test "camera/photos/audio wrappers" do
    socket = %{}
    assert Dala.Media.Camera.capture_photo(socket) == socket
    assert Dala.Media.Camera.capture_photo(socket, quality: :low) == socket
    assert Dala.Media.Camera.capture_video(socket) == socket
    assert Dala.Media.Camera.capture_video(socket, max_duration: 10) == socket
    assert Dala.Media.Camera.start_preview(socket) == socket
    assert Dala.Media.Camera.start_preview(socket, facing: :front) == socket
    assert Dala.Media.Camera.stop_preview(socket) == socket

    assert Dala.Media.Photos.pick(socket) == socket
    assert Dala.Media.Photos.pick(socket, max: 2, types: [:image, :video]) == socket

    assert Dala.Media.Audio.start_recording(socket) == socket
    assert Dala.Media.Audio.start_recording(socket, format: :wav, quality: :high) == socket
    assert Dala.Media.Audio.stop_recording(socket) == socket
    assert Dala.Media.Audio.play(socket, "/tmp/a.m4a") == socket
    assert Dala.Media.Audio.play(socket, "/tmp/a.m4a", loop: true, volume: 0.5) == socket
    assert Dala.Media.Audio.stop_playback(socket) == socket
    assert Dala.Media.Audio.set_volume(socket, 0.7) == socket

    assert Dala.Media.Audio.recording_opts(format: :wav, quality: :low) == %{
             "format" => "wav",
             "quality" => "low"
           }

    assert Dala.Media.Audio.play_opts(loop: true, volume: 0.5) == %{
             "loop" => true,
             "volume" => 0.5
           }
  end
end
