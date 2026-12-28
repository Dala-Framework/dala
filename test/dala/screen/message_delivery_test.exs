defmodule Dala.Screen.MessageDeliveryTest do
  use ExUnit.Case, async: false

  alias Dala.Message

  defmodule LegacyScreen do
    use Dala.Screen, event_delivery: :legacy

    def mount(params, _session, socket) do
      {:ok, Dala.Socket.assign(socket, :test_parent, params[:parent])}
    end

    def render(_assigns), do: %{type: :column, props: %{}, children: []}

    def handle_info(message, socket) do
      send(socket.assigns.test_parent, {:handled, self(), message})
      {:noreply, socket}
    end
  end

  defmodule EnvelopeScreen do
    use Dala.Screen, event_delivery: :legacy, message_delivery: :envelope

    def mount(params, _session, socket) do
      {:ok, Dala.Socket.assign(socket, :test_parent, params[:parent])}
    end

    def render(_assigns), do: %{type: :column, props: %{}, children: []}

    def handle_info(message, socket) do
      send(socket.assigns.test_parent, {:handled, self(), message})
      {:noreply, socket}
    end
  end

  setup do
    start_supervised!(Dala.Screen.Manager)
    :ok
  end

  defp start_screen(module) do
    {:ok, pid} = Dala.Screen.start_link(module, %{parent: self()})
    on_exit(fn -> if Process.alive?(pid), do: GenServer.stop(pid, :normal) end)
    pid
  end

  test "default legacy delivery preserves existing tuple shapes" do
    pid = start_screen(LegacyScreen)

    send(pid, {:camera, :photo, %{path: "/tmp/p.jpg", width: 10}})
    assert_receive {:handled, ^pid, {:camera, :photo, %{path: "/tmp/p.jpg", width: 10}}}, 500

    send(pid, {:permission, :camera, :granted})
    assert_receive {:handled, ^pid, {:permission, :camera, :granted}}, 500

    json = ~s([{"path":"/tmp/f.jpg","width":20}])
    send(pid, {:dala_file_result, "camera", "photo", json})
    assert_receive {:handled, ^pid, {:camera, :photo, %{path: "/tmp/f.jpg", width: 20}}}, 500

    notif = ~s({"id":"n1","title":"Hi","body":"There","data":{"k":"v"},"source":"push"})
    send(pid, {:dala_launch_notification, notif})

    assert_receive {:handled, ^pid,
                    {:notification, %{id: "n1", title: "Hi", source: :push, data: %{k: "v"}}}},
                   500
  end

  test "opted-in envelope delivery receives only canonical envelopes" do
    pid = start_screen(EnvelopeScreen)

    send(pid, {:camera, :photo, %{path: "/tmp/p.jpg"}})

    assert_receive {:handled, ^pid, {:dala_message, %Message{} = msg}}, 500
    assert msg.kind == :platform
    assert msg.channel == {:platform, :camera}
    assert msg.event == :photo
    assert msg.payload == %{path: "/tmp/p.jpg"}
    refute_receive {:handled, ^pid, {:camera, _, _}}, 50

    send(pid, {:permission, :camera, :granted})

    assert_receive {:handled, ^pid,
                    {:dala_message, %Message{channel: {:platform, :permissions}}}},
                   500

    refute_receive {:handled, ^pid, {:permission, _, _}}, 50
  end

  test "mixed legacy and opted-in screens each receive their own shape once" do
    legacy = start_screen(LegacyScreen)
    envelope = start_screen(EnvelopeScreen)
    raw = {:dala_device, :battery_level_changed, 80}

    send(legacy, raw)
    send(envelope, raw)

    assert_receive {:handled, ^legacy, ^raw}, 500
    assert_receive {:handled, ^envelope, {:dala_message, %Message{} = msg}}, 500
    assert msg.channel == {:device, :lifecycle}
    assert msg.event == :battery_level_changed
    assert msg.payload == 80

    refute_receive {:handled, ^legacy, {:dala_message, _}}, 50
    refute_receive {:handled, ^envelope, ^raw}, 50
  end

  test "malformed and unknown inputs are handled safely" do
    pid = start_screen(EnvelopeScreen)

    send(pid, {:dala_file_result, :camera, :photo, "{bad json"})
    assert_receive {:handled, ^pid, {:dala_message, %Message{channel: {:platform, :camera}}}}, 500

    send(pid, {:some_user_message, 1})
    assert_receive {:handled, ^pid, {:some_user_message, 1}}, 500
    assert Process.alive?(pid)
  end

  test "internal framework messages are not exposed to user handlers" do
    legacy = start_screen(LegacyScreen)
    envelope = start_screen(EnvelopeScreen)

    for pid <- [legacy, envelope] do
      send(pid, {:component_changed, :some_component, __MODULE__})
      send(pid, {:dala, :back})
    end

    refute_receive {:handled, _, _}, 100
  end

  test "contract envelopes dispatched through the screen manager reach user handlers" do
    pid = start_screen(LegacyScreen)

    :ok = Dala.Screen.Manager.register(501, :delivery_target, pid, LegacyScreen)
    msg = Message.new!(kind: :dispatch, source: [id: :worker], channel: "t", event: :ping)

    assert :ok = Dala.Screen.Manager.dispatch(:delivery_target, msg)
    assert_receive {:handled, ^pid, {:dala_message, ^msg}}, 500
  end
end
