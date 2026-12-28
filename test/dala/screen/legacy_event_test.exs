defmodule Dala.Screen.LegacyEventTest do
  use ExUnit.Case, async: false

  alias Dala.Ui.Renderer.Protocol

  defmodule MockNif do
    use Agent

    def start_link, do: Agent.start_link(fn -> %{calls: []} end, name: __MODULE__)
    def calls, do: Agent.get(__MODULE__, & &1.calls)

    def set_transition(t),
      do: Agent.update(__MODULE__, &%{&1 | calls: [{:set_transition, t} | &1.calls]})

    def set_event_dispatcher(pid),
      do: Agent.update(__MODULE__, &%{&1 | calls: [{:set_event_dispatcher, pid} | &1.calls]})

    def set_root_binary(b),
      do: Agent.update(__MODULE__, &%{&1 | calls: [{:set_root_binary, b} | &1.calls]})

    def apply_patches(b),
      do: Agent.update(__MODULE__, &%{&1 | calls: [{:apply_patches, b} | &1.calls]})

    def take_launch_notification, do: :none
  end

  defmodule LegacyScreen do
    use Dala.Screen, event_delivery: :legacy

    def mount(_params, _session, socket), do: {:ok, Dala.Socket.assign(socket, :log, [])}

    def render(_assigns) do
      %{
        type: :column,
        props: %{},
        children: [
          %{
            type: :button,
            id: "save",
            props: %{text: "Save", on_tap: :save},
            children: []
          },
          %{
            type: :text_field,
            id: "email",
            props: %{on_change: :email},
            children: []
          },
          %{
            type: :box,
            id: "contacts",
            props: %{on_tap: {self(), {:list, :contacts, :select, 3}}},
            children: []
          }
        ]
      }
    end

    def handle_event(:save, params, socket),
      do: {:noreply, Dala.Socket.assign(socket, :log, [{:save, params} | socket.assigns.log])}

    def handle_event({:change, :email, value}, params, socket) do
      {:noreply, Dala.Socket.assign(socket, :log, [{:email, value, params} | socket.assigns.log])}
    end

    def handle_event(event, params, socket),
      do: {:noreply, Dala.Socket.assign(socket, :log, [{event, params} | socket.assigns.log])}

    def handle_info({:select, id, index}, socket) do
      {:noreply,
       Dala.Socket.assign(socket, :log, [{:list_select, id, index} | socket.assigns.log])}
    end

    def handle_info(_msg, socket), do: {:noreply, socket}
  end

  setup do
    start_supervised!(Dala.Screen.Manager)
    start_supervised!(Dala.Ui.NativeView.Registry)
    {:ok, _} = MockNif.start_link()

    on_exit(fn ->
      try do
        Agent.stop(MockNif)
      catch
        :exit, _ -> :ok
      end
    end)

    :ok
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

  test "legacy shim translates canonical native events exactly once" do
    {:ok, pid} =
      Dala.Screen.Screen.start_root(LegacyScreen, %{}, platform: :android, nif: MockNif)

    on_exit(fn ->
      try do
        GenServer.stop(pid)
      catch
        :exit, _ -> :ok
      end

      if Process.whereis(:dala_screen) == pid, do: Process.unregister(:dala_screen)
    end)

    entries = fn ->
      socket = GenServer.call(pid, :get_socket)
      registry = Dala.Socket.get_dala(socket, :event_registry)
      Map.new(registry, fn {id, e} -> {e.kind, id} end)
    end

    send(pid, {:dala_native_event, entries.().tap, Protocol.event_kind(:tap), nil})
    wait_until(fn -> length(GenServer.call(pid, :get_socket).assigns.log) == 1 end)

    send(pid, {:dala_native_event, entries.().change, Protocol.event_kind(:change), "a@b"})
    wait_until(fn -> length(GenServer.call(pid, :get_socket).assigns.log) == 2 end)

    send(pid, {:dala_native_event, entries.().select, Protocol.event_kind(:select), nil})
    wait_until(fn -> length(GenServer.call(pid, :get_socket).assigns.log) == 3 end)

    log = GenServer.call(pid, :get_socket).assigns.log

    assert log == [
             {:list_select, :contacts, 3},
             {:email, "a@b", %{"value" => "a@b"}},
             {:save, %{}}
           ]

    # Legacy synthetic messages also route through the shim once.
    send(pid, {:tap, :synthetic})
    wait_until(fn -> length(GenServer.call(pid, :get_socket).assigns.log) == 4 end)
    assert hd(GenServer.call(pid, :get_socket).assigns.log) == {:synthetic, %{}}
  end
end
