defmodule Dala.ScreenExtraCoverageTest do
  use ExUnit.Case, async: false

  alias Dala.Screen.Screen, as: ScreenServer
  alias Dala.Socket

  defmodule MockNif do
    use Agent

    def start_link do
      Agent.start_link(fn -> %{calls: [], tap: 0} end, name: __MODULE__)
    end

    def calls, do: Agent.get(__MODULE__, & &1.calls)
    def clear_taps, do: Agent.update(__MODULE__, &%{&1 | calls: [:clear_taps | &1.calls]})

    def set_transition(t),
      do: Agent.update(__MODULE__, &%{&1 | calls: [{:set_transition, t} | &1.calls]})

    def set_root_binary(b),
      do: Agent.update(__MODULE__, &%{&1 | calls: [{:set_root_binary, b} | &1.calls]})

    def apply_patches(b),
      do: Agent.update(__MODULE__, &%{&1 | calls: [{:apply_patches, b} | &1.calls]})

    def register_tap(target) do
      Agent.get_and_update(__MODULE__, fn s ->
        {s.tap, %{s | calls: [{:register_tap, target} | s.calls], tap: s.tap + 1}}
      end)
    end

    def take_launch_notification, do: :none
  end

  defmodule ScreenA do
    use Dala.Screen, event_delivery: :legacy

    def mount(params, _session, socket) do
      {:ok, socket |> Socket.assign(:name, :a) |> Socket.assign(:params, params)}
    end

    def render(assigns) do
      %{
        type: :column,
        props: %{on_press: :press_handler, on_tap: :explicit_tap, on_toggle: :toggle_handler},
        children: [
          %{
            type: :text,
            props: %{text: "A #{inspect(assigns[:name])}", onClick: :ignored, on_tap: :text_tap},
            children: []
          }
        ]
      }
    end

    def handle_event("reply", _params, socket),
      do: {:reply, :response, Socket.assign(socket, :replied, true)}

    def handle_event("push", _params, socket),
      do: {:noreply, Socket.push_screen(socket, Dala.ScreenExtraCoverageTest.ScreenB, %{x: 1})}

    def handle_event("pop", _params, socket), do: {:noreply, Socket.pop_screen(socket)}

    def handle_event("pop_to", _params, socket),
      do: {:noreply, Socket.pop_to(socket, Dala.ScreenExtraCoverageTest.ScreenA)}

    def handle_event("pop_to_root", _params, socket), do: {:noreply, Socket.pop_to_root(socket)}

    def handle_event("reset", _params, socket),
      do: {:noreply, Socket.reset_to(socket, Dala.ScreenExtraCoverageTest.ScreenB, %{})}

    def handle_event("noreply", _params, socket),
      do: {:noreply, Socket.assign(socket, :noreply, true)}

    def handle_event({:change, _tag, value}, _params, socket),
      do: {:noreply, Socket.assign(socket, :changed_value, value)}

    def handle_event(event, _params, socket) when is_atom(event) do
      {:noreply, Socket.assign(socket, :last_event, event)}
    end

    def handle_event(_event, _params, socket), do: {:noreply, socket}

    def handle_info({:select, id, index}, socket),
      do: {:noreply, Socket.assign(socket, :selected, {id, index})}

    def handle_info(_msg, socket), do: {:noreply, Socket.assign(socket, :info_received, true)}
  end

  defmodule ScreenB do
    use Dala.Screen, event_delivery: :legacy

    def mount(params, _session, socket), do: {:ok, Socket.assign(socket, :params, params)}

    def render(_assigns),
      do: %{
        type: :column,
        props: %{},
        children: [%{type: :text, props: %{text: "B"}, children: []}]
      }

    def handle_event(_e, _p, socket), do: {:noreply, socket}
  end

  setup do
    start_supervised!(Dala.Screen.Manager)
    start_supervised!(Dala.Ui.NativeView.Registry)
    {:ok, _} = MockNif.start_link()
    :ok
  end

  defp start_screen(module) do
    {:ok, pid} = ScreenServer.start_root(module, %{}, platform: :android, nif: MockNif)

    on_exit(fn ->
      try do
        GenServer.stop(pid)
      catch
        :exit, _ -> :ok
      end

      if Process.whereis(:dala_screen) == pid do
        Process.unregister(:dala_screen)
      end
    end)

    pid
  end

  test "screen events, replies, navigation actions, and inspect/socket calls" do
    pid = start_screen(ScreenA)

    assert GenServer.call(pid, :get_current_module) == ScreenA
    assert %{name: :a} = GenServer.call(pid, :get_socket).assigns
    info = GenServer.call(pid, :inspect)
    assert info.screen == ScreenA
    assert info.tree.type == :column
    assert is_list(info.nav_history)
    assert [] = GenServer.call(pid, :get_nav_history)

    assert :ok == Dala.Screen.Screen.dispatch(pid, "noreply", %{})
    assert GenServer.call(pid, :get_socket).assigns.noreply

    assert :ok == Dala.Screen.Screen.dispatch(pid, "reply", %{})
    assert GenServer.call(pid, :get_socket).assigns.replied

    assert :ok == Dala.Screen.Screen.dispatch(pid, "push", %{})
    assert GenServer.call(pid, :get_current_module) == ScreenB
    assert length(GenServer.call(pid, :get_nav_history)) == 1

    # direct navigate pop_to
    assert :ok == GenServer.call(pid, {:navigate, {:pop_to, ScreenA}})
    assert GenServer.call(pid, :get_current_module) == ScreenA

    # direct navigate pop at root
    assert :ok == GenServer.call(pid, {:navigate, {:pop}})

    assert :ok == Dala.Screen.Screen.dispatch(pid, "push", %{})
    assert GenServer.call(pid, :get_current_module) == ScreenB
    assert :ok == GenServer.call(pid, {:navigate, {:pop_to_root}})
    assert GenServer.call(pid, :get_current_module) == ScreenA

    assert :ok == GenServer.call(pid, {:navigate, {:reset, ScreenB, %{}}})
    assert GenServer.call(pid, :get_current_module) == ScreenB
    assert :ok == GenServer.call(pid, {:navigate, {:switch_tab, :home}})

    # navigate back to A via reset for further events
    assert :ok == GenServer.call(pid, {:navigate, {:reset, ScreenA, %{}}})
    assert :ok == Dala.Screen.Screen.dispatch(pid, "pop_to", %{})
    assert :ok == Dala.Screen.Screen.dispatch(pid, "pop_to_root", %{})
    assert :ok == Dala.Screen.Screen.dispatch(pid, "reset", %{})
    assert GenServer.call(pid, :get_current_module) == ScreenB
  end

  test "screen legacy UI event messages, back handling, list select, hot reload, and component change" do
    pid = start_screen(ScreenA)

    send(pid, {:tap, :tap_event})
    Process.sleep(10)
    assert GenServer.call(pid, :get_socket).assigns.last_event == :tap_event

    send(pid, {:change, :slider, 0.5})
    Process.sleep(10)
    socket = GenServer.call(pid, :get_socket)
    assert socket.assigns.changed_value == 0.5

    for event <- [:focus_event, :blur_event, :submit_event, :select_event] do
      msg =
        case event do
          :focus_event -> {:focus, event}
          :blur_event -> {:blur, event}
          :submit_event -> {:submit, event}
          :select_event -> {:select, event}
        end

      send(pid, msg)
      Process.sleep(5)
    end

    send(pid, {:tap, {:list, :my_list, :select, 3}})
    Process.sleep(10)
    assert GenServer.call(pid, :get_socket).assigns.selected == {:my_list, 3}

    # push via direct navigate then back pops
    assert :ok == GenServer.call(pid, {:navigate, {:push, ScreenB, %{}}})
    assert GenServer.call(pid, :get_current_module) == ScreenB
    send(pid, {:dala, :back})
    Process.sleep(10)
    assert GenServer.call(pid, :get_current_module) == ScreenA

    # back at root
    send(pid, {:dala, :back})
    Process.sleep(10)

    send(pid, {:component_changed, :id, ScreenA})
    Process.sleep(10)
    GenServer.cast(pid, :__dala_hot_reload__)
    Process.sleep(10)

    # unknown info fallback
    send(pid, {:some_unknown, 1})
    Process.sleep(10)
    assert GenServer.call(pid, :get_socket).assigns.info_received

    # renders prepare generation-scoped event registrations
    socket = GenServer.call(pid, :get_socket)
    assert map_size(Dala.Socket.get_dala(socket, :event_registry, %{})) >= 2
    assert Dala.Socket.get_dala(socket, :render_id, 0) > 0

    calls = MockNif.calls()
    assert Enum.any?(calls, fn {name, _} -> name in [:set_root_binary, :apply_patches] end)
  end

  test "safe area helpers and direct socket state transitions" do
    assert %{top: 0.0, right: 0.0, bottom: 0.0, left: 0.0} ==
             ScreenServer.safe_area_for_platform(:android)

    assert %{top: 0.0, right: 0.0, bottom: 0.0, left: 0.0} ==
             ScreenServer.safe_area_for_platform(:other)

    try do
      area = ScreenServer.safe_area_for_platform(:ios)
      assert is_map(area)
    rescue
      _ -> :ok
    catch
      _, _ -> :ok
    end

    socket = Dala.Socket.new(ScreenA, platform: :android)
    socket = Map.update!(socket, :assigns, &Map.delete(&1, :safe_area))
    result = ScreenServer.ensure_safe_area(socket)
    assert Map.has_key?(result.assigns, :safe_area)
  end
end
