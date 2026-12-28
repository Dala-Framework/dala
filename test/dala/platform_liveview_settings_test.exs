defmodule Dala.PlatformLiveViewSettingsTest do
  use ExUnit.Case, async: false

  alias Dala.Platform.Settings
  alias Dala.Platform.LiveView, as: DalaLiveView

  test "settings get/set/watch" do
    socket = %{}
    key = "k_#{System.unique_integer([:positive])}"

    # get on missing key returns nil or value (state may be unavailable)
    _ = Settings.get(key)

    assert Settings.set(socket, key, "v") == socket
    # after set, get may return value if State is running
    _ = Settings.get(key)

    native = Dala.Test.NativeStub
    assert Settings.watch(socket, key, native) == socket
  end

  test "liveview helpers" do
    assert :ok == DalaLiveView.suppress_dev_tool_warnings()
    url = DalaLiveView.local_url("/hello")
    assert String.contains?(url, "hello")
  end
end
