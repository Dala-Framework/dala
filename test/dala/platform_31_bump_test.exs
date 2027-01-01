defmodule Dala.Platform31BumpTest do
  use ExUnit.Case, async: false

  defmodule Stub do
    def background_acquire(_name, _title, _body, _owner_pid),
      do: {:ok, 31, :foreground_service}

    def background_release(_lease_id), do: :ok
    def clipboard_put(_t), do: :ok
    def clipboard_get, do: {:ok, "hi"}
    def share_text(_t), do: :ok
    def linking_open_url(_u), do: :ok
    def linking_can_open(_u), do: true
    def linking_initial_url, do: "app://x"
    def settings_watch(_k), do: :ok
    def location_get_once, do: :ok
    def location_start(_a), do: :ok
    def location_stop, do: :ok
    def notify_schedule(_p), do: :ok
    def notify_cancel(_id), do: :ok
    def notify_register_push, do: :ok
    def request_permission(_cap), do: :ok
    def wakelock_enable, do: :ok
    def wakelock_disable, do: :ok
    def wakelock_enabled?, do: true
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

  test "background/clipboard/share/linking" do
    socket = %{}

    assert Dala.Platform.Background.acquire() ==
             {:ok, %{id: 31, mode: :foreground_service}}

    assert Dala.Platform.Background.release(31) == :ok
    assert Dala.Platform.Clipboard.put(socket, "a") == socket
    assert Dala.Platform.Clipboard.get(socket) == {:clipboard, :ok, "hi"}
    assert Dala.Platform.Share.text(socket, "s") == socket
    assert Dala.Platform.Linking.open_url(socket, "https://x") == socket
    assert Dala.Platform.Linking.can_open?("https://x") == true
    assert Dala.Platform.Linking.initial_url() == "app://x"
  end

  test "settings/location/notify/permissions/wakelock" do
    socket = %{}
    assert Dala.Platform.Settings.watch(socket, "k") == socket
    _ = Dala.Platform.Settings.get("missing")
    assert Dala.Platform.Settings.set(socket, "k", 1) == socket

    assert Dala.Platform.Location.get_once(socket) == socket
    assert Dala.Platform.Location.start(socket) == socket
    assert Dala.Platform.Location.stop(socket) == socket

    assert Dala.Platform.Notify.cancel(socket, "id") == socket
    assert Dala.Platform.Notify.register_push(socket) == socket

    assert Dala.Platform.Notify.schedule(socket,
             id: "n2",
             title: "t",
             body: "b",
             delay_seconds: 1
           ) == socket

    assert Dala.Platform.Permissions.request(socket, :camera) == socket
    assert Dala.Wakelock.enable() == :ok
    assert Dala.Wakelock.disable() == :ok
    assert Dala.Wakelock.enabled?() == true
  end
end
