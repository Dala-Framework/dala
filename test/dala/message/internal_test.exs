defmodule Dala.Message.InternalTest do
  use ExUnit.Case, async: false

  alias Dala.Message
  alias Dala.Message.Internal

  defmodule MockNif do
    def clear_taps, do: :ok
    def set_transition(_transition), do: :ok
    def set_root_binary(_data), do: :ok
    def apply_patches(_data), do: :ok
    def register_tap(_target), do: 0
    def take_launch_notification, do: :none
  end

  defmodule RenderScreen do
    use Dala.Screen, event_delivery: :legacy

    def mount(params, _session, socket) do
      {:ok, Dala.Socket.assign(socket, :parent, params[:parent])}
    end

    def render(assigns) do
      send(assigns.parent, :rendered)
      %{type: :column, props: %{}, children: []}
    end

    def handle_info(_message, socket), do: {:noreply, socket}
  end

  defmodule RecordingScreen do
    use Dala.Screen, event_delivery: :legacy

    def mount(params, _session, socket) do
      {:ok, Dala.Socket.assign(socket, :parent, params[:parent])}
    end

    def render(_assigns), do: %{type: :column, props: %{}, children: []}

    def handle_info(message, socket) do
      send(socket.assigns.parent, {:user_got, self(), message})
      {:noreply, socket}
    end
  end

  defmodule EnvelopeRecordingScreen do
    use Dala.Screen, event_delivery: :legacy, message_delivery: :envelope

    def mount(params, _session, socket) do
      {:ok, Dala.Socket.assign(socket, :parent, params[:parent])}
    end

    def render(_assigns), do: %{type: :column, props: %{}, children: []}

    def handle_info(message, socket) do
      send(socket.assigns.parent, {:user_got, self(), message})
      {:noreply, socket}
    end
  end

  test "constructors pin the documented internal message shapes" do
    assert Internal.component_changed(:widget, SomeModule) ==
             {:component_changed, :widget, SomeModule}

    assert Internal.back() == {:dala, :back}
    assert Internal.launch_notification("{}") == {:dala_launch_notification, "{}"}

    assert Internal.file_result("camera", "photo", "[]") ==
             {:dala_file_result, "camera", "photo", "[]"}

    assert Internal.hot_reload() == :__dala_hot_reload__
    assert Internal.screen_lifecycle(:resumed) == {:dala_screen_lifecycle, :resumed, nil}

    assert Internal.screen_lifecycle(:paused, %{at: 1}) ==
             {:dala_screen_lifecycle, :paused, %{at: 1}}
  end

  test "internal messages adapt to internal envelopes for tracing" do
    assert {:ok, %Message{} = msg} = Internal.envelope(Internal.component_changed(:c, Mod))
    assert msg.kind == :internal
    assert msg.channel == {:internal, :component}
    assert msg.event == :changed
    assert msg.payload == %{id: :c, module: Mod}

    assert {:ok, %Message{channel: {:internal, :screen}, event: :back}} =
             Internal.envelope(Internal.back())

    assert {:ok, %Message{channel: {:internal, :notification}, event: :launch_notification}} =
             Internal.envelope(Internal.launch_notification("{}"))

    assert {:ok, %Message{channel: {:internal, :hot_reload}, event: :hot_reload}} =
             Internal.envelope(Internal.hot_reload())

    assert {:ok, %Message{channel: {:internal, :screen}, event: :paused, payload: %{at: 1}}} =
             Internal.envelope(Internal.screen_lifecycle(:paused, %{at: 1}))

    assert :passthrough == Internal.envelope(:ordinary_message)
    assert :passthrough == Internal.envelope(Internal.screen_lifecycle("not_an_atom"))
  end

  test "internal file result adapter uses existing atoms only" do
    unknown = "dala_internal_unknown_event_#{System.unique_integer([:positive])}"

    assert {:ok, %Message{channel: {:internal, :file_result}, event: :unknown}} =
             Internal.envelope(Internal.file_result(unknown, "photo", "[]"))

    assert_raise ArgumentError, fn -> String.to_existing_atom(unknown) end
  end

  test "internal messages stay internal and wrappers decode to user-facing messages" do
    start_supervised!(Dala.Screen.Manager)
    {:ok, legacy} = Dala.Screen.start_link(RecordingScreen, %{parent: self()})
    {:ok, envelope} = Dala.Screen.start_link(EnvelopeRecordingScreen, %{parent: self()})

    on_exit(fn ->
      for pid <- [legacy, envelope] do
        if Process.alive?(pid), do: GenServer.stop(pid, :normal)
      end
    end)

    for pid <- [legacy, envelope] do
      send(pid, Internal.component_changed(:c, Mod))
      send(pid, Internal.back())
    end

    refute_receive {:user_got, _, _}, 100

    send(legacy, Internal.file_result("camera", "photo", ~s([{"path":"/tmp/p.jpg"}])))
    assert_receive {:user_got, ^legacy, {:camera, :photo, %{path: "/tmp/p.jpg"}}}, 500

    send(envelope, Internal.file_result("camera", "photo", ~s([{"path":"/tmp/p.jpg"}])))
    assert_receive {:user_got, ^envelope, {:dala_message, %Message{kind: :platform} = msg}}, 500
    assert msg.channel == {:platform, :camera}
    refute_receive {:user_got, ^envelope, {:dala_message, %Message{kind: :internal}}}, 50
    refute_receive {:user_got, ^legacy, {:dala_file_result, _, _, _}}, 50
  end

  test "component change notifications trigger a re-render and hot reload still works" do
    start_supervised!(Dala.Screen.Manager)
    start_supervised!(Dala.Ui.NativeView.Registry)

    {:ok, pid} =
      Dala.Screen.start_root(RenderScreen, %{parent: self()},
        platform: :android,
        nif: MockNif
      )

    on_exit(fn ->
      if Process.alive?(pid), do: GenServer.stop(pid, :normal)

      try do
        Process.unregister(:dala_screen)
      rescue
        ArgumentError -> :ok
      end
    end)

    assert_receive :rendered, 500

    send(pid, Internal.component_changed(:component, RenderScreen))
    assert_receive :rendered, 500

    GenServer.cast(pid, Internal.hot_reload())
    assert_receive :rendered, 500
  end
end
