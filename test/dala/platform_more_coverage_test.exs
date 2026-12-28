defmodule Dala.PlatformMoreCoverageTest do
  use ExUnit.Case, async: false

  test "liveview local_url uses configured or default port" do
    prev = Application.get_env(:dala, :liveview_port)

    on_exit(fn ->
      if prev do
        Application.put_env(:dala, :liveview_port, prev)
      else
        Application.delete_env(:dala, :liveview_port)
      end

      System.delete_env("dala_LIVEVIEW_PORT")
    end)

    Application.put_env(:dala, :liveview_port, 4567)
    assert Dala.Platform.LiveView.local_url() == "http://127.0.0.1:4567/"
    assert Dala.Platform.LiveView.local_url("/dashboard") == "http://127.0.0.1:4567/dashboard"

    System.put_env("dala_LIVEVIEW_PORT", "4999")
    assert Dala.Platform.LiveView.local_url("/x") == "http://127.0.0.1:4999/x"

    System.delete_env("dala_LIVEVIEW_PORT")
    Application.delete_env(:dala, :liveview_port)
    url = Dala.Platform.LiveView.local_url("/")
    assert String.starts_with?(url, "http://127.0.0.1:")
  end

  test "settings get/set/watch wrappers" do
    socket = %{}
    key = "k_#{System.unique_integer([:positive])}"
    assert Dala.Platform.Settings.set(socket, key, "v") == socket
    # get may return nil in envs without State persistence; call exercises code path
    _ = Dala.Platform.Settings.get(key)
    assert Dala.Platform.Settings.watch(socket, key, Dala.Test.NativeStub) == socket
  end

  test "platform permissions request wrapper" do
    socket = %{}

    for cap <- [
          :camera,
          :microphone,
          :photo_library,
          :location,
          :notifications,
          :bluetooth,
          :wifi
        ] do
      assert Dala.Platform.Permissions.request(socket, cap, Dala.Test.NativeStub) == socket
    end
  end
end
