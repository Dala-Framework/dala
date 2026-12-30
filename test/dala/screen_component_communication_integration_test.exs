defmodule Dala.ScreenComponentCommunicationIntegrationTest do
  use ExUnit.Case, async: false

  alias Dala.Event.Address
  alias Dala.Message
  alias Dala.Message.Source
  alias Dala.Message.Trace
  alias Dala.Ui.Renderer.Protocol

  defmodule MockNif do
    def clear_taps, do: :ok
    def set_transition(_transition), do: :ok
    def set_root_binary(_data), do: :ok
    def apply_patches(_data), do: :ok
    def register_tap(_target), do: 0
    def take_launch_notification, do: :none
  end

  defmodule ScreenA do
    use Dala.Screen

    def mount(params, _session, socket) do
      {:ok,
       socket
       |> Dala.Socket.assign(:name, params[:name])
       |> Dala.Socket.assign(:parent, params[:parent])}
    end

    def render(_assigns), do: %{type: :column, props: %{}, children: []}

    def handle_info(:send_to_screen_b, socket) do
      result =
        Dala.Screen.send_message(:integration_b, :from_a, %{note: "hi"}, correlation_id: "c-a")

      send(socket.assigns.parent, {:screen_a_send_result, result})
      {:noreply, socket}
    end

    def handle_info(_message, socket), do: {:noreply, socket}
  end

  defmodule TargetComponent do
    use Dala.Ui.NativeView

    def mount(props, socket) do
      {:ok,
       socket
       |> Dala.Socket.assign(:parent, props[:parent])
       |> Dala.Socket.assign(:value, nil)}
    end

    def render(assigns), do: %{value: assigns.value}

    def handle_message(%Message{event: :refresh} = message, socket) do
      send(socket.assigns.parent, {:component_got_message, self(), message})

      socket = Dala.Socket.assign(socket, :value, message.payload)

      emit_result =
        Dala.Component.emit(socket, :chart_emitted, %{value: 7})

      send(socket.assigns.parent, {:component_emit_result, emit_result})
      {:noreply, socket}
    end

    def handle_message(%Message{} = message, socket) do
      send(socket.assigns.parent, {:component_other_message, self(), message})
      {:noreply, socket}
    end

    def handle_event(%Address{} = address, event, payload, socket) do
      send(socket.assigns.parent, {:component_widget_event, self(), address, event, payload})
      {:noreply, Dala.Socket.assign(socket, :value, {event, payload})}
    end
  end

  defmodule ScreenB do
    use Dala.Screen

    def mount(params, _session, socket) do
      {:ok,
       socket
       |> Dala.Socket.assign(:name, params[:name])
       |> Dala.Socket.assign(:parent, params[:parent])}
    end

    def render(assigns) do
      %{
        type: :column,
        props: %{},
        children: [
          %{
            type: :native_view,
            props: %{module: TargetComponent, id: :chart, parent: assigns.parent},
            children: []
          },
          %{
            type: :button,
            id: "trigger",
            props: %{text: "Go", on_tap: :save, target: {:component, :chart}},
            children: []
          }
        ]
      }
    end

    def handle_event(%Address{} = _address, _event, _payload, socket),
      do: {:noreply, socket}

    def handle_message(%Message{event: :from_a} = message, socket) do
      send(socket.assigns.parent, {:screen_b_received_from_a, message})
      {:noreply, Dala.Socket.assign(socket, :last_from_a, message)}
    end

    def handle_message(%Message{event: :request} = message, socket) do
      result = Message.reply(message, :response, %{echo: message.payload})
      send(socket.assigns.parent, {:screen_b_reply_result, result})
      {:noreply, socket}
    end

    def handle_message(%Message{event: :chart_emitted} = message, socket) do
      send(socket.assigns.parent, {:screen_b_received_from_component, message})
      {:noreply, Dala.Socket.assign(socket, :last_component_event, message)}
    end

    def handle_message(%Message{} = message, socket) do
      send(socket.assigns.parent, {:screen_b_other_message, message})
      {:noreply, socket}
    end

    def handle_info(:send_component_message, socket) do
      result =
        Dala.Component.send_message(self(), :chart, :refresh, %{points: [1, 2, 3]})

      send(socket.assigns.parent, {:screen_b_component_send_result, result})
      {:noreply, socket}
    end

    def handle_info(_message, socket), do: {:noreply, socket}
  end

  setup do
    Trace.stop()
    on_exit(fn -> Trace.stop() end)
    Dala.Ui.NativeView.init_module_name_cache()
    start_supervised!(Dala.Screen.Manager)
    start_supervised!(Dala.Ui.NativeView.Registry)
    :ok
  end

  defp start_screen_a do
    {:ok, pid} =
      Dala.Screen.Screen.start_link(ScreenA, %{name: :integration_a, parent: self()})

    on_exit(fn -> if Process.alive?(pid), do: GenServer.stop(pid, :normal) end)
    pid
  end

  defp start_screen_b do
    {:ok, pid} =
      Dala.Screen.Screen.start_root(ScreenB, %{name: :integration_b, parent: self()},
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

    pid
  end

  defp wait_until(fun, tries \\ 100)
  defp wait_until(_fun, 0), do: flunk("condition not met")

  defp wait_until(fun, tries) do
    if fun.() do
      :ok
    else
      Process.sleep(10)
      wait_until(fun, tries - 1)
    end
  end

  test "screen→screen, service→screen request/reply, and screen↔component messaging" do
    screen_a = start_screen_a()
    screen_b = start_screen_b()
    assert {:ok, component_pid} = Dala.ComponentRegistry.lookup_by_id(screen_b, :chart)

    Trace.start()
    Trace.subscribe()

    # Screen A → Screen B via screen facade send_message.
    assert :ok = Dala.Screen.dispatch(screen_a, :send_to_screen_b)
    assert_receive {:screen_a_send_result, :ok}, 1000

    assert_receive {:screen_b_received_from_a,
                    %Message{
                      kind: :dispatch,
                      source: %Source{kind: :ui, id: :integration_a, pid: ^screen_a},
                      channel: {:screen, :dispatch},
                      event: :from_a,
                      payload: %{note: "hi"},
                      meta: %{correlation_id: "c-a"}
                    }},
                   1000

    # Non-UI process → Screen B via {:screen, name}, then Message.reply.
    parent = self()

    worker =
      spawn(fn ->
        send(parent, {:worker_ready, self()})

        send_result =
          Message.send({:screen, :integration_b}, :request, %{n: 21},
            reply_to: self(),
            correlation_id: "corr-1"
          )

        send(parent, {:worker_send_result, send_result})

        receive do
          {:dala_message, %Message{} = reply} ->
            send(parent, {:worker_reply, reply})
        after
          2000 -> send(parent, :worker_reply_timeout)
        end
      end)

    on_exit(fn -> if Process.alive?(worker), do: Process.exit(worker, :kill) end)
    assert_receive {:worker_ready, ^worker}, 500
    assert_receive {:worker_send_result, :ok}, 1000
    assert_receive {:screen_b_reply_result, :ok}, 1000

    assert_receive {:worker_reply,
                    %Message{
                      kind: :dispatch,
                      source: %Source{kind: :ui, id: :integration_b, pid: ^screen_b},
                      channel: {:dispatch, :direct},
                      event: :response,
                      payload: %{echo: %{n: 21}},
                      meta: %{correlation_id: "corr-1"}
                    }},
                   1000

    # Screen B → component by id; component emits back to its owner screen.
    send(screen_b, :send_component_message)
    assert_receive {:screen_b_component_send_result, :ok}, 1000

    assert_receive {:component_got_message, ^component_pid,
                    %Message{
                      kind: :dispatch,
                      source: %Source{kind: :ui, id: :integration_b, pid: ^screen_b},
                      channel: {:component, :chart},
                      event: :refresh,
                      payload: %{points: [1, 2, 3]}
                    }},
                   1000

    assert_receive {:component_emit_result, :ok}, 1000

    assert_receive {:screen_b_received_from_component,
                    %Message{
                      kind: :dispatch,
                      source: %Source{kind: :ui, id: :chart, pid: ^component_pid},
                      channel: {:component, :chart},
                      event: :chart_emitted,
                      payload: %{value: 7}
                    }},
                   1000

    # One trace entry per delivered message (5 total).
    assert_receive {:dala_message_trace,
                    %Message{
                      event: :from_a,
                      channel: {:screen, :dispatch},
                      source: %Source{kind: :ui, id: :integration_a, pid: ^screen_a},
                      payload: %{note: "hi"},
                      meta: %{correlation_id: "c-a"}
                    }},
                   1000

    assert_receive {:dala_message_trace,
                    %Message{
                      event: :request,
                      channel: {:dispatch, :direct},
                      source: %Source{kind: :service, id: :process, pid: ^worker},
                      payload: %{n: 21},
                      meta: %{reply_to: ^worker, correlation_id: "corr-1"}
                    }},
                   1000

    assert_receive {:dala_message_trace,
                    %Message{
                      event: :response,
                      channel: {:dispatch, :direct},
                      source: %Source{kind: :ui, id: :integration_b, pid: ^screen_b},
                      payload: %{echo: %{n: 21}},
                      meta: %{correlation_id: "corr-1"}
                    }},
                   1000

    assert_receive {:dala_message_trace,
                    %Message{
                      event: :refresh,
                      channel: {:component, :chart},
                      source: %Source{kind: :ui, id: :integration_b, pid: ^screen_b},
                      payload: %{points: [1, 2, 3]},
                      meta: %{}
                    }},
                   1000

    assert_receive {:dala_message_trace,
                    %Message{
                      event: :chart_emitted,
                      channel: {:component, :chart},
                      source: %Source{kind: :ui, id: :chart, pid: ^component_pid},
                      payload: %{value: 7},
                      meta: %{}
                    }},
                   1000

    refute_receive {:dala_message_trace, _}, 100
  end

  test "widget targeting a component resolves at render time, invokes handle_event/4, and failures do not trace" do
    screen_b = start_screen_b()
    assert {:ok, component_pid} = Dala.ComponentRegistry.lookup_by_id(screen_b, :chart)
    Trace.start()
    Trace.subscribe()

    wait_until(fn ->
      socket = Dala.Screen.get_socket(screen_b)
      registry = Dala.Socket.get_dala(socket, :event_registry, %{})
      Enum.any?(registry, fn {_, entry} -> entry.target_pid == component_pid end)
    end)

    socket = Dala.Screen.get_socket(screen_b)

    {tap_id, %{address: address}} =
      Enum.find(Dala.Socket.get_dala(socket, :event_registry), fn {_, entry} ->
        entry.kind == :tap
      end)

    send(screen_b, {:dala_native_event, tap_id, Protocol.event_kind(:tap), %{"x" => 5}})

    assert_receive {:component_widget_event, ^component_pid, %Address{id: :save} = got_address,
                    :tap, %{"x" => 5}},
                   1000

    assert got_address.render_id == address.render_id

    wait_until(fn ->
      Dala.Ui.NativeView.Server.render_props(component_pid).value == {:tap, %{"x" => 5}}
    end)

    # Failed sends and invalid messages produce no traces.
    assert {:error, :not_found} =
             Dala.Component.send_message(screen_b, :missing_component, :ignore)

    assert {:error, :not_found} = Message.send({:screen, :missing_screen}, :ignore)
    assert {:error, {:invalid_event, nil}} = Dala.Screen.send_message(screen_b, nil)
    refute_receive {:dala_message_trace, _}, 100
  end
end
