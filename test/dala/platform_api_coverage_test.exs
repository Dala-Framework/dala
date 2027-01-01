defmodule Dala.PlatformApiCoverageTest do
  use ExUnit.Case, async: false

  alias Dala.Platform.{Background, Clipboard, Linking, Location, Notify, Settings, Share}
  alias Dala.Platform.LiveView, as: DalaLiveView
  alias Dala.Platform.Permissions, as: PlatformPermissions
  alias Dala.Permissions
  alias Dala.Wakelock

  defmodule Native do
    def platform, do: Process.get({__MODULE__, :platform}, :test)
    def log(_), do: :ok

    def settings_watch(key),
      do:
        (
          Process.put({__MODULE__, :watched}, key)
          :ok
        )

    def request_permission(cap),
      do:
        (
          Process.put({__MODULE__, :requested_perm}, cap)
          :ok
        )

    def check_permission("camera"), do: Process.get({__MODULE__, :camera_granted}, true)
    def check_permission(_), do: false

    def notify_schedule(json),
      do:
        (
          Process.put({__MODULE__, :notify_schedule}, json)
          :ok
        )

    def notify_cancel(id),
      do:
        (
          Process.put({__MODULE__, :notify_cancel}, id)
          :ok
        )

    def notify_register_push,
      do:
        (
          Process.put({__MODULE__, :notify_push}, true)
          :ok
        )

    def location_get_once,
      do:
        (
          Process.put({__MODULE__, :location_once}, true)
          :ok
        )

    def location_start(opts),
      do:
        (
          Process.put({__MODULE__, :location_start}, opts)
          :ok
        )

    def location_stop,
      do:
        (
          Process.put({__MODULE__, :location_stop}, true)
          :ok
        )

    def clipboard_put(text),
      do:
        (
          Process.put({__MODULE__, :clipboard}, text)
          :ok
        )

    def clipboard_get, do: Process.get({__MODULE__, :clipboard_get}, :empty)

    def share_text(text),
      do:
        (
          Process.put({__MODULE__, :share}, text)
          :ok
        )

    def linking_open_url(url),
      do:
        (
          Process.put({__MODULE__, :open_url}, url)
          :ok
        )

    def linking_can_open(_url), do: Process.get({__MODULE__, :can_open}, true)
    def linking_initial_url, do: Process.get({__MODULE__, :initial_url}, nil)

    def background_acquire(name, title, body, owner_pid),
      do:
        (
          Process.put({__MODULE__, :bg}, {:acquire, name, title, body, owner_pid})
          {:ok, 7, :finite_task}
        )

    def background_release(lease_id),
      do:
        (
          Process.put({__MODULE__, :bg}, {:release, lease_id})
          :ok
        )

    def wakelock_enable,
      do:
        (
          Process.put({__MODULE__, :wakelock}, true)
          :ok
        )

    def wakelock_disable,
      do:
        (
          Process.put({__MODULE__, :wakelock}, false)
          :ok
        )

    def wakelock_enabled?, do: Process.get({__MODULE__, :wakelock}, false)
  end

  defmodule LVUser do
    use Dala.Platform.LiveView
  end

  test "liveview __using__ catch-all and local_url branches" do
    assert {:noreply, :socket} == LVUser.handle_event("dala_message", %{}, :socket)

    old = System.get_env("dala_LIVEVIEW_PORT")
    System.put_env("dala_LIVEVIEW_PORT", "4567")
    assert DalaLiveView.local_url("/x") == "http://127.0.0.1:4567/x"

    if old,
      do: System.put_env("dala_LIVEVIEW_PORT", old),
      else: System.delete_env("dala_LIVEVIEW_PORT")

    System.delete_env("dala_LIVEVIEW_PORT")
    prev = Application.get_env(:dala, :liveview_port)
    Application.put_env(:dala, :liveview_port, 4321)
    assert DalaLiveView.local_url() == "http://127.0.0.1:4321/"

    if prev,
      do: Application.put_env(:dala, :liveview_port, prev),
      else: Application.delete_env(:dala, :liveview_port)

    System.delete_env("dala_LIVEVIEW_PORT")
    Application.delete_env(:dala, :liveview_port)
    url = DalaLiveView.local_url("/hello")
    assert String.starts_with?(url, "http://127.0.0.1:")
    assert String.ends_with?(url, "/hello")

    assert :ok == DalaLiveView.suppress_dev_tool_warnings()
  end

  test "settings get/set/watch" do
    socket = %{}
    key = "k_#{System.unique_integer([:positive])}"
    assert nil == Settings.get(key) or is_binary(Settings.get(key)) or is_atom(Settings.get(key))
    assert Settings.set(socket, key, "v") == socket
    assert Settings.watch(socket, key, Native) == socket
    assert Process.get({Native, :watched}) == key
  end

  test "permissions module covers supported/unsupported and mappings" do
    perms = Permissions.supported_permissions()
    assert :camera in perms
    assert Permissions.supported?(:camera)
    refute Permissions.supported?(:nope)

    Process.put({Native, :camera_granted}, true)
    assert :granted == Permissions.check(:camera, Native)
    Process.put({Native, :camera_granted}, false)
    assert :denied == Permissions.check(:camera, Native)
    assert :denied == Permissions.check(:nope, Native)

    assert :ok == Permissions.request(self(), :camera, Native)
    assert_receive {:permission_result, :camera, :ok}
    assert {:error, :unsupported_permission} == Permissions.request(self(), :nope, Native)

    Enum.each(perms, fn p ->
      name = Permissions.permission_string(p)
      assert byte_size(name) > 0
      _ = Permissions.ios_plist_key(p)
      _ = Permissions.android_permission(p)
    end)

    assert Permissions.ios_plist_key(:storage) == nil
    assert Permissions.android_permission(:unknown) == nil
    assert :ok == Permissions.validate_permissions([:camera, :bluetooth])

    assert {:error, {:unsupported_permissions, [:x]}} ==
             Permissions.validate_permissions([:camera, :x])
  end

  test "platform permissions request delegates" do
    socket = %{}
    assert PlatformPermissions.request(socket, :camera, Native) == socket
    assert Process.get({Native, :requested_perm}) == :camera
  end

  test "wakelock enable/disable/toggle/enabled?" do
    assert :ok == Wakelock.enable(Native)
    assert Wakelock.enabled?(Native) == true
    assert :ok == Wakelock.disable(Native)
    assert Wakelock.enabled?(Native) == false
    assert :ok == Wakelock.toggle([enable: true], Native)
    assert Wakelock.enabled?(Native) == true
    assert :ok == Wakelock.toggle([enable: false], Native)
    assert Wakelock.enabled?(Native) == false
  end

  test "notify schedule/cancel/register_push" do
    socket = %{}

    assert Notify.schedule(socket,
             id: "n1",
             title: "T",
             body: "B",
             delay_seconds: 5,
             data: %{screen: "home"},
             native: Native
           ) == socket

    scheduled = Process.get({Native, :notify_schedule}) |> IO.iodata_to_binary()
    assert scheduled =~ "\"n1\""

    assert Notify.schedule(socket,
             id: "n2",
             title: "T2",
             body: "B2",
             at: ~U[2026-04-16 09:00:00Z],
             native: Native
           ) == socket

    assert Notify.cancel(socket, "n1", Native) == socket
    assert Process.get({Native, :notify_cancel}) == "n1"

    assert Notify.register_push(socket, Native) == socket
    assert Process.get({Native, :notify_push}) == true
  end

  test "background/clipboard/linking/location/share wrappers" do
    socket = %{}

    assert {:ok, %{id: 7, mode: :finite_task}} == Background.acquire([], Native)
    assert Process.get({Native, :bg}) == {:acquire, "Dala background task", "", "", self()}
    assert :ok == Background.release(7, Native)
    assert Process.get({Native, :bg}) == {:release, 7}

    assert Clipboard.put(socket, "hi", Native) == socket
    assert {:clipboard, _} = Clipboard.get(socket, Native)

    assert Linking.open_url(socket, "https://example.com", Native) == socket
    assert Linking.can_open?("https://example.com", Native) == true
    assert Linking.initial_url(Native) == nil

    assert Location.get_once(socket, Native) == socket
    assert Location.start(socket, [accuracy: :high], Native) == socket
    assert Location.stop(socket, Native) == socket

    assert Share.text(socket, "hello", Native) == socket
  end
end
