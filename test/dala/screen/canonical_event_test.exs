defmodule Dala.Screen.CanonicalEventTest do
  use ExUnit.Case, async: false

  import ExUnit.CaptureLog

  alias Dala.Event.Address
  alias Dala.Ui.Renderer.Protocol

  defmodule MockNif do
    use Agent

    def start_link, do: Agent.start_link(fn -> %{calls: []} end, name: __MODULE__)

    def calls, do: Agent.get(__MODULE__, & &1.calls)

    def set_transition(t),
      do: Agent.update(__MODULE__, &%{&1 | calls: [{:set_transition, [t]} | &1.calls]})

    def set_event_dispatcher(pid),
      do: Agent.update(__MODULE__, &%{&1 | calls: [{:set_event_dispatcher, [pid]} | &1.calls]})

    def set_root_binary(b),
      do: Agent.update(__MODULE__, &%{&1 | calls: [{:set_root_binary, [b]} | &1.calls]})

    def apply_patches(b),
      do: Agent.update(__MODULE__, &%{&1 | calls: [{:apply_patches, [b]} | &1.calls]})

    def take_launch_notification, do: :none
  end

  defmodule CanonicalScreen do
    use Dala.Screen

    def mount(params, _session, socket) do
      {:ok,
       socket
       |> Dala.Socket.assign(:event_count, 0)
       |> Dala.Socket.assign(:last_event, nil)
       |> Dala.Socket.assign(:probe, params[:probe])}
    end

    def render(assigns) do
      props = %{text: "Save", on_tap: :save, on_change: :changed}

      if p = assigns[:probe] do
        %{
          type: :button,
          id: "save",
          props: Map.put(props, :target, p) |> Map.put(:on_tap, :external_tap),
          children: []
        }
      else
        %{type: :button, id: "save", props: props, children: []}
      end
    end

    def handle_event(%Address{} = address, event, payload, socket) do
      {:noreply,
       socket
       |> Dala.Socket.assign(:event_count, socket.assigns.event_count + 1)
       |> Dala.Socket.assign(:last_event, {address, event, payload})}
    end
  end

  defmodule TargetComponent do
    use Dala.Ui.NativeView

    def mount(props, socket) do
      {:ok,
       socket
       |> Dala.Socket.assign(:parent, props[:parent])
       |> Dala.Socket.assign(:last, nil)}
    end

    def render(assigns), do: %{last: assigns.last}

    def handle_event(%Address{} = address, event, payload, socket) do
      send(socket.assigns.parent, {:component_target_event, self(), address, event, payload})
      {:noreply, Dala.Socket.assign(socket, :last, {event, payload})}
    end
  end

  defmodule ComponentTargetScreen do
    use Dala.Screen

    def mount(params, _session, socket) do
      {:ok, Dala.Socket.assign(socket, :parent, params[:parent])}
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

    def handle_event(%Address{} = _address, _event, _payload, socket), do: {:noreply, socket}
  end

  setup do
    Dala.Ui.NativeView.init_module_name_cache()
    start_supervised!(Dala.Screen.Manager)
    start_supervised!(Dala.Ui.NativeView.Registry)
    {:ok, _} = MockNif.start_link()
    :ok
  end

  defp start_screen(module, params \\ %{}) do
    {:ok, pid} = Dala.Screen.Screen.start_root(module, params, platform: :android, nif: MockNif)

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

  defp wait_until(fun, tries \\ 50)
  defp wait_until(_fun, 0), do: flunk("condition not met")

  defp wait_until(fun, tries) do
    if fun.() do
      :ok
    else
      Process.sleep(10)
      wait_until(fun, tries - 1)
    end
  end

  test "native event references resolve to canonical handle_event/4 with address context" do
    pid = start_screen(CanonicalScreen)
    socket = GenServer.call(pid, :get_socket)
    registry = Dala.Socket.get_dala(socket, :event_registry)
    assert map_size(registry) == 2
    {tap_id, %{address: address}} = Enum.find(registry, fn {_, e} -> e.kind == :tap end)

    send(pid, {:dala_native_event, tap_id, Protocol.event_kind(:tap), nil})

    wait_until(fn -> GenServer.call(pid, :get_socket).assigns.event_count == 1 end)

    {got_address, event, payload} = GenServer.call(pid, :get_socket).assigns.last_event
    assert event == :tap
    assert payload == nil
    assert got_address.widget == :button
    assert got_address.id == :save
    assert got_address.render_id == address.render_id
  end

  test "stale reg_ids are dropped and new generations use fresh registrations" do
    pid = start_screen(CanonicalScreen)
    socket1 = GenServer.call(pid, :get_socket)

    {old_id, _} =
      Enum.find(Dala.Socket.get_dala(socket1, :event_registry), fn {_, e} -> e.kind == :tap end)

    GenServer.cast(pid, :__dala_hot_reload__)

    wait_until(fn ->
      socket = GenServer.call(pid, :get_socket)
      Dala.Socket.get_dala(socket, :render_id) > Dala.Socket.get_dala(socket1, :render_id)
    end)

    socket2 = GenServer.call(pid, :get_socket)
    refute Map.has_key?(Dala.Socket.get_dala(socket2, :event_registry), old_id)

    send(pid, {:dala_native_event, old_id, Protocol.event_kind(:tap), nil})
    Process.sleep(20)
    assert GenServer.call(pid, :get_socket).assigns.event_count == 0

    {new_id, _} =
      Enum.find(Dala.Socket.get_dala(socket2, :event_registry), fn {_, e} -> e.kind == :tap end)

    assert new_id != old_id
    send(pid, {:dala_native_event, new_id, Protocol.event_kind(:tap), nil})
    wait_until(fn -> GenServer.call(pid, :get_socket).assigns.event_count == 1 end)
  end

  test "external targets receive the canonical envelope directly" do
    pid = start_screen(CanonicalScreen, %{probe: self()})
    socket = GenServer.call(pid, :get_socket)

    {tap_id, %{address: address}} =
      Enum.find(Dala.Socket.get_dala(socket, :event_registry), fn {_, e} -> e.kind == :tap end)

    send(pid, {:dala_native_event, tap_id, Protocol.event_kind(:tap), nil})

    assert_receive {:dala_event, %Address{id: :external_tap} = got, :tap, nil}, 1000
    assert got.render_id == address.render_id
    assert GenServer.call(pid, :get_socket).assigns.event_count == 0
  end

  test "unknown native event kind or payload is dropped without crashing" do
    pid = start_screen(CanonicalScreen)
    socket = GenServer.call(pid, :get_socket)

    {tap_id, _} =
      Enum.find(Dala.Socket.get_dala(socket, :event_registry), fn {_, e} -> e.kind == :tap end)

    send(pid, {:dala_native_event, tap_id, 250, nil})
    Process.sleep(20)
    assert Process.alive?(pid)
    assert GenServer.call(pid, :get_socket).assigns.event_count == 0
  end

  test "widget target {:component, id} resolves to the active component and invokes handle_event/4" do
    pid = start_screen(ComponentTargetScreen, %{parent: self()})
    assert {:ok, component_pid} = Dala.ComponentRegistry.lookup_by_id(pid, :chart)

    socket = GenServer.call(pid, :get_socket)

    {tap_id, %{address: address, target_pid: target_pid}} =
      Enum.find(Dala.Socket.get_dala(socket, :event_registry), fn {_, e} ->
        e.kind == :tap
      end)

    assert target_pid == component_pid

    send(pid, {:dala_native_event, tap_id, Protocol.event_kind(:tap), nil})

    assert_receive {:component_target_event, ^component_pid, %Address{id: :save} = got_address,
                    :tap, nil},
                   1000

    assert got_address.render_id == address.render_id

    wait_until(fn ->
      Dala.Ui.NativeView.Server.render_props(component_pid).last == {:tap, nil}
    end)

    assert Process.alive?(pid)
  end

  test "unmounted component event target is dropped safely with a debug log" do
    pid = start_screen(ComponentTargetScreen, %{parent: self()})
    assert {:ok, component_pid} = Dala.ComponentRegistry.lookup_by_id(pid, :chart)
    socket = GenServer.call(pid, :get_socket)

    {tap_id, _} =
      Enum.find(Dala.Socket.get_dala(socket, :event_registry), fn {_, e} ->
        e.kind == :tap
      end)

    ref = Process.monitor(component_pid)
    :ok = GenServer.stop(component_pid, :normal)
    assert_receive {:DOWN, ^ref, :process, ^component_pid, _}, 500

    log =
      capture_log(fn ->
        send(pid, {:dala_native_event, tap_id, Protocol.event_kind(:tap), nil})
        Process.sleep(30)
      end)

    assert log =~ "target process is not alive"
    assert Process.alive?(pid)
    refute_received {:component_target_event, _, _, _, _}
  end
end
