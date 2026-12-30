defmodule Dala.Ui.NativeViewContractTest do
  use ExUnit.Case, async: false

  alias Dala.Message
  alias Dala.Ui.NativeView.Server

  defmodule LegacyComponent do
    use Dala.Ui.NativeView

    def mount(props, socket) do
      {:ok,
       socket |> Dala.Socket.assign(:parent, props[:parent]) |> Dala.Socket.assign(:last, nil)}
    end

    def render(assigns), do: %{last: assigns[:last]}

    def handle_info(message, socket) do
      send(socket.assigns.parent, {:component_message, self(), message})
      {:noreply, Dala.Socket.assign(socket, :last, message)}
    end
  end

  defmodule EnvelopeComponent do
    use Dala.Ui.NativeView, message_delivery: :envelope

    def mount(props, socket) do
      {:ok,
       socket |> Dala.Socket.assign(:parent, props[:parent]) |> Dala.Socket.assign(:last, nil)}
    end

    def render(assigns), do: %{last: assigns[:last]}

    def handle_info(message, socket) do
      send(socket.assigns.parent, {:component_message, self(), message})
      {:noreply, Dala.Socket.assign(socket, :last, message)}
    end
  end

  defmodule HandleMessageComponent do
    use Dala.Ui.NativeView

    def mount(props, socket) do
      {:ok,
       socket
       |> Dala.Socket.assign(:parent, props[:parent])
       |> Dala.Socket.assign(:last, nil)}
    end

    def render(assigns), do: %{last: assigns[:last]}

    def handle_info(message, socket) do
      send(socket.assigns.parent, {:handle_info_called, self(), message})
      {:noreply, Dala.Socket.assign(socket, :last, {:info, message})}
    end

    def handle_message(%Message{} = message, socket) do
      send(socket.assigns.parent, {:handle_message_called, self(), message})
      {:noreply, Dala.Socket.assign(socket, :last, {:message, message})}
    end
  end

  defmodule EnvelopeHandleMessageComponent do
    use Dala.Ui.NativeView, message_delivery: :envelope

    def mount(props, socket) do
      {:ok, Dala.Socket.assign(socket, :parent, props[:parent])}
    end

    def render(assigns), do: %{parent: assigns[:parent]}

    def handle_info(message, socket) do
      send(socket.assigns.parent, {:handle_info_called, self(), message})
      {:noreply, socket}
    end

    def handle_message(%Message{} = message, socket) do
      send(socket.assigns.parent, {:handle_message_called, self(), message})
      {:noreply, socket}
    end
  end

  setup do
    start_supervised!(Dala.Ui.NativeView.Registry)
    :ok
  end

  defp start_component(module, id) do
    {:ok, pid} =
      Server.start(
        module: module,
        id: id,
        screen_pid: self(),
        props: %{parent: self()},
        platform: :no_render
      )

    on_exit(fn -> if Process.alive?(pid), do: Process.exit(pid, :kill) end)
    pid
  end

  test "components keep legacy tuple delivery by default and notify the screen" do
    pid = start_component(LegacyComponent, :legacy_one)

    send(pid, {:permission, :camera, :granted})

    assert_receive {:component_message, ^pid, {:permission, :camera, :granted}}, 500
    assert_receive {:component_changed, :legacy_one, LegacyComponent}, 500
    refute_receive {:component_message, ^pid, {:dala_message, _}}, 50
    assert Server.render_props(pid) == %{last: {:permission, :camera, :granted}}
  end

  test "opted-in components receive canonical envelopes only and still notify the screen" do
    pid = start_component(EnvelopeComponent, :envelope_one)

    send(pid, {:camera, :photo, %{path: "/tmp/p.jpg"}})

    assert_receive {:component_message, ^pid, {:dala_message, %Message{} = msg}}, 500
    assert msg.kind == :platform
    assert msg.channel == {:platform, :camera}
    assert msg.event == :photo
    assert msg.payload == %{path: "/tmp/p.jpg"}
    assert_receive {:component_changed, :envelope_one, EnvelopeComponent}, 500
    refute_receive {:component_message, ^pid, {:camera, _, _}}, 50
    assert Server.render_props(pid) == %{last: {:dala_message, msg}}
  end

  test "unknown component messages pass through safely" do
    pid = start_component(EnvelopeComponent, :unknown_one)

    send(pid, {:custom, 123})

    assert_receive {:component_message, ^pid, {:custom, 123}}, 500
    assert Process.alive?(pid)
  end

  test "components with handle_message/2 receive canonical messages and skip handle_info" do
    pid = start_component(HandleMessageComponent, :handle_message_one)
    msg = Message.new!(kind: :dispatch, source: [id: :worker], channel: "t", event: :ping)

    send(pid, {:dala_message, msg})

    assert_receive {:handle_message_called, ^pid, ^msg}, 500
    refute_receive {:handle_info_called, ^pid, _}, 50
    assert_receive {:component_changed, :handle_message_one, HandleMessageComponent}, 500
    assert Server.render_props(pid) == %{last: {:message, msg}}
  end

  test "envelope-mode ingress routes classified messages to handle_message/2" do
    pid = start_component(EnvelopeHandleMessageComponent, :envelope_handle_one)

    send(pid, {:camera, :photo, %{path: "/tmp/p.jpg"}})

    assert_receive {:handle_message_called, ^pid,
                    %Message{kind: :platform, channel: {:platform, :camera}, event: :photo}},
                   500

    refute_receive {:handle_info_called, ^pid, _}, 50

    assert_receive {:component_changed, :envelope_handle_one, EnvelopeHandleMessageComponent},
                   500
  end

  test "components without handle_message/2 receive canonical envelopes through handle_info" do
    pid = start_component(LegacyComponent, :legacy_canonical_one)
    msg = Message.new!(kind: :dispatch, source: [id: :worker], channel: "t", event: :ping)

    send(pid, {:dala_message, msg})

    assert_receive {:component_message, ^pid, {:dala_message, ^msg}}, 500
    assert_receive {:component_changed, :legacy_canonical_one, LegacyComponent}, 500
    assert Server.render_props(pid) == %{last: {:dala_message, msg}}
  end

  test "plugin tuple components skip callbacks and still notify the screen" do
    pid = start_component({:plugin_component, "plugin_msg"}, :plugin_msg_one)
    msg = Message.new!(kind: :dispatch, source: [id: :worker], channel: "t", event: :ping)

    send(pid, {:dala_message, msg})

    assert_receive {:component_changed, :plugin_msg_one, {:plugin_component, "plugin_msg"}}, 500
    refute_receive {:component_changed, _, _}, 50
    assert Process.alive?(pid)
  end
end
