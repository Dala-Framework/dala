defmodule Dala.ComponentMessagingTest do
  use ExUnit.Case, async: false

  alias Dala.Component
  alias Dala.ComponentRegistry
  alias Dala.Message
  alias Dala.Message.Source
  alias Dala.Message.Trace
  alias Dala.Ui.NativeView.Server

  defmodule ReceiverComponent do
    use Dala.Ui.NativeView

    def mount(props, socket) do
      {:ok,
       socket |> Dala.Socket.assign(:parent, props[:parent]) |> Dala.Socket.assign(:last, nil)}
    end

    def render(assigns), do: %{last: assigns[:last]}

    def handle_info(message, socket) do
      send(socket.assigns.parent, {:handle_info, self(), message})
      {:noreply, Dala.Socket.assign(socket, :last, {:info, message})}
    end

    def handle_message(message, socket) do
      send(socket.assigns.parent, {:handle_message, self(), message})
      {:noreply, Dala.Socket.assign(socket, :last, {:message, message})}
    end
  end

  setup do
    Trace.stop()
    on_exit(fn -> Trace.stop() end)
    start_supervised!(Dala.Screen.Manager)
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

  defp context_socket(screen_pid \\ self(), component_id \\ :chart) do
    Dala.Socket.new(ReceiverComponent, screen_pid: screen_pid, component_id: component_id)
  end

  describe "Dala.Component.emit/3-4" do
    test "emits canonical message to owner screen with component identity" do
      caller = self()
      socket = context_socket()

      assert :ok = Component.emit(socket, :updated, %{n: 1})

      assert_receive {:dala_message,
                      %Message{
                        kind: :dispatch,
                        source: %Source{kind: :ui, id: :chart, pid: ^caller},
                        channel: {:component, :chart},
                        event: :updated,
                        payload: %{n: 1},
                        meta: %{}
                      }},
                     500
    end

    test "supports explicit target, channel, source, and metadata options" do
      parent = self()

      receiver =
        spawn(fn ->
          loop = fn loop ->
            receive do
              :stop -> :ok
              msg -> send(parent, {:received, msg})
            end

            loop.(loop)
          end

          loop.(loop)
        end)

      on_exit(fn -> if Process.alive?(receiver), do: send(receiver, :stop) end)

      :ok = Dala.Screen.Manager.register(501, :emit_screen_target, receiver, __MODULE__)
      socket = context_socket()
      source = %Source{kind: :native, id: :bridge, pid: nil}

      assert :ok =
               Component.emit(socket, :located, %{lat: 1},
                 target: {:screen, :emit_screen_target},
                 channel: {:device, :location},
                 source: source,
                 meta: %{trace_id: "t-1", correlation_id: "old"},
                 correlation_id: "new",
                 reply_to: :reply
               )

      assert_receive {:received,
                      {:dala_message,
                       %Message{
                         source: ^source,
                         channel: {:device, :location},
                         event: :located,
                         payload: %{lat: 1},
                         meta: %{
                           trace_id: "t-1",
                           correlation_id: "new",
                           reply_to: :reply
                         }
                       }}},
                     500
    end

    test "explicit target receives the emitted message" do
      receiver =
        spawn(fn ->
          receive do
            :stop -> :ok
          end
        end)

      on_exit(fn -> if Process.alive?(receiver), do: send(receiver, :stop) end)
      socket = context_socket()
      parent = self()

      forwarder =
        spawn(fn ->
          receive do
            {:dala_message, msg} -> send(parent, {:forwarded, msg})
          end
        end)

      on_exit(fn -> if Process.alive?(forwarder), do: Process.exit(forwarder, :kill) end)

      assert :ok = Component.emit(socket, :ping, %{n: 1}, target: forwarder)
      assert_receive {:forwarded, %Message{event: :ping, payload: %{n: 1}}}, 500
    end

    test "returns missing context and validation errors without delivery or trace" do
      Trace.start()
      Trace.subscribe()

      assert {:error, :missing_component_context} =
               Component.emit(Dala.Socket.new(ReceiverComponent), :ping)

      assert {:error, :missing_component_context} =
               Component.emit(Dala.Socket.new(ReceiverComponent, screen_pid: self()), :ping)

      assert {:error, :missing_component_context} =
               Component.emit(Dala.Socket.new(ReceiverComponent, component_id: :chart), :ping)

      socket = context_socket()
      assert {:error, {:invalid_event, nil}} = Component.emit(socket, nil)
      assert {:error, {:invalid_event, "bad"}} = Component.emit(socket, "bad")
      assert {:error, {:invalid_meta, []}} = Component.emit(socket, :ping, nil, meta: [])
      assert {:error, :invalid_options} = Component.emit(socket, :ping, nil, :bad)

      assert {:error, :not_found} =
               Component.emit(socket, :ping, nil, target: {:screen, :missing})

      refute_received {:dala_message, _}
      refute_received {:dala_message_trace, _}
    end
  end

  describe "Dala.Component.send_message/4-5" do
    test "delivers a validated dispatch message to an active component" do
      pid = start_component(ReceiverComponent, :send_target)
      caller = self()

      assert :ok = Component.send_message(self(), :send_target, :ping, %{n: 1})

      assert_receive {:handle_message, ^pid,
                      %Message{
                        kind: :dispatch,
                        source: %Source{kind: :service, id: :process, pid: ^caller},
                        channel: {:component, :send_target},
                        event: :ping,
                        payload: %{n: 1},
                        meta: %{}
                      }},
                     500

      refute_received {:handle_info, ^pid, _}
      assert_receive {:component_changed, :send_target, ReceiverComponent}, 500
    end

    test "supports source, channel, and metadata overrides" do
      pid = start_component(ReceiverComponent, :send_overrides)
      source = %Source{kind: :device, id: :gps, pid: nil}

      assert :ok =
               Component.send_message(self(), :send_overrides, :located, %{lat: 1},
                 source: source,
                 channel: {:device, :location},
                 meta: %{trace_id: "t-1", correlation_id: "old"},
                 reply_to: :reply_target,
                 correlation_id: "new"
               )

      assert_receive {:handle_message, ^pid,
                      %Message{
                        source: ^source,
                        channel: {:device, :location},
                        event: :located,
                        payload: %{lat: 1},
                        meta: %{
                          trace_id: "t-1",
                          reply_to: :reply_target,
                          correlation_id: "new"
                        }
                      }},
                     500
    end

    test "returns not_found, dead_target, and validation errors without delivery" do
      pid = start_component(ReceiverComponent, :send_errors)

      assert {:error, :not_found} =
               Component.send_message(self(), :missing_component, :ping)

      assert {:error, {:invalid_event, nil}} =
               Component.send_message(self(), :send_errors, nil)

      assert {:error, {:invalid_meta, []}} =
               Component.send_message(self(), :send_errors, :ping, nil, meta: [])

      assert {:error, :invalid_options} =
               Component.send_message(self(), :send_errors, :ping, nil, :bad)

      dead = spawn(fn -> :ok end)
      ref = Process.monitor(dead)
      assert_receive {:DOWN, ^ref, :process, ^dead, _}, 500
      :ok = ComponentRegistry.register(self(), :dead_component, ReceiverComponent, dead)

      assert {:error, :dead_target} =
               Component.send_message(self(), :dead_component, :ping)

      assert {:error, :not_found} = Component.lookup(self(), :dead_component)
      assert Process.alive?(pid)
      refute_received {:handle_message, _, _}
      refute_received {:handle_info, _, _}
    end

    test "traces one entry per delivered component message and none on failure" do
      Trace.start()
      Trace.subscribe()

      pid = start_component(ReceiverComponent, :send_traced)

      assert :ok =
               Component.send_message(self(), :send_traced, :traced, %{n: 1},
                 correlation_id: "c-1"
               )

      assert_receive {:handle_message, ^pid, %Message{} = delivered}, 500
      assert_receive {:dala_message_trace, ^delivered}, 500
      assert delivered.event == :traced
      assert delivered.meta.correlation_id == "c-1"
      refute_receive {:dala_message_trace, _}, 50

      assert {:error, :not_found} =
               Component.send_message(self(), :missing_traced, :traced)

      assert {:error, {:invalid_event, nil}} =
               Component.send_message(self(), :send_traced, nil)

      refute_receive {:dala_message_trace, _}, 50
    end
  end
end
