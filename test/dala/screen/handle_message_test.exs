defmodule Dala.Screen.HandleMessageTest do
  use ExUnit.Case, async: false

  alias Dala.Message

  defmodule MockNif do
    def clear_taps, do: :ok
    def set_transition(_transition), do: :ok
    def set_root_binary(_data), do: :ok
    def apply_patches(_data), do: :ok
    def register_tap(_target), do: 0
    def take_launch_notification, do: :none
  end

  defmodule DualScreen do
    use Dala.Screen, event_delivery: :legacy

    def mount(params, _session, socket) do
      {:ok,
       socket
       |> Dala.Socket.assign(:name, params[:name])
       |> Dala.Socket.assign(:parent, params[:parent])
       |> Dala.Socket.assign(:count, 0)}
    end

    def render(_assigns), do: %{type: :column, props: %{}, children: []}

    def handle_info(message, socket) do
      send(socket.assigns.parent, {:handle_info, self(), message})
      {:noreply, socket}
    end

    def handle_message(%Message{event: :ping} = message, socket) do
      send(socket.assigns.parent, {:handle_message, self(), message})

      if message.meta[:reply_to] do
        result = Message.reply(message, :pong, %{got: message.payload})
        send(socket.assigns.parent, {:reply_result, result})
      end

      {:noreply, Dala.Socket.assign(socket, :count, socket.assigns.count + 1)}
    end
  end

  defmodule EnvelopeDualScreen do
    use Dala.Screen, event_delivery: :legacy, message_delivery: :envelope

    def mount(params, _session, socket) do
      {:ok,
       socket
       |> Dala.Socket.assign(:name, params[:name])
       |> Dala.Socket.assign(:parent, params[:parent])}
    end

    def render(_assigns), do: %{type: :column, props: %{}, children: []}

    def handle_info(message, socket) do
      send(socket.assigns.parent, {:handle_info, self(), message})
      {:noreply, socket}
    end

    def handle_message(message, socket) do
      send(socket.assigns.parent, {:handle_message, self(), message})
      {:noreply, socket}
    end
  end

  defmodule FallbackScreen do
    use Dala.Screen, event_delivery: :legacy

    def mount(params, _session, socket) do
      {:ok,
       socket
       |> Dala.Socket.assign(:name, params[:name])
       |> Dala.Socket.assign(:parent, params[:parent])}
    end

    def render(_assigns), do: %{type: :column, props: %{}, children: []}

    def handle_info(message, socket) do
      send(socket.assigns.parent, {:handle_info, self(), message})
      {:noreply, socket}
    end
  end

  defmodule FallbackEnvelopeScreen do
    use Dala.Screen, event_delivery: :legacy, message_delivery: :envelope

    def mount(params, _session, socket) do
      {:ok,
       socket
       |> Dala.Socket.assign(:name, params[:name])
       |> Dala.Socket.assign(:parent, params[:parent])}
    end

    def render(_assigns), do: %{type: :column, props: %{}, children: []}

    def handle_info(message, socket) do
      send(socket.assigns.parent, {:handle_info, self(), message})
      {:noreply, socket}
    end
  end

  defmodule RenderHandleScreen do
    use Dala.Screen, event_delivery: :legacy

    def mount(params, _session, socket) do
      {:ok,
       socket
       |> Dala.Socket.assign(:name, params[:name])
       |> Dala.Socket.assign(:parent, params[:parent])
       |> Dala.Socket.assign(:count, 0)}
    end

    def render(assigns) do
      send(assigns.parent, {:rendered, self(), assigns.count})
      %{type: :column, props: %{}, children: []}
    end

    def handle_info(message, socket) do
      send(socket.assigns.parent, {:handle_info, self(), message})
      {:noreply, socket}
    end

    def handle_message(message, socket) do
      send(socket.assigns.parent, {:handle_message, self(), message})

      {:noreply, Dala.Socket.assign(socket, :count, socket.assigns.count + 1)}
    end
  end

  setup do
    start_supervised!(Dala.Screen.Manager)
    start_supervised!(Dala.Ui.NativeView.Registry)
    :ok
  end

  defp start_screen(module, params) do
    {:ok, pid} = Dala.Screen.start_link(module, Map.put(params, :parent, self()))
    on_exit(fn -> if Process.alive?(pid), do: GenServer.stop(pid, :normal) end)
    pid
  end

  defp message(overrides) do
    Message.new!(
      Keyword.merge(
        [kind: :dispatch, source: [kind: :service, id: :worker], channel: "topic", event: :ping],
        overrides
      )
    )
  end

  test "handle_message receives direct canonical envelopes once and skips handle_info" do
    pid = start_screen(DualScreen, %{name: :dual_screen})
    msg = message(payload: %{n: 1})

    assert :ok = Dala.Screen.dispatch(pid, msg)
    assert_receive {:handle_message, ^pid, ^msg}, 500
    refute_receive {:handle_info, ^pid, _}, 50
    assert Dala.Screen.get_socket(pid).assigns.count == 1
  end

  test "handle_message receives screen send_message and replies preserving correlation" do
    pid = start_screen(DualScreen, %{name: :reply_screen})

    assert :ok = Dala.Screen.send_message(pid, :ping, %{n: 2})

    assert_receive {:handle_message, ^pid, %Message{event: :ping, payload: %{n: 2}}}, 500
    refute_receive {:handle_info, ^pid, _}, 50

    assert :ok =
             Message.send(pid, :ping, %{n: 3},
               reply_to: self(),
               correlation_id: "corr-screen"
             )

    assert_receive {:handle_message, ^pid, %Message{event: :ping, payload: %{n: 3}}}, 500
    assert_receive {:reply_result, :ok}, 500

    assert_receive {:dala_message,
                    %Message{
                      event: :pong,
                      payload: %{got: %{n: 3}},
                      meta: %{correlation_id: "corr-screen"}
                    }},
                   500

    refute_receive {:handle_info, ^pid, _}, 50
  end

  test "legacy mode native messages still reach handle_info only" do
    pid = start_screen(DualScreen, %{name: :legacy_dual})

    send(pid, {:permission, :camera, :granted})

    assert_receive {:handle_info, ^pid, {:permission, :camera, :granted}}, 500
    refute_receive {:handle_message, ^pid, _}, 50
  end

  test "envelope mode ingress routes classified messages to handle_message" do
    pid = start_screen(EnvelopeDualScreen, %{name: :envelope_dual})

    send(pid, {:permission, :camera, :granted})

    assert_receive {:handle_message, ^pid,
                    %Message{kind: :platform, channel: {:platform, :permissions}}},
                   500

    refute_receive {:handle_info, ^pid, _}, 50
  end

  test "screens without handle_message keep handle_info delivery in both modes" do
    legacy = start_screen(FallbackScreen, %{name: :fallback_legacy})
    envelope = start_screen(FallbackEnvelopeScreen, %{name: :fallback_envelope})
    msg = message(event: :direct)

    assert :ok = Dala.Screen.dispatch(legacy, msg)
    assert_receive {:handle_info, ^legacy, {:dala_message, ^msg}}, 500

    assert :ok = Dala.Screen.dispatch(envelope, msg)
    assert_receive {:handle_info, ^envelope, {:dala_message, ^msg}}, 500

    send(legacy, {:permission, :camera, :granted})
    assert_receive {:handle_info, ^legacy, {:permission, :camera, :granted}}, 500

    send(envelope, {:permission, :camera, :granted})

    assert_receive {:handle_info, ^envelope,
                    {:dala_message, %Message{kind: :platform, channel: {:platform, :permissions}}}},
                   500
  end

  test "handle_message state changes run the normal render pipeline" do
    {:ok, pid} =
      Dala.Screen.Screen.start_root(RenderHandleScreen, %{parent: self(), name: :render_handle},
        platform: :android,
        nif: MockNif
      )

    on_exit(fn ->
      try do
        GenServer.stop(pid)
      catch
        :exit, _ -> :ok
      end

      if Process.whereis(:dala_screen) == pid, do: Process.unregister(:dala_screen)
    end)

    assert_receive {:rendered, ^pid, 0}, 500

    assert :ok = Dala.Screen.dispatch(pid, message(event: :ping))

    assert_receive {:handle_message, ^pid, %Message{event: :ping}}, 500
    assert_receive {:rendered, ^pid, 1}, 500
    assert Dala.Screen.get_socket(pid).assigns.count == 1
  end
end
