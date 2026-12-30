defmodule Dala.Ui.NativeViewEventTest do
  use ExUnit.Case, async: false

  alias Dala.Ui.NativeView.Server

  defmodule Echo do
    use Dala.Ui.NativeView

    def mount(_props, socket), do: {:ok, Dala.Socket.assign(socket, :last, nil)}
    def render(assigns), do: %{last: assigns.last}

    def handle_event("set", payload, socket) do
      {:noreply, Dala.Socket.assign(socket, :last, payload)}
    end
  end

  setup do
    start_supervised!(Dala.Ui.NativeView.Registry)
    :ok
  end

  defmodule Canonical do
    use Dala.Ui.NativeView

    def mount(props, socket) do
      {:ok,
       socket
       |> Dala.Socket.assign(:parent, props[:parent])
       |> Dala.Socket.assign(:last, nil)}
    end

    def render(assigns), do: %{last: assigns.last}

    def handle_event(%Dala.Event.Address{} = address, :tap, payload, socket) do
      send(socket.assigns.parent, {:handle_event_4, self(), address, payload})
      {:noreply, Dala.Socket.assign(socket, :last, {:tap, payload})}
    end

    def handle_event("set", payload, socket) do
      {:noreply, Dala.Socket.assign(socket, :last, {:native, payload})}
    end
  end

  defmodule FallbackCanonical do
    use Dala.Ui.NativeView

    def mount(props, socket) do
      {:ok, Dala.Socket.assign(socket, :parent, props[:parent])}
    end

    def render(_assigns), do: %{}

    def handle_info(message, socket) do
      send(socket.assigns.parent, {:fallback_info, self(), message})
      {:noreply, socket}
    end
  end

  defp start_component(module, id, props \\ %{}) do
    {:ok, pid} =
      Server.start(
        module: module,
        id: id,
        screen_pid: self(),
        props: Map.put(props, :parent, self()),
        platform: :no_render
      )

    on_exit(fn -> if Process.alive?(pid), do: Process.exit(pid, :kill) end)
    pid
  end

  defp start_echo do
    start_component(Echo, :echo)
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

  test "decodes component event payload JSON into a map without atom creation" do
    pid = start_echo()
    send(pid, {:component_event, "set", "{\"unknown_key_xyz\":1,\"nested\":{\"ok\":true}}"})
    assert_receive {:component_changed, :echo, Echo}, 500
    payload = Server.render_props(pid).last
    assert payload["unknown_key_xyz"] == 1
    assert payload["nested"] == %{"ok" => true}
    assert_raise ArgumentError, fn -> String.to_existing_atom("unknown_key_xyz") end
  end

  test "malformed payload and unknown events are dropped safely" do
    pid = start_echo()
    send(pid, {:component_event, "set", "{not json"})
    refute_receive {:component_changed, :echo, Echo}, 100
    assert Process.alive?(pid)
    assert Server.render_props(pid).last == nil

    send(pid, {:component_event, "never_defined", "{}"})
    Process.sleep(30)
    assert Process.alive?(pid)
    assert Server.render_props(pid).last == nil

    send(pid, {:component_event, "set", "{\"value\":2}"})
    assert_receive {:component_changed, :echo, Echo}, 500
    wait_until(fn -> Server.render_props(pid).last == %{"value" => 2} end)
  end

  test "events after unmount are dropped without crashing" do
    pid = start_echo()
    ref = Process.monitor(pid)
    :ok = GenServer.stop(pid, :normal)
    assert_receive {:DOWN, ^ref, :process, _, _}, 500

    send(pid, {:component_event, "set", "{}"})
    refute Process.alive?(pid)
  end

  test "canonical events invoke handle_event/4 and notify the screen" do
    pid = start_component(Canonical, :canonical_event)
    address = Dala.Event.Address.new(screen: MyScreen, widget: :button, id: :save)

    send(pid, {:dala_event, address, :tap, %{"x" => 1}})

    assert_receive {:handle_event_4, ^pid, ^address, %{"x" => 1}}, 500
    assert_receive {:component_changed, :canonical_event, Canonical}, 500
    assert Server.render_props(pid) == %{last: {:tap, %{"x" => 1}}}
  end

  test "canonical events fall back to handle_info/2 when handle_event/4 is absent" do
    pid = start_component(FallbackCanonical, :canonical_fallback)
    address = Dala.Event.Address.new(screen: MyScreen, widget: :button, id: :save)

    send(pid, {:dala_event, address, :tap, %{"x" => 2}})

    assert_receive {:fallback_info, ^pid, {:dala_event, ^address, :tap, %{"x" => 2}}}, 500
    assert_receive {:component_changed, :canonical_fallback, FallbackCanonical}, 500
    assert Process.alive?(pid)
  end

  test "malformed and unknown canonical event envelopes are dropped safely" do
    pid = start_component(Canonical, :canonical_malformed)
    address = Dala.Event.Address.new(screen: MyScreen, widget: :button, id: :save)

    send(pid, {:dala_event, "not an address", :tap, nil})
    assert_receive {:component_changed, :canonical_malformed, Canonical}, 500

    send(pid, {:dala_event, address, :unknown_event, nil})
    assert_receive {:component_changed, :canonical_malformed, Canonical}, 500

    assert Process.alive?(pid)
    assert Server.render_props(pid) == %{last: nil}
  end

  test "native handle_event/3 string events remain unchanged" do
    pid = start_component(Canonical, :canonical_native_event)

    send(pid, {:component_event, "set", "{\"value\":9}"})

    assert_receive {:component_changed, :canonical_native_event, Canonical}, 500
    wait_until(fn -> Server.render_props(pid) == %{last: {:native, %{"value" => 9}}} end)
  end
end
